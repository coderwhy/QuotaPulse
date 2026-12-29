use crate::{engine::*, model::*};
use std::{collections::BTreeMap, os::windows::io::AsRawHandle, process::Child, ptr::null};
use tauri::{Emitter, Manager, WindowEvent};
use windows_sys::Win32::{
    Foundation::{CloseHandle, HANDLE},
    Graphics::{
        Dwm::DwmSetWindowAttribute,
        Gdi::{CreateRoundRectRgn, DeleteObject, SetWindowRgn},
    },
    System::JobObjects::*,
};
use winreg::{enums::HKEY_CURRENT_USER, RegKey};

pub struct Job(HANDLE);
impl Job {
    pub fn attach(child: &Child) -> Option<Self> {
        unsafe {
            let handle = CreateJobObjectW(null(), null());
            if handle.is_null() {
                return None;
            }
            let job = Self(handle);
            let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
            info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            if SetInformationJobObject(
                handle,
                JobObjectExtendedLimitInformation,
                (&info as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast::<std::ffi::c_void>(),
                std::mem::size_of_val(&info) as u32,
            ) == 0
                || AssignProcessToJobObject(handle, child.as_raw_handle()) == 0
            {
                return None;
            }
            Some(job)
        }
    }
}
impl Drop for Job {
    fn drop(&mut self) {
        unsafe {
            CloseHandle(self.0);
        }
    }
}

#[tauri::command]
fn login(enabled: Option<bool>) -> Result<bool, String> {
    fn change(enabled: Option<bool>) -> std::io::Result<bool> {
        let hkcu = RegKey::predef(HKEY_CURRENT_USER);
        let path = r"Software\Microsoft\Windows\CurrentVersion\Run";
        let value = format!("\"{}\"", std::env::current_exe()?.display());
        let key = if let Some(on) = enabled {
            let (key, _) = hkcu.create_subkey(path)?;
            if on {
                key.set_value("QuotaPulse", &value)?
            } else if key.get_value::<String, _>("QuotaPulse").is_ok() {
                key.delete_value("QuotaPulse")?
            }
            key
        } else {
            match hkcu.open_subkey(path) {
                Ok(k) => k,
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(false),
                Err(e) => return Err(e),
            }
        };
        Ok(key.get_value::<String, _>("QuotaPulse").ok() == Some(value))
    }
    let actual = change(enabled).map_err(|_| "registry".to_string())?;
    if enabled.is_some_and(|v| v != actual) {
        return Err("verification".into());
    }
    Ok(actual)
}

#[tauri::command]
fn auto_refresh(state: tauri::State<'_, Shared>, enabled: Option<bool>) -> Result<bool, String> {
    if let Some(on) = enabled {
        state.set_enabled(on)?;
    }
    Ok(state.enabled())
}
#[tauri::command]
fn installed() -> Vec<&'static str> {
    installed_agents()
}

#[tauri::command]
async fn refresh(
    app: tauri::AppHandle,
    config: Settings,
    manual: bool,
) -> Result<(Samples, Option<i64>), String> {
    tauri::async_runtime::spawn_blocking(move || poll(&app.state::<Shared>(), config, manual))
        .await
        .map_err(|_| "worker".to_string())?
}
#[tauri::command]
fn display(
    samples: Samples,
    config: Settings,
    now: i64,
    state: tauri::State<'_, Shared>,
) -> BTreeMap<String, View> {
    let automatic = state.enabled();
    AGENTS
        .iter()
        .map(|&id| {
            (
                id.to_string(),
                resolve(
                    &samples.get(id).cloned().unwrap_or_default(),
                    &config.get(id).cloned().unwrap_or_default(),
                    now,
                    automatic,
                ),
            )
        })
        .collect()
}
#[tauri::command]
fn calendar(events: Vec<Event>, now: i64) -> (Vec<String>, Vec<Event>) {
    let first = chrono::DateTime::from_timestamp(now, 0)
        .unwrap_or_default()
        .with_timezone(&chrono::Local)
        .date_naive();
    (horizon(first), summary(events, now))
}
#[tauri::command]
fn place(area: [i32; 4], size: [i32; 2], point: [i32; 2]) -> [i32; 2] {
    anchor(area, size, point)
}
#[tauri::command]
fn quit(app: tauri::AppHandle) {
    app.exit(0)
}

// On Windows 11 the transient-window backdrop is Desktop Acrylic.
// Clip the native region before enabling it so the corners stay transparent.
#[tauri::command]
fn glass(window: tauri::Window) {
    round(&window)
}
fn round(window: &tauri::Window) {
    if let (Ok(hwnd), Ok(size), Ok(scale)) =
        (window.hwnd(), window.outer_size(), window.scale_factor())
    {
        if size.width == 0 || size.height == 0 {
            return;
        }
        let radius = (46. * scale).round() as i32;
        unsafe {
            let region = CreateRoundRectRgn(
                0,
                0,
                size.width as i32 + 1,
                size.height as i32 + 1,
                radius,
                radius,
            );
            if region.is_null() {
                return;
            }
            if SetWindowRgn(hwnd.0, region, 1) == 0 {
                DeleteObject(region);
                return;
            }
            let backdrop = 3i32;
            DwmSetWindowAttribute(hwnd.0, 38, (&backdrop as *const i32).cast(), 4);
        }
    }
}
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            let _ = app.emit("reopen", ());
        }))
        .setup(|app| {
            let dir = app.path().app_local_data_dir()?;
            std::fs::create_dir_all(&dir)?;
            // The first WebView IPC reads the refresh preference. Tauri's automatic
            // window creation runs before setup, so build only after registering state.
            app.manage(Shared::load(&dir));
            for config in &app.config().app.windows {
                tauri::WebviewWindowBuilder::from_config(app.handle(), config)?.build()?;
            }
            Ok(())
        })
        .on_window_event(|w, e| match e {
            WindowEvent::CloseRequested { api, .. } => {
                api.prevent_close();
                let _ = w.hide();
                let _ = w.emit("dismissed", w.label());
            }
            WindowEvent::Resized(_) => round(w),
            _ => (),
        })
        .invoke_handler(tauri::generate_handler![
            auto_refresh,
            installed,
            refresh,
            display,
            calendar,
            place,
            login,
            quit,
            glass
        ])
        .run(tauri::generate_context!())
        .expect("Quota Pulse initialization failed")
}
