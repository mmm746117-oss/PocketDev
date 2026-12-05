//! Fixed single-file job executor. Run only through the bounded TLS gateway.
//! No shell, arbitrary flags, inherited secrets, or persistent workspace.
use std::{env, io, path::{Path,PathBuf}, process::{Command,ExitCode,Stdio}};

fn step(tool: &Path, args: &[&str], cwd: &Path) -> io::Result<bool> {
    let status = Command::new(tool).args(args).current_dir(cwd)
        .stdin(Stdio::null()).stdout(Stdio::inherit()).stderr(Stdio::inherit())
        .status()?;
    Ok(status.success())
}
fn job() -> Result<bool,String> {
    let args:Vec<_> = env::args_os().skip(1).collect();
    if args.len()!=4 { return Err("Expected language, operation, directory, absolute tool".into()); }
    let language=args[0].to_str().ok_or("Language")?;
    let mode=args[1].to_str().ok_or("Operation")?;
    let cwd=PathBuf::from(&args[2]);
    let tool=PathBuf::from(&args[3]);
    if !cwd.is_absolute() || !tool.is_absolute() { return Err("Absolute paths required".into()); }
    let compile_args:Vec<&str> = match language {
        "c" => vec!["-std=c17","-O1","main.c","-o","program"],
        "cpp" => vec!["-std=c++17","-O1","main.cpp","-o","program"],
        "rust" => vec!["--edition=2021","-C","opt-level=1","main.rs","-o","program"],
        "python" if mode=="run" => return step(&tool,&["-I","-B","main.py"],&cwd).map_err(|e|e.to_string()),
        "javascript" if mode=="run" => return step(&tool,&["main.js"],&cwd).map_err(|e|e.to_string()),
        _ => return Err("Unsupported operation".into())
    };
    if mode!="compile" && mode!="run" { return Err("Unsupported mode".into()); }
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
