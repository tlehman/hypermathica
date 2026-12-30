//! On a computer the kernel is a program of its own. A cell can run any Lean code, and Lean code can
//! do anything a program can, so the kernel runs in a sandbox: no network, no writing, no other
//! programs, and no reading of the user's files.

use crate::deliver;
use std::collections::HashMap;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use tauri::{AppHandle, Manager};

/// The kernel of each window, by the label of the window.
#[derive(Default)]
pub struct Kernel(Mutex<HashMap<String, Child>>);

fn end(mut c: Child) {
    let _ = c.kill();
    let _ = c.wait();
}

fn program(app: &AppHandle) -> Result<PathBuf, String> {
    if let Some(p) = std::env::var_os("HYPERKERNEL").filter(|_| cfg!(debug_assertions)) {
        return Ok(p.into());
    }
    let name = if cfg!(windows) { "hyperkernel.exe" } else { "hyperkernel" };
    // beside the program (Linux), or in the app's resources
    let beside = std::env::current_exe().ok().and_then(|e| Some(e.canonicalize().ok()?.parent()?.join("kernel").join(name)));
    let p = match beside.filter(|p| p.exists()) {
        Some(p) => p,
        None => app.path().resource_dir().map_err(|e| e.to_string())?.join("kernel").join(name),
    };
    let p = p.canonicalize().map_err(|_| format!("the kernel is missing: {}", p.display()))?;
    Ok(p)
}

#[cfg(target_os = "macos")]
fn sandboxed(program: &Path) -> Command {
    // in this language the last rule that matches wins
    let profile = r#"(version 1)
(allow default)
(deny network*)
(deny mach-lookup)
(deny appleevent-send)
(deny file-write*)
(allow file-write* (literal "/dev/null"))
(deny process-fork)
(deny process-exec*)
(allow process-exec* (literal (param "KERNEL")))
(deny file-read* (subpath "/Users") (subpath "/Volumes") (subpath "/private/tmp") (subpath "/private/var/folders") (subpath "/private/etc"))
(allow file-read-metadata)
(allow file-read* (subpath (param "HOME_OF_KERNEL")))
"#;
    let mut c = Command::new("/usr/bin/sandbox-exec");
    c.arg("-D").arg(format!("KERNEL={}", program.display()));
    c.arg("-D").arg(format!("HOME_OF_KERNEL={}", program.parent().unwrap().display()));
    c.arg("-p").arg(profile).arg(program);
    c
}

#[cfg(target_os = "linux")]
fn sandboxed(program: &Path) -> Command {
    use landlock::*;
    use std::os::unix::process::CommandExt;
    let home = program.parent().unwrap().to_path_buf();
    let mut c = Command::new(program);
    let rules = move || -> Result<(), RulesetError> {
        let abi = ABI::V4;
        let read = AccessFs::from_read(abi);
        Ruleset::default()
            .handle_access(AccessFs::from_all(abi))?
            .handle_access(AccessNet::from_all(abi))?
            .create()?
            .add_rules(path_beneath_rules([home.as_path()], read))?
            .add_rules(path_beneath_rules(["/lib", "/lib64", "/usr/lib", "/usr/lib64", "/etc/ld.so.cache", "/proc/self", "/sys/devices/system/cpu", "/sys/fs/cgroup"], read))?
            .add_rules(path_beneath_rules(["/dev/null", "/dev/urandom"], AccessFs::from_file(abi)))?
            .restrict_self()?;
        Ok(())
    };
    // SAFETY: between fork and exec; opens a few files and makes three system calls
    unsafe { c.pre_exec(move || rules().map_err(|e| std::io::Error::other(e.to_string()))) };
    c
}

#[cfg(not(any(target_os = "macos", target_os = "linux")))]
fn sandboxed(program: &Path) -> Command {
    Command::new(program)
}

pub fn start(app: &AppHandle, window: &str) -> Result<(), String> {
    let state = app.state::<Kernel>();
    let mut all = state.0.lock().unwrap();
    if let Some(old) = all.remove(window) {
        end(old);
    }
    let program = program(app)?;
    let mut command = sandboxed(&program);
    // the kernel sees none of the environment of the user
    command.env_clear().stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::inherit());
    if cfg!(debug_assertions) {
        for v in ["LEAN_PATH", "HYPERMATHICA_WORLD"] {
            if let Some(x) = std::env::var_os(v) {
                command.env(v, x);
            }
        }
    }
    let mut child = command.spawn().map_err(|e| format!("the kernel did not start: {e}"))?;
    let out = child.stdout.take().unwrap();
    let id = child.id();
    all.insert(window.into(), child);
    drop(all);
    let (app, window) = (app.clone(), window.to_string());
    std::thread::spawn(move || {
        for line in BufReader::new(out).lines().map_while(Result::ok) {
            deliver(&app, &window, line);
        }
        // it ended: say so, unless another has taken its place
        let state = app.state::<Kernel>();
        let mut all = state.0.lock().unwrap();
        if all.get(&window).is_some_and(|c| c.id() == id) {
            let why = all.remove(&window).and_then(|mut c| c.wait().ok()).map_or("it ended".into(), |s| s.to_string());
            drop(all);
            deliver(&app, &window, serde_json::json!({ "event": { "stopped": why } }).to_string());
        }
    });
    Ok(())
}

pub fn send(app: &AppHandle, window: &str, line: &str) -> Result<(), String> {
    let state = app.state::<Kernel>();
    if !state.0.lock().unwrap().contains_key(window) {
        start(app, window)?;
    }
    let mut all = state.0.lock().unwrap();
    let stdin = all.get_mut(window).and_then(|c| c.stdin.as_mut()).ok_or("the kernel is not running")?;
    writeln!(stdin, "{line}").and_then(|_| stdin.flush()).map_err(|e| e.to_string())
}

pub fn stop(app: &AppHandle, window: &str) {
    if let Some(c) = app.state::<Kernel>().0.lock().unwrap().remove(window) {
        end(c);
    }
}

pub fn stop_all(app: &AppHandle) {
    app.state::<Kernel>().0.lock().unwrap().drain().for_each(|(_, c)| end(c));
}
