use std::{panic::{catch_unwind, AssertUnwindSafe}, slice, str};
use wasmi::{Config, Engine, Linker, Module, Store, StoreLimitsBuilder};

const MAX_MODULE: usize = 1024 * 1024;
const FUEL: u64 = 5_000_000;
const MAX_MEMORY: usize = 16 * 1024 * 1024;

/// Standalone numeric exports only. No host imports, JIT, WASI, or retained instances.
fn execute(bytes: &[u8], name: &str, args: &[i32]) -> Result<i32, String> {
    if bytes.len() > MAX_MODULE || bytes.len() < 8 || &bytes[..8] != b"\0asm\x01\0\0\0" {
        return Err("Invalid, oversized, or non-core WebAssembly module".into());
    }
    if name.is_empty() || name.len() > 128 || args.len() > 2 {
        return Err("Expected a named export and zero, one or two i32 arguments".into());
    }
    let mut config = Config::default();
    config.consume_fuel(true);
    let engine = Engine::new(&config);
    let module = Module::new(&engine, bytes).map_err(|e| format!("Validation: {e}"))?;
    if module.imports().next().is_some() {
        return Err("Imports (including WASI) are unsupported".into());
    }
    let limits = StoreLimitsBuilder::new().memory_size(MAX_MEMORY).memories(1)
        .table_elements(4096).tables(1).instances(1).trap_on_grow_failure(true).build();
    let mut store = Store::new(&engine, limits);
    store.limiter(|state| state);
    store.set_fuel(FUEL).map_err(|e| e.to_string())?;
    let linker = Linker::new(&engine);
    let instance = linker.instantiate(&mut store, &module)
        .and_then(|pre| pre.start(&mut store)).map_err(|e| format!("Instantiation: {e}"))?;
    let result = match args {
        [] => instance.get_typed_func::<(), i32>(&store, name).and_then(|f| f.call(&mut store, ())),
        [a] => instance.get_typed_func::<i32, i32>(&store, name).and_then(|f| f.call(&mut store, *a)),
        [a,b] => instance.get_typed_func::<(i32,i32), i32>(&store, name).and_then(|f| f.call(&mut store, (*a,*b))),
        _ => unreachable!(),
    };
    result.map_err(|e| format!("Execution: {e}"))
}

/// SAFETY: C caller must provide valid readable buffers for each nonzero input length,
/// a writable result and an error buffer of the specified length. No pointers retained.
#[no_mangle]
pub unsafe extern "C" fn pd_wasm_run_i32(
    bytes: *const u8, length: usize, name: *const u8, name_len: usize,
    args: *const i32, argc: usize, result: *mut i32, error: *mut u8, error_capacity: usize
) -> i32 {
    if bytes.is_null() || name.is_null() || result.is_null() || error.is_null()
        || length > MAX_MODULE || name_len == 0 || name_len > 128 || argc > 2
        || (argc > 0 && args.is_null()) || error_capacity == 0 || error_capacity > 4096 {
        return 2;
    }
    let run = catch_unwind(AssertUnwindSafe(|| {
        let data = unsafe { slice::from_raw_parts(bytes, length) };
        let export = str::from_utf8(unsafe { slice::from_raw_parts(name, name_len) })
            .map_err(|_| "Invalid export name".to_string())?;
        let arguments = if argc == 0 { &[] } else { unsafe { slice::from_raw_parts(args, argc) } };
        execute(data, export, arguments)
    }));
    let message = match run {
        Ok(Ok(value)) => { unsafe { *result = value; *error = 0; } return 0; }
        Ok(Err(message)) => message,
        Err(_) => "WebAssembly engine panic".into(),
    };
    let output = unsafe { slice::from_raw_parts_mut(error, error_capacity) };
    let mut n = message.len().min(error_capacity - 1);
    while !message.is_char_boundary(n) { n -= 1; }
    output[..n].copy_from_slice(&message.as_bytes()[..n]);
    output[n] = 0;
    1
}

#[cfg(test)]
mod tests {
    use super::*;
    // (module (func (export "add") (param i32 i32) (result i32) local.get 0 local.get 1 i32.add))
    const ADD: &[u8] = &[0,97,115,109,1,0,0,0,1,7,1,96,2,127,127,1,127,3,2,1,0,7,7,1,3,97,100,100,0,0,10,9,1,7,0,32,0,32,1,106,11];
    // (module (func (export "spin") (result i32) (loop br 0) i32.const 0))
    const SPIN: &[u8] = &[0,97,115,109,1,0,0,0,1,5,1,96,0,1,127,3,2,1,0,7,8,1,4,115,112,105,110,0,0,10,11,1,9,0,3,64,12,0,11,65,0,11];
    #[test] fn add_and_signature() {
        assert_eq!(execute(ADD,"add",&[19,23]).unwrap(),42);
        assert!(execute(ADD,"add",&[1]).is_err());
        assert!(execute(ADD,"missing",&[1,2]).is_err());
    }
    #[test] fn fuel_and_invalid_module() {
        let error = execute(SPIN,"spin",&[]).unwrap_err();
        assert!(error.to_lowercase().contains("fuel"), "{error}");
        assert!(execute(b"not wasm","add",&[]).is_err());
        assert!(execute(&vec![0; MAX_MODULE+1],"add",&[]).is_err());
    }
    #[test] fn memory_cap_and_imports() {
        // 257 pages = 16 MiB + one page.
        let memory = [0,97,115,109,1,0,0,0,5,4,1,0,129,2];
        let error = execute(&memory,"missing",&[]).unwrap_err();
        assert!(error.starts_with("Instantiation:"), "{error}");
        // Import function env.f.
        let imported = [0,97,115,109,1,0,0,0,1,4,1,96,0,0,2,9,1,3,101,110,118,1,102,0,0];
        assert!(execute(&imported,"f",&[]).unwrap_err().contains("Imports"));
    }
    #[test] fn ffi_result_and_error() {
        let mut result = 0;
        let mut error = [0u8;512];
        let args = [6,7];
        let status = unsafe { pd_wasm_run_i32(ADD.as_ptr(),ADD.len(),b"add".as_ptr(),3,args.as_ptr(),2,&mut result,error.as_mut_ptr(),error.len()) };
        assert_eq!((status,result),(0,13));
        let status = unsafe { pd_wasm_run_i32(ADD.as_ptr(),ADD.len(),b"bad".as_ptr(),3,args.as_ptr(),2,&mut result,error.as_mut_ptr(),error.len()) };
        assert_eq!(status,1);
        assert!(error[0] != 0 && error.contains(&0));
    }
}
