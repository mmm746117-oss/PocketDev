use std::{panic::{catch_unwind, AssertUnwindSafe}, slice, str};
use wasmi::{Config, Engine, ExternType, Linker, Module, Store, StoreLimitsBuilder, Val, core::ValType};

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

fn numeric_type(ty: ValType) -> Option<&'static str> {
    match ty { ValType::I32 => Some("i32"), ValType::I64 => Some("i64"), ValType::F32 => Some("f32"), ValType::F64 => Some("f64"), _ => None }
}
fn numeric_signature(params: &[ValType], results: &[ValType]) -> bool {
    params.len() <= 8 && results.len() <= 4 &&
        params.iter().chain(results).all(|ty| numeric_type(*ty).is_some())
}
fn safe_name(name: &str) -> bool {
    !name.is_empty() && name.len() <= 128 && !name.chars().any(char::is_control)
}
fn load_module(bytes: &[u8]) -> Result<(Engine, Module), String> {
    if bytes.len() > MAX_MODULE || bytes.len() < 8 || &bytes[..8] != b"\0asm\x01\0\0\0" {
        return Err("Invalid, oversized, or non-core WebAssembly module".into());
    }
    let mut config = Config::default();
    config.consume_fuel(true);
    let engine = Engine::new(&config);
    let module = Module::new(&engine, bytes).map_err(|e| format!("Validation: {e}"))?;
    if module.imports().next().is_some() { return Err("Imports (including WASI) are unsupported".into()); }
    Ok((engine, module))
}
/// Inspect metadata without instantiation or running a start function.
fn inspect(bytes: &[u8]) -> Result<String, String> {
    let (_, module) = load_module(bytes)?;
    let mut rows = Vec::new();
    for export in module.exports() {
        if let ExternType::Func(ty) = export.ty() {
            if safe_name(export.name()) && numeric_signature(ty.params(),ty.results()) {
                if rows.len() >= 128 { return Err("More than 128 supported exports; inspection limit reached".into()); }
                let params = ty.params().iter().map(|v| numeric_type(*v).unwrap()).collect::<Vec<_>>().join(",");
                let results = ty.results().iter().map(|v| numeric_type(*v).unwrap()).collect::<Vec<_>>().join(",");
                rows.push(format!("{}\t{}\t{}",export.name(),params,results));
            }
        }
    }
    rows.sort();
    Ok(rows.join("\n"))
}
fn parse_arg(text: &str, ty: ValType) -> Result<Val,String> {
    let bad = || format!("Invalid {} argument",numeric_type(ty).unwrap_or("unsupported"));
    match ty {
        ValType::I32 => text.parse::<i32>().map(Val::I32).map_err(|_|bad()),
        ValType::I64 => text.parse::<i64>().map(Val::I64).map_err(|_|bad()),
        ValType::F32 => text.parse::<f32>().ok().filter(|v|v.is_finite()).map(|v|Val::F32(v.into())).ok_or_else(bad),
        ValType::F64 => text.parse::<f64>().ok().filter(|v|v.is_finite()).map(|v|Val::F64(v.into())).ok_or_else(bad),
        _ => Err(bad()),
    }
}
fn execute_numeric(bytes: &[u8], name: &str, arguments: &str) -> Result<String,String> {
    if !safe_name(name) || arguments.len() > 1024 { return Err("Invalid export or arguments".into()); }
    let (engine,module) = load_module(bytes)?;
    let Some(ExternType::Func(ty)) = module.get_export(name) else { return Err("Function export not found".into()); };
    if !numeric_signature(ty.params(),ty.results()) { return Err("Unsupported function signature".into()); }
    let tokens: Vec<_> = arguments.split_whitespace().collect();
    if tokens.len() != ty.params().len() { return Err(format!("Expected {} arguments",ty.params().len())); }
    let inputs = tokens.iter().zip(ty.params()).map(|(s,t)|parse_arg(s,*t)).collect::<Result<Vec<_>,_>>()?;
    let mut outputs: Vec<_> = ty.results().iter().map(|t|Val::default(*t)).collect();
    let limits = StoreLimitsBuilder::new().memory_size(MAX_MEMORY).memories(1)
        .table_elements(4096).tables(1).instances(1).trap_on_grow_failure(true).build();
    let mut store = Store::new(&engine,limits);
    store.limiter(|state|state);
    store.set_fuel(FUEL).map_err(|e|e.to_string())?;
    let linker = Linker::new(&engine);
    let instance = linker.instantiate(&mut store,&module)
        .and_then(|pre|pre.start(&mut store)).map_err(|e|format!("Instantiation: {e}"))?;
    let func = instance.get_func(&store,name).ok_or("Function export missing")?;
    func.call(&mut store,&inputs,&mut outputs).map_err(|e|format!("Execution: {e}"))?;
    if outputs.is_empty() { return Ok("(no return values)".into()); }
    outputs.iter().map(|v| match v {
        Val::I32(x)=>Ok(format!("i32: {x}")),
        Val::I64(x)=>Ok(format!("i64: {x}")),
        Val::F32(x)=>Ok(format!("f32: {}",f32::from(*x))),
        Val::F64(x)=>Ok(format!("f64: {}",f64::from(*x))),
        _=>Err("Unsupported return type".into()),
    }).collect::<Result<Vec<String>,String>>().map(|rows|rows.join("\n"))
}
/// One bounded UTF-8 output buffer. Never return a truncated successful result.
unsafe fn write_result(run: Result<Result<String,String>,Box<dyn std::any::Any+Send>>, output:*mut u8, capacity:usize) -> i32 {
    let (status,message) = match run {
        Ok(Ok(s)) if s.len() < capacity => (0,s),
        Ok(Ok(_)) => (1,"Output limit reached".into()),
        Ok(Err(s)) => (1,s),
        Err(_) => (1,"WebAssembly engine panic".into()),
    };
    let out = unsafe { slice::from_raw_parts_mut(output,capacity) };
    let mut n = message.len().min(capacity-1);
    while !message.is_char_boundary(n) { n -= 1; }
    out[..n].copy_from_slice(&message.as_bytes()[..n]); out[n]=0;
    status
}
/// SAFETY: readable module/name/argument buffers and writable output; no retained pointers.
/// A null name with zero length selects inspection.
#[no_mangle]
pub unsafe extern "C" fn pd_wasm_numeric(
    bytes:*const u8,length:usize,name:*const u8,name_len:usize,
    arguments:*const u8,args_len:usize,output:*mut u8,capacity:usize
) -> i32 {
    if bytes.is_null() || output.is_null() || length > MAX_MODULE || name_len > 128 ||
        args_len > 1024 || capacity == 0 || capacity > 32768 ||
        (name_len > 0 && name.is_null()) || (args_len > 0 && arguments.is_null()) { return 2; }
    let run = catch_unwind(AssertUnwindSafe(|| {
        let module = unsafe { slice::from_raw_parts(bytes,length) };
        if name_len == 0 { return inspect(module); }
        let export = str::from_utf8(unsafe { slice::from_raw_parts(name,name_len) }).map_err(|_|"Invalid export UTF-8".to_string())?;
        let args = if args_len == 0 { "" } else {
            str::from_utf8(unsafe { slice::from_raw_parts(arguments,args_len) }).map_err(|_|"Invalid arguments UTF-8".to_string())?
        };
        execute_numeric(module,export,args)
    }));
    unsafe { write_result(run,output,capacity) }
}

