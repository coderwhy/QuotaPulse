use crate::{model::*, poll::*, providers::*};
use chrono::Utc;
use rand::Rng;
use serde_json::Value;
use std::{
    env, fs,
    io::{Read, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{Arc, Mutex},
    thread,
    time::{Duration, Instant},
};

fn home(name: &str) -> Option<PathBuf> {
    env::var_os(name)
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
}
fn histories() -> Vec<Value> {
    ["APPDATA", "LOCALAPPDATA"]
        .into_iter()
        .filter_map(home)
        .filter_map(|root| {
            let path = root.join("Orca/orca-usage-readings.json");
            let m = fs::symlink_metadata(&path).ok()?;
            if !m.is_file() || m.len() > 4194304 {
                return None;
            }
            serde_json::from_reader(fs::File::open(path).ok()?.take(4194304)).ok()
        })
        .collect()
}
fn roots() -> Vec<PathBuf> {
    let mut dirs = vec![];
    for (key, paths) in [
        (
            "USERPROFILE",
            &[
                ".local/bin",
                ".cargo/bin",
                ".bun/bin",
                ".opencode/bin",
                ".npm-global/bin",
                "scoop/shims",
            ][..],
        ),
        ("APPDATA", &["npm", "OpenCode/bin"]),
        (
            "LOCALAPPDATA",
            &[
                "Programs/cursor/resources/app/bin",
                "Programs/Antigravity/bin",
                "Programs/Antigravity IDE/bin",
                "Programs/Google/Antigravity/bin",
                "Programs/GitHub CLI",
                "Microsoft/WinGet/Links",
                "Programs/Claude",
                "Programs/OpenCode",
                "Programs/nodejs",
            ],
        ),
        (
            "ProgramFiles",
            &[
                "GitHub CLI",
                "nodejs",
                "Antigravity/bin",
                "Google/Antigravity/bin",
                "Cursor/resources/app/bin",
            ],
        ),
    ] {
        if let Some(root) = home(key) {
            dirs.extend(paths.iter().map(|dir| root.join(dir)))
        }
    }
    dirs
}
fn find(roots: &[PathBuf], file: &str) -> Option<PathBuf> {
    roots.iter().map(|p| p.join(file)).find(|p| p.is_file())
}
fn detected(id: &str, dirs: &[PathBuf]) -> bool {
    let names: &[&str] = match id {
        "codex" => &[
            "codex.exe",
            "codex.cmd",
            "node_modules/@openai/codex/bin/codex.js",
        ],
        "antigravity" => &["agy.exe", "antigravity.exe", "../Antigravity.exe"],
        "claude" => &["claude.exe", "claude.cmd", "claude-code.exe"],
        "cursor" => &["cursor.cmd", "cursor-agent.exe", "../../Cursor.exe"],
        "gemini" => &["gemini.cmd", "gemini.exe"],
        "copilot" => &["copilot.exe", "copilot.cmd", "GitHub Copilot.exe"],
        _ => &["opencode.exe", "OpenCode.exe", "opencode.cmd"],
    };
    names.iter().any(|name| find(dirs, name).is_some())
        || (id == "copilot"
            && home("USERPROFILE").is_some_and(|p| {
                fs::read_dir(p.join(".vscode/extensions"))
                    .into_iter()
                    .flatten()
                    .flatten()
                    .any(|e| {
                        e.file_name()
                            .to_string_lossy()
                            .starts_with("github.copilot-")
                    })
            }))
}

fn command(id: &str, dirs: &[PathBuf]) -> Option<Command> {
    let exe = match id {
        "codex" => "codex.exe",
        "copilot" => "gh.exe",
        "antigravity" => "agy.exe",
        _ => return None,
    };
    let mut cmd = if let Some(path) = find(dirs, exe) {
        Command::new(path)
    } else if id == "codex" {
        let script = find(dirs, "node_modules/@openai/codex/bin/codex.js")?;
        let mut node = Command::new(find(dirs, "node.exe")?);
        node.arg(script);
        node
    } else {
        return None;
    };
    match id {
        "codex" => cmd.arg("app-server"),
        "copilot" => cmd.args(["api", "--hostname", "github.com", "/copilot_internal/user"]),
        _ => cmd.args(["usage", "--json"]),
    };
    cmd.env("GH_PROMPT_DISABLED", "1")
        .env("AGY_CLI_DISABLE_AUTO_UPDATE", "true")
        .current_dir(home("USERPROFILE")?);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
    }
    Some(cmd)
}

