//! The app around the page: it starts the Lean kernel, carries lines between the two, and opens and
//! saves files. Mathematics happens in Lean, and nothing here knows any.

use std::{collections::HashMap, sync::Mutex};
use tauri::{ipc::Channel, AppHandle, Manager, State, WebviewWindow};
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_fs::FsExt;

#[cfg_attr(mobile, path = "embedded.rs")]
#[cfg_attr(desktop, path = "process.rs")]
mod kernel;

/// The page of each window, by the label of the window.
#[derive(Default)]
struct Pages(Mutex<HashMap<String, Channel<String>>>);

/// A line from the kernel of a window, for its page.
fn deliver(app: &AppHandle, window: &str, line: String) {
    if let Some(c) = app.state::<Pages>().0.lock().unwrap().get(window) {
        let _ = c.send(line);
    }
}

#[tauri::command]
fn kernel_listen(window: WebviewWindow, pages: State<Pages>, channel: Channel<String>) -> Result<(), String> {
    pages.0.lock().unwrap().insert(window.label().into(), channel);
    // every window has a kernel of its own, and a page that was loaded again gets a new one
    kernel::start(window.app_handle(), window.label())
}

#[tauri::command]
fn kernel_send(window: WebviewWindow, line: String) -> Result<(), String> {
    // the protocol has one message per line
    if line.contains('\n') {
        return Err("a message is one line".into());
    }
    kernel::send(window.app_handle(), window.label(), &line)
}

/// Whether there can be more windows than one.
#[tauri::command]
fn many_windows() -> bool {
    cfg!(desktop)
}

/// Opens a window like the one that asks, `step` places down and to the right of it.
#[cfg(desktop)]
#[tauri::command]
async fn window_new(window: WebviewWindow, label: String, step: u32) -> Result<(), String> {
    let app = window.app_handle();
    let mut config = app.config().app.windows.first().cloned().ok_or("no window to copy")?;
    config.label = label;
    let new = || -> tauri::Result<()> {
        let scale = window.scale_factor()?;
        let at = window.outer_position()?.to_logical::<f64>(scale);
        let size = window.inner_size()?.to_logical::<f64>(scale);
        let by = 28.0 * f64::from(step);
        tauri::WebviewWindowBuilder::from_config(app, &config)?
            .position(at.x + by, at.y + by)
            .inner_size(size.width, size.height)
            .build()?;
        Ok(())
    };
    new().map_err(|e| e.to_string())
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

/// The label of the window in front.
#[cfg(target_os = "macos")]
#[derive(Default)]
struct Front(Mutex<String>);

/// The menu that every Mac app has, and in its Window part a way to the next window.
#[cfg(target_os = "macos")]
fn menu(app: &AppHandle) -> tauri::Result<tauri::menu::Menu<tauri::Wry>> {
    use tauri::menu::{Menu, MenuItem, WINDOW_SUBMENU_ID};
    let menu = Menu::default(app)?;
    if let Some(m) = menu.get(WINDOW_SUBMENU_ID).as_ref().and_then(|m| m.as_submenu()) {
        m.append(&MenuItem::with_id(app, "next-window", "Next Window", true, Some("Cmd+`"))?)?;
    }
    Ok(menu)
}

/// Goes round the windows, and leaves out those in the Dock.
#[cfg(target_os = "macos")]
fn next_window(app: &AppHandle) {
    let front = app.state::<Front>().0.lock().unwrap().clone();
    let mut all: Vec<_> = app.webview_windows().into_iter().filter(|(_, w)| !w.is_minimized().unwrap_or(false)).collect();
    all.sort_by(|a, b| a.0.cmp(&b.0));
    if let Some((label, w)) = all.iter().find(|(l, _)| *l > front).or(all.first()) {
        let _ = w.set_focus();
        *app.state::<Front>().0.lock().unwrap() = label.clone();
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let builder = tauri::Builder::default();
    #[cfg(target_os = "macos")]
    let builder = builder.manage(Front::default()).menu(menu).on_menu_event(|app, e| {
        if e.id() == "next-window" {
            next_window(app);
        }
    });
    builder
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .manage(Pages::default())
        .manage(kernel::Kernel::default())
        .invoke_handler(tauri::generate_handler![kernel_listen, kernel_send, many_windows, #[cfg(desktop)] window_new, settings_load, settings_save, notebook_open, notebook_save])
        .setup(|_app| {
            #[cfg(target_os = "ios")]
            whole_screen(_app)?;
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("the app could not start")
        .run(|app, event| match event {
            #[cfg(desktop)]
            tauri::RunEvent::WindowEvent { label, event: tauri::WindowEvent::Destroyed, .. } => {
                app.state::<Pages>().0.lock().unwrap().remove(&label);
                kernel::stop(app, &label);
            }
            #[cfg(target_os = "macos")]
            tauri::RunEvent::WindowEvent { label, event: tauri::WindowEvent::Focused(true), .. } => {
                *app.state::<Front>().0.lock().unwrap() = label;
            }
            tauri::RunEvent::Exit => kernel::stop_all(app),
            _ => {}
        });
}