#[cfg(test)]
mod tests {
    use super::*;
    // (module (func (export "add") (param i32 i32) (result i32) local.get 0 local.get 1 i32.add))
    const ADD: &[u8] = &[0,97,115,109,1,0,0,0,1,7,1,96,2,127,127,1,127,3,2,1,0,7,7,1,3,97,100,100,0,0,10,9,1,7,0,32,0,32,1,106,11];
    // (module (func (export "spin") (result i32) (loop br 0) i32.const 0))
    const SPIN: &[u8] = &[0,97,115,109,1,0,0,0,1,5,1,96,0,1,127,3,2,1,0,7,8,1,4,115,112,105,110,0,0,10,11,1,9,0,3,64,12,0,11,65,0,11];
    // (module (func (export "mix") (param i64 f32 f64) (result i64 f32 f64) local.get 0 local.get 1 local.get 2))
    const MIX: &[u8] = &[0,97,115,109,1,0,0,0,1,10,1,96,3,126,125,124,3,126,125,124,3,2,1,0,7,7,1,3,109,105,120,0,0,10,10,1,8,0,32,0,32,1,32,2,11];
    #[test] fn dynamic_numeric_and_inspection() {
        assert_eq!(inspect(MIX).unwrap(),"mix\ti64,f32,f64\ti64,f32,f64");
        assert_eq!(execute_numeric(MIX,"mix","9007199254740993 1.25 -2.5").unwrap(),"i64: 9007199254740993\nf32: 1.25\nf64: -2.5");
        assert!(execute_numeric(MIX,"mix","1 NaN 2").is_err());
        assert!(execute_numeric(MIX,"mix","1 2").is_err());
        assert!(execute_numeric(MIX,"mix","9223372036854775808 2 3").is_err());
        assert!(execute_numeric(SPIN,"spin","").unwrap_err().to_lowercase().contains("fuel"));
        assert_eq!(inspect(ADD).unwrap(),"add\ti32,i32\ti32");
    }
    #[test] fn inspection_does_not_run_start_and_void() {
        // (module (func (export "noop")))
        let noop = [0,97,115,109,1,0,0,0,1,4,1,96,0,0,3,2,1,0,7,8,1,4,110,111,111,112,0,0,10,4,1,2,0,11];
        assert_eq!(inspect(&noop).unwrap(),"noop\t\t");
        assert_eq!(execute_numeric(&noop,"noop","").unwrap(),"(no return values)");
        // (module (func $start unreachable) (start $start) (func (export "noop")))
        let trap = [0,97,115,109,1,0,0,0,1,4,1,96,0,0,3,3,2,0,0,7,8,1,4,110,111,111,112,0,1,8,1,0,10,7,2,3,0,0,11,2,0,11];
        // Code section payload has 1 count + 4 bytes + 3 bytes.
        let mut trap = trap.to_vec();
        let code = trap.iter().rposition(|&x|x==10).unwrap();
        trap[code+1] = 8;
        assert_eq!(inspect(&trap).unwrap(),"noop\t\t");
        assert!(execute_numeric(&trap,"noop","").unwrap_err().starts_with("Instantiation:"));
    }
    #[test] fn dynamic_ffi_and_output_limit() {
        let mut out = [0u8;1024];
        let status = unsafe { pd_wasm_numeric(MIX.as_ptr(),MIX.len(),std::ptr::null(),0,std::ptr::null(),0,out.as_mut_ptr(),out.len()) };
        assert_eq!(status,0);
        let text = str::from_utf8(&out[..out.iter().position(|&x|x==0).unwrap()]).unwrap();
        assert_eq!(text,"mix\ti64,f32,f64\ti64,f32,f64");
        let mut tiny = [0u8;4];
        assert_eq!(unsafe { pd_wasm_numeric(MIX.as_ptr(),MIX.len(),std::ptr::null(),0,std::ptr::null(),0,tiny.as_mut_ptr(),tiny.len()) },1);
    }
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
