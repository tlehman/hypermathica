//! On a phone an app may not start programs, so the kernel is a library in this one. It speaks the
//! same protocol. The system keeps the whole app in a sandbox.

use crate::deliver;
use std::ffi::{c_char, CStr, CString};
use std::sync::OnceLock;
use tauri::{AppHandle, Manager};

/// The only window that an app on a phone has.
const WINDOW: &str = "main";

#[derive(Default)]
pub struct Kernel;

static APP: OnceLock<AppHandle> = OnceLock::new();

extern "C" {
    /// Starts Lean on a thread of its own, with its files in `home`; `out` gets every line.
    fn hm_start(home: *const c_char, out: extern "C" fn(*const c_char));
    fn hm_send(line: *const c_char);
}

extern "C" fn out(line: *const c_char) {
    if let Some(app) = APP.get() {
        // SAFETY: the kernel passes a string that ends in 0 and lives during the call
        deliver(app, WINDOW, unsafe { CStr::from_ptr(line) }.to_string_lossy().into_owned());
    }
}

pub fn start(app: &AppHandle, _: &str) -> Result<(), String> {
    if APP.set(app.clone()).is_ok() {
        let home = home(app)?;
        let app = app.clone();
        std::thread::spawn(move || {
            #[cfg(target_os = "android")]
            if let Err(e) = unpack(&app, &home) {
                deliver(&app, WINDOW, serde_json::json!({ "event": { "stopped": format!("Mathlib could not be unpacked: {e}") } }).to_string());
                return;
            }
            let _ = &app;
            let home = CString::new(home.to_string_lossy().as_bytes()).expect("a path has no zeros");
            // SAFETY: called once; the string is copied
            unsafe { hm_start(home.as_ptr(), out) };
        });
    } else {
        // the page was loaded again, and Mathlib is still there
        deliver(app, WINDOW, serde_json::json!({ "event": { "ready": true, "ms": 0, "world": true } }).to_string());
    }
    Ok(())
}

/// Lean maps its files into memory, so they have to be files: on iOS they are in the app, on
/// Android in the app's folder.
fn home(app: &AppHandle) -> Result<std::path::PathBuf, String> {
    let dir = if cfg!(target_os = "ios") { app.path().resource_dir() } else { app.path().app_data_dir() };
    Ok(dir.map_err(|e| e.to_string())?.join("kernel"))
}

/// An APK keeps its files compressed, so on the first start Mathlib is unpacked from it.
#[cfg(target_os = "android")]
fn unpack(app: &AppHandle, home: &std::path::Path) -> Result<(), Box<dyn std::error::Error>> {
    // a new version of the app brings new files
    let version = concat!(env!("CARGO_PKG_VERSION"), " ", env!("HM_PACK"));
    if std::fs::read_to_string(home.join("version")).is_ok_and(|v| v == version) {
        return Ok(());
    }
    deliver(app, WINDOW, serde_json::json!({ "event": { "progress": "unpacking Mathlib, once" } }).to_string());
    let _ = std::fs::remove_dir_all(home);
    std::fs::create_dir_all(home)?;
    // MainActivity says where the APK is
    let mut apk = zip::ZipArchive::new(std::fs::File::open(std::env::var("HM_APK")?)?)?;
    let pack = apk.by_name("assets/kernel.tar.zst")?;
    tar::Archive::new(zstd::stream::read::Decoder::new(pack)?).unpack(home)?;
    // written last: without it, the next start begins again
    std::fs::write(home.join("version"), version)?;
    Ok(())
}

pub fn send(_: &AppHandle, _: &str, line: &str) -> Result<(), String> {
    let line = CString::new(line).map_err(|e| e.to_string())?;
    // SAFETY: the string is copied
    unsafe { hm_send(line.as_ptr()) };
    Ok(())
}

pub fn stop_all(_: &AppHandle) {}
