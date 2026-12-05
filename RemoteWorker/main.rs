//! Fixed source-bundle executor. Only invoke through the trusted private gateway.
use std::{env, io, path::{Path,PathBuf}, process::{Command,ExitCode,Stdio}};

fn step(tool: &Path, args: &[String], cwd: &Path) -> io::Result<bool> {
    Ok(Command::new(tool).args(args).current_dir(cwd)
        .stdin(Stdio::null()).stdout(Stdio::inherit()).stderr(Stdio::inherit())
        .status()?.success())
}
fn strings(args: &[&str]) -> Vec<String> { args.iter().map(|s|s.to_string()).collect() }
fn safe_path(path:&str)->bool {
    !path.is_empty() && path.len()<=240 && path.split('/').all(|s| !s.is_empty() &&
        !s.starts_with('.') && !s.starts_with('-') &&
        s.bytes().all(|b|b.is_ascii_alphanumeric() || b"._-".contains(&b)))
}
fn job() -> Result<bool,String> {
    let args:Vec<String> = env::args().skip(1).collect();
    if !(5..=21).contains(&args.len()) { return Err("Expected language, operation, directory, tool, entry and optional units".into()); }
    let (language,mode)=(&args[0][..],&args[1][..]);
    let cwd=PathBuf::from(&args[2]); let tool=PathBuf::from(&args[3]);
    let entry=&args[4];
    if !cwd.is_absolute() || !tool.is_absolute() || !safe_path(entry) ||
       args[5..].iter().any(|s|!safe_path(s)) { return Err("Invalid paths".into()); }
    if mode!="compile" && mode!="run" { return Err("Unsupported mode".into()); }
    let entry_arg=format!("./{entry}");
    let mut compile_args=match language {
        "c" => strings(&["-std=c17","-O1","-I."]),
        "cpp" => strings(&["-std=c++17","-O1","-I."]),
        "rust" => strings(&["--edition=2021","-C","opt-level=1"]),
        "python" if mode=="run" => {
            // Isolated interpreter plus the explicitly uploaded entry directory for local imports.
            let mut a=strings(&["-I","-B","-c","import os,runpy,sys; p=sys.argv[1]; sys.argv=[p]; sys.path.insert(0,os.path.dirname(os.path.abspath(p))); runpy.run_path(p,run_name='__main__')"]);
            a.push(entry_arg);
            return step(&tool,&a,&cwd).map_err(|e|e.to_string());
        }
        "javascript" if mode=="run" => return step(&tool,&[entry_arg],&cwd).map_err(|e|e.to_string()),
        _ => return Err("Unsupported operation".into())
    };
    compile_args.push(entry_arg);
    if language=="c" || language=="cpp" {
        compile_args.extend(args[5..].iter().map(|s|format!("./{s}")));
    }
    compile_args.extend(strings(&["-o","program"]));
    eprintln!("[compile]");
    if !step(&tool,&compile_args,&cwd).map_err(|e|e.to_string())? { return Ok(false); }
    if mode=="compile" { return Ok(true); }
    eprintln!("[run]");
    step(&cwd.join("program"),&[],&cwd).map_err(|e|e.to_string())
}
fn main()->ExitCode {
    match job() {
        Ok(true)=>ExitCode::SUCCESS,
        Ok(false)=>ExitCode::from(1),
        Err(e)=>{eprintln!("Worker: {e}");ExitCode::from(2)}
    }
}