// A disabled generation stays cancelled even after a rapid off/on toggle.
// Manual requests get a separate permit. Neither control path waits on the engine lock.
#[derive(Clone)]
struct Permit(Arc<Mutex<bool>>);
impl Permit {
    fn new(enabled: bool) -> Self {
        Self(Arc::new(Mutex::new(enabled)))
    }
    fn allowed(&self) -> bool {
        self.0.lock().is_ok_and(|on| *on)
    }
    fn run<T>(&self, action: impl FnOnce() -> Option<T>) -> Option<T> {
        let on = self.0.lock().ok()?;
        if *on {
            action()
        } else {
            None
        }
    }
}
fn execute(mut cmd: Command, rpc: bool, permit: &Permit) -> Option<Value> {
    let mut child = permit.run(|| {
        cmd.stdin(if rpc { Stdio::piped() } else { Stdio::null() })
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .ok()
    })?;
    #[cfg(windows)]
    let _job = crate::desktop::Job::attach(&child);
    let pipe = child.stdout.take()?;
    let mut input = child.stdin.take();
    let reader_permit = permit.clone();
    let reader = thread::spawn(move || -> Option<Value> {
        let limited = pipe.take(524289);
        if let Some(ref mut stdin) = input {
            use std::io::{BufRead, BufReader};
            reader_permit.run(|| writeln!(stdin,"{}",r#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"QuotaPulse","version":"1.0"}}}"#).ok())?;
            let mut initialized = false;
            for line in BufReader::new(limited).lines().map_while(Result::ok) {
                let Ok(msg) = serde_json::from_str::<Value>(&line) else {
                    continue;
                };
                if !initialized && msg["id"] == 1 && msg["result"].is_object() {
                    initialized = true;
                    reader_permit.run(|| {
                        writeln!(
                            stdin,
                            "{}",
                            r#"{"method":"initialized"}
{"id":2,"method":"account/rateLimits/read","params":{}}"#
                        )
                        .ok()
                    })?;
                } else if initialized && msg["id"] == 2 {
                    return Some(msg);
                }
            }
            None
        } else {
            serde_json::from_reader(limited).ok()
        }
    });
    let start = Instant::now();
    let ok = loop {
        if !permit.allowed() {
            break false;
        }
        if reader.is_finished() && rpc {
            break true;
        }
        if let Ok(Some(status)) = child.try_wait() {
            if reader.is_finished() {
                break status.success();
            }
        }
        if start.elapsed() >= Duration::from_secs(16) {
            break false;
        }
        thread::sleep(Duration::from_millis(25));
    };
    let _ = child.kill();
    let _ = child.wait();
    if !ok {
        return None;
    }
    reader.join().ok()?
}

fn read(
    id: &str,
    history_files: &[Value],
    now: i64,
    allow: bool,
    manual: bool,
    enabled: bool,
    permit: &Permit,
) -> (Sample, Attempt) {
    let dirs = roots();
    let installed = detected(id, &dirs);
    let mut local = history(history_files, id, now);
    if id == "codex" {
        if let Some(home) = home("USERPROFILE") {
            let s = session(&home.join(".codex/sessions"), now);
            if s.latest() >= local.latest() && !s.rows.is_empty() {
                local = s
            }
        }
    }
    let (mut result, attempt) = select(local, now, manual, || {
        if !allow || !(installed || enabled) {
            return None;
        }
        let cmd = command(id, &dirs)?;
        let v = execute(cmd, id == "codex", permit).unwrap_or_default();
        Some(match id {
            "codex" => codex(&v, now, true),
            "antigravity" => agy(&v, now),
            _ => copilot(&v, now),
        })
    });
    result.installed = installed;
    (result, attempt)
}

fn persist(path: &Path, data: &impl serde::Serialize) -> Result<(), String> {
    let tmp = path.with_extension("tmp");
    let bytes = serde_json::to_vec(data).map_err(|_| "storage")?;
    fs::write(&tmp, bytes)
        .and_then(|_| fs::rename(tmp, path))
        .map_err(|_| "storage".into())
}
#[derive(Default)]
pub struct Engine {
    slots: Schedule,
    samples: Samples,
}
impl Engine {
    pub fn load(path: &Path) -> Self {
        Self {
            slots: fs::read(path)
                .ok()
                .and_then(|b| serde_json::from_slice(&b).ok())
                .unwrap_or_default(),
            samples: Samples::new(),
        }
    }
}
#[derive(serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct Preferences {
    auto_refresh_enabled: bool,
}
impl Default for Preferences {
    fn default() -> Self {
        Self {
            auto_refresh_enabled: true,
        }
    }
}

pub struct Shared {
    engine: Mutex<Engine>,
    path: PathBuf,
    automatic: Mutex<Permit>,
}
impl Shared {
    pub fn load(dir: &Path) -> Self {
        let path = dir.join("schedule.json");
        let enabled = match fs::read(dir.join("preferences.json")) {
            Ok(data) => {
                serde_json::from_slice::<Preferences>(&data).is_ok_and(|p| p.auto_refresh_enabled)
            }
            Err(e) => e.kind() == std::io::ErrorKind::NotFound,
        };
        Self {
            engine: Mutex::new(Engine::load(&path)),
            path,
            automatic: Mutex::new(Permit::new(enabled)),
        }
    }
    pub fn enabled(&self) -> bool {
        self.automatic.lock().is_ok_and(|p| p.allowed())
    }
    pub fn set_enabled(&self, enabled: bool) -> Result<(), String> {
        let mut current = self.automatic.lock().map_err(|_| "busy")?;
        let mut on = current.0.lock().map_err(|_| "busy")?;
        persist(
            &self.path.with_file_name("preferences.json"),
            &Preferences {
                auto_refresh_enabled: enabled,
            },
        )?;
        if *on != enabled {
            *on = false;
            drop(on);
            *current = Permit::new(enabled);
        }
        Ok(())
    }
    fn permit(&self, manual: bool) -> Result<Permit, String> {
        if manual {
            return Ok(Permit::new(true));
        }
        self.automatic
            .lock()
            .map(|p| p.clone())
            .map_err(|_| "busy".into())
    }
}

pub fn installed_agents() -> Vec<&'static str> {
    let dirs = roots();
    AGENTS
        .into_iter()
        .filter(|id| detected(id, &dirs))
        .collect()
}
fn snapshot(engine: &Engine, config: &Settings, enabled: bool) -> (Samples, Option<i64>) {
    let next = engine
        .slots
        .iter()
        .filter(|(id, _)| {
            config
                .get(*id)
                .is_none_or(|c| !c.manual && c.enabled != Some(false))
        })
        .map(|(_, slot)| slot.automatic)
        .min();
    (engine.samples.clone(), next.filter(|_| enabled))
}
pub fn poll(
    state: &Shared,
    config: Settings,
    manual: bool,
) -> Result<(Samples, Option<i64>), String> {
    let permit = state.permit(manual)?;
    let mut engine = state.engine.lock().map_err(|_| "busy")?;
    if !permit.allowed() {
        return Ok((engine.samples.clone(), None));
    }
    let now = Utc::now().timestamp();
    let mut due = vec![];
    for id in AGENTS {
        let c = config.get(id).cloned().unwrap_or_default();
        let on = !c.manual && c.enabled != Some(false);
        let reserved = on
            && engine
                .slots
                .entry(id.into())
                .or_default()
                .begin(now, manual);
        if !on {
            let existing = engine.samples.entry(id.into()).or_default();
            existing.installed = detected(id, &roots());
            continue;
        }
        if reserved || !engine.samples.contains_key(id) {
            due.push((id, reserved, c.enabled == Some(true)))
        }
    }
    if due.is_empty() {
        return Ok(snapshot(&engine, &config, state.enabled()));
    }
    if let Err(e) = persist(&state.path, &engine.slots) {
        for slot in engine.slots.values_mut() {
            slot.busy = false
        }
        return Err(e);
    }
    let files = histories();
    thread::scope(|scope| {
        let tasks: Vec<_> = due
            .into_iter()
            .map(|(id, allow, enabled)| {
                let history = &files;
                let permit = &permit;
                (
                    id,
                    allow,
                    scope.spawn(move || read(id, history, now, allow, manual, enabled, permit)),
                )
            })
            .collect();
        for (id, allow, task) in tasks {
            let (mut s, a) = task.join().unwrap_or((Sample::default(), Attempt::Failed));
            let cancelled = !permit.allowed();
            if allow {
                engine.slots.get_mut(id).unwrap().finish(
                    Utc::now().timestamp(),
                    if cancelled { Attempt::Local } else { a },
                    rand::thread_rng().gen_range(0..=60),
                );
            }
            if cancelled {
                continue;
            }
            s.manual_failure = manual && a == Attempt::Failed;
            s.failed = engine.slots.get(id).is_some_and(|slot| slot.failures > 0);
            engine.samples.insert(id.to_string(), s);
        }
    });
    persist(&state.path, &engine.slots)?;
    Ok(snapshot(&engine, &config, state.enabled()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn with_storage(test: impl FnOnce(&Path)) {
        let dir = env::temp_dir().join(format!("quota-refresh-{}", rand::random::<u64>()));
        fs::create_dir(&dir).unwrap();
        test(&dir);
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn default_legacy_disabled_and_corrupt_preferences() {
        with_storage(|dir| {
            assert!(Shared::load(dir).enabled());
            let path = dir.join("preferences.json");
            fs::write(&path, "{}").unwrap();
            let state = Shared::load(dir);
            assert!(state.enabled());
            state.set_enabled(false).unwrap();
            let json: Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
            assert_eq!(json["autoRefreshEnabled"], false);
            assert!(!Shared::load(dir).enabled());
            state.set_enabled(true).unwrap();
            assert!(Shared::load(dir).enabled());
            fs::write(path, "{").unwrap();
            assert!(!Shared::load(dir).enabled());
        });
    }

    #[test]
    fn disabled_start_wake_and_agent_change_leave_manual_slot_free() {
        with_storage(|dir| {
            Shared::load(dir).set_enabled(false).unwrap();
            let state = Shared::load(dir);
            let mut config = Settings::new();
            for enabled in [None, None, Some(false), Some(true)] {
                config.entry("codex".into()).or_default().enabled = enabled;
                let (samples, due) = poll(&state, config.clone(), false).unwrap();
                assert!(samples.is_empty() && due.is_none());
                assert!(!state.path.exists());
            }
            let mut engine = state.engine.lock().unwrap();
            let slot = engine.slots.entry("codex".into()).or_default();
            assert!(slot.begin(100, true));
            let permit = state.permit(true).unwrap();
            let (_, a) = select(Sample::default(), 100, true, || {
                permit.run(|| {
                    let mut data = Sample::from("rpc");
                    data.put("7d", Reading::new(80., 100, Some(4000)));
                    Some(data)
                })
            });
            assert_eq!(a, Attempt::Ok);
            slot.finish(100, a, 30);
            assert!(!slot.begin(159, true));
            assert!(snapshot(&engine, &config, state.enabled()).1.is_none());
            state.set_enabled(true).unwrap();
            assert_eq!(snapshot(&engine, &config, state.enabled()).1, Some(1330));
        });
    }

    #[test]
    fn cancellation_survives_rapid_reenable_and_spares_manual_requests() {
        with_storage(|dir| {
            let state = Shared::load(dir);
            let automatic = state.permit(false).unwrap();
            let manual = state.permit(true).unwrap();
            state.set_enabled(false).unwrap();
            assert!(!state.permit(false).unwrap().allowed());
            assert!(manual.allowed());
            state.set_enabled(true).unwrap();
            assert!(automatic.run::<()>(|| panic!("late command")).is_none());
            assert!(state.permit(false).unwrap().allowed());
        });
    }
}
