//! The app around the page: it starts the Lean kernel, carries lines between the two, and opens and
//! saves files. Mathematics happens in Lean, and nothing here knows any.

use std::sync::Mutex;
use tauri::{ipc::Channel, AppHandle, Manager, State};
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_fs::FsExt;

#[cfg_attr(mobile, path = "embedded.rs")]
#[cfg_attr(desktop, path = "process.rs")]
mod kernel;

#[derive(Default)]
struct Page(Mutex<Option<Channel<String>>>);

/// A line from the kernel, for the page.
fn deliver(app: &AppHandle, line: String) {
    if let Some(c) = app.state::<Page>().0.lock().unwrap().as_ref() {
        let _ = c.send(line);
    }
}

#[tauri::command]
fn kernel_listen(app: AppHandle, page: State<Page>, channel: Channel<String>) -> Result<(), String> {
    *page.0.lock().unwrap() = Some(channel);
    // a page that was loaded again gets a kernel of its own
    kernel::start(&app)
}

#[tauri::command]
fn kernel_send(app: AppHandle, line: String) -> Result<(), String> {
    // the protocol has one message per line
    if line.contains('\n') {
        return Err("a message is one line".into());
    }
    kernel::send(&app, &line)
}

fn settings_file(app: &AppHandle) -> Result<std::path::PathBuf, String> {
    let dir = app.path().app_config_dir().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir.join("ai.json"))
}

#[tauri::command]
fn settings_load(app: AppHandle) -> Result<Option<String>, String> {
    Ok(std::fs::read_to_string(settings_file(&app)?).ok())
}

/// The settings hold the API key, so only the user may read the file.
#[tauri::command]
fn settings_save(app: AppHandle, text: String) -> Result<(), String> {
    use std::io::Write;
    let file = settings_file(&app)?;
    let new = file.with_extension("new");
    let _ = std::fs::remove_file(&new);
    let mut o = std::fs::OpenOptions::new();
    o.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut o, 0o600);
    o.open(&new)
        .and_then(|mut f| f.write_all(text.as_bytes()))
        .and_then(|_| std::fs::rename(&new, &file))
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn notebook_open(app: AppHandle) -> Result<Option<String>, String> {
    let Some(path) = app.dialog().file().add_filter("Markdown", &["md"]).blocking_pick_file() else {
        return Ok(None);
    };
    app.fs().read_to_string(path).map(Some).map_err(|e| e.to_string())
}

#[tauri::command]
async fn notebook_save(app: AppHandle, text: String) -> Result<(), String> {
    use std::io::Write;
    let Some(path) = app.dialog().file().add_filter("Markdown", &["md"]).set_file_name("notebook.md").blocking_save_file() else {
        return Ok(());
    };
    let mut o = tauri_plugin_fs::OpenOptions::new();
    o.write(true).create(true).truncate(true);
    let mut f = app.fs().open(path, o).map_err(|e| e.to_string())?;
    f.write_all(text.as_bytes()).map_err(|e| e.to_string())
}

/// The page has the whole screen, and keeps clear of the clock and the home bar by itself. Without
/// this, iOS before 27 cuts it off above the home bar.
#[cfg(target_os = "ios")]
fn whole_screen(app: &tauri::App) -> tauri::Result<()> {
    use objc2::{msg_send, runtime::AnyObject};
    use tauri::Manager;
    const NEVER: isize = 2; // UIScrollViewContentInsetAdjustmentNever
    let Some(window) = app.get_webview_window("main") else { return Ok(()) };
    window.with_webview(|w| {
        let view = w.inner() as *mut AnyObject;
        // SAFETY: `inner` is the live WKWebView, and this closure runs on the main thread
        unsafe {
            let scroll: *mut AnyObject = msg_send![view, scrollView];
            let _: () = msg_send![scroll, setContentInsetAdjustmentBehavior: NEVER];
        }
    })
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .manage(Page::default())
        .manage(kernel::Kernel::default())
        .invoke_handler(tauri::generate_handler![kernel_listen, kernel_send, settings_load, settings_save, notebook_open, notebook_save])
        .setup(|_app| {
            #[cfg(target_os = "ios")]
            whole_screen(_app)?;
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("the app could not start")
        .run(|app, event| {
            if let tauri::RunEvent::Exit = event {
                kernel::stop(app);
            }
        });
}
