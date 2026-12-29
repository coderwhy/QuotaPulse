use crate::model::*;
use chrono::{DateTime, NaiveDate};
use serde_json::Value as V;
use std::{
    collections::BTreeSet,
    fs,
    io::{Read, Seek, SeekFrom},
    path::Path,
};
fn iso(v: &V) -> Option<i64> {
    let s = v.as_str()?;
    DateTime::parse_from_rfc3339(s)
        .map(|t| t.timestamp())
        .ok()
        .or_else(|| {
            NaiveDate::parse_from_str(s, "%Y-%m-%d")
                .ok()?
                .and_hms_opt(0, 0, 0)
                .map(|t| t.and_utc().timestamp())
        })
}
fn period(m: i64) -> Option<&'static str> {
    match m {
        300 => Some("5h"),
        10080 => Some("7d"),
        _ => None,
    }
}
pub fn codex(v: &V, now: i64, rpc: bool) -> Sample {
    let mut out = Sample::from(if rpc { "rpc" } else { "session" });
    let (limits, at) = if rpc {
        let root = &v["result"];
        let specific = &root["rateLimitsByLimitId"]["codex"];
        let limits = if specific.is_object() {
            specific
        } else {
            &root["rateLimits"]
        };
        if limits["limitId"].as_str().is_some_and(|s| s != "codex") {
            return out;
        }
        (limits, now)
    } else {
        let data = &v["payload"];
        if v["type"] != "event_msg"
            || data["type"] != "token_count"
            || data["rate_limits"]["limit_id"]
                .as_str()
                .is_some_and(|s| s != "codex")
        {
            return out;
        }
        let Some(at) = iso(&v["timestamp"]) else {
            return out;
        };
        (&data["rate_limits"], at)
    };
    for k in ["primary", "secondary"] {
        let row = &limits[k];
        let (m, u, r) = if rpc {
            ("windowDurationMins", "usedPercent", "resetsAt")
        } else {
            ("window_minutes", "used_percent", "resets_at")
        };
        if let (Some(p), Some(used)) = (row[m].as_i64().and_then(period), row[u].as_f64()) {
            out.put(p, Reading::new(100. - used, at, row[r].as_i64()));
        }
    }
    out.prune(now);
    out
}
pub fn agy(v: &V, now: i64) -> Sample {
    let mut out = Sample::from("agy");
    for g in v["command"]["data"]["groups"]
        .as_array()
        .into_iter()
        .flatten()
    {
        for b in g["buckets"].as_array().into_iter().flatten() {
            if b["disabled"] == true {
                continue;
            }
            let key = match b["id"].as_str() {
                Some("gemini-weekly") => "7d",
                Some("gemini-5h") => "5h",
                _ => continue,
            };
            if let Some(f) = b["remaining_fraction"].as_f64() {
                out.put(key, Reading::new(f * 100., now, iso(&b["reset_time"])));
            }
        }
    }
    out.prune(now);
    out
}
pub fn copilot(v: &V, now: i64) -> Sample {
    let mut out = Sample::from("gh");
    let reset = iso(&v["quota_reset_date_utc"]).or_else(|| iso(&v["quota_reset_date"]));
    for (k, p) in [
        ("premium_interactions", "AIC"),
        ("chat", "chat"),
        ("completions", "completion"),
    ] {
        let b = &v["quota_snapshots"][k];
        if b["unlimited"] == true {
            continue;
        }
        if let Some(x) = b["percent_remaining"]
            .as_f64()
            .or_else(|| Some(b["remaining"].as_f64()? * 100. / b["entitlement"].as_f64()?))
        {
            out.put(p, Reading::new(x, now, reset));
        }
    }
    out.prune(now);
    out
}
pub fn history(files: &[V], id: &str, now: i64) -> Sample {
    let mut out = Sample::from("orca");
    let mut accounts = BTreeSet::new();
    let mut buckets = std::collections::BTreeMap::<&str, (&str, Reading)>::new();
    for file in files {
        if file["version"] != 1 {
            continue;
        }
        for (key, val) in file["series"].as_object().into_iter().flatten() {
            let parts: Vec<_> = key.split('|').collect();
            let ["local", agent, account, window] = parts[..] else {
                continue;
            };
            if agent != id || account.is_empty() || window.is_empty() {
                continue;
            }
            let Some(m) = val["windowMinutes"].as_i64().filter(|m| *m > 0) else {
                continue;
            };
            let Some(pt) = val["points"]
                .as_array()
                .and_then(|a| a.last())
                .and_then(V::as_array)
            else {
                continue;
            };
            let [t, u, r] = pt.as_slice() else { continue };
            let (Some(at), Some(used)) = (t.as_i64(), u.as_f64()) else {
                continue;
            };
            if at <= now - 86400 || at > now + 60 {
                continue;
            }
            accounts.insert(account);
            let p = match (id, window, m) {
                ("antigravity", "gemini-5h", 300)
                | ("codex" | "claude" | "opencode-go", "session", 300) => "5h",
                ("antigravity", "gemini-weekly", 10080)
                | ("codex" | "claude" | "opencode-go", "weekly", 10080) => "7d",
                ("cursor", "plan" | "monthly", _) | ("opencode-go", "monthly", _) => "month",
                ("cursor", "Cursor Models", _) => "models",
                ("cursor", "Other Models", _) => "other",
                ("copilot", "AIC", _) => "AIC",
                ("copilot", "Chat", _) => "chat",
                ("copilot", "Completions", _) => "completion",
                ("gemini", _, 60) => "model",
                _ => continue,
            };
            if !r.is_null() && !r.is_i64() {
                continue;
            }
            if let Some(row) = Reading::new(100. - used, at, r.as_i64()) {
                if buckets.get(window).is_none_or(|(_, old)| old.at < at) {
                    buckets.insert(window, (p, row));
                }
            }
        }
    }
    if accounts.len() != 1 || (id == "antigravity" && !accounts.contains("default")) {
        return out;
    }
    for (p, row) in buckets.into_values().filter(|(_, r)| r.valid(now)) {
        if out.rows.get(p).is_none_or(|old| {
            if id == "gemini" {
                row.left < old.left
            } else {
                row.at > old.at
            }
        }) {
            out.put(p, Some(row))
        }
    }
    out
}
pub fn session(root: &Path, now: i64) -> Sample {
    let mut files = vec![];
    for offset in [-86400, 0, 86400] {
        let date = DateTime::from_timestamp(now + offset, 0)
            .unwrap()
            .with_timezone(&chrono::Local);
        for entry in fs::read_dir(root.join(date.format("%Y/%m/%d").to_string()))
            .into_iter()
            .flatten()
            .flatten()
        {
            let name = entry.file_name();
            let name = name.to_string_lossy();
            if !name.starts_with("rollout-") || !name.ends_with(".jsonl") {
                continue;
            }
            if let Ok(meta) = fs::symlink_metadata(entry.path()) {
                if meta.is_file() {
                    if let Ok(t) = meta.modified() {
                        let t = DateTime::<chrono::Utc>::from(t).timestamp();
                        if t >= now - 86400 {
                            files.push((t, entry.path()))
                        }
                    }
                }
            }
        }
    }
    files.sort_by_key(|e| std::cmp::Reverse(e.0));
    let mut best = Sample::default();
    for (_, path) in files.into_iter().take(16) {
        let Ok(mut f) = fs::File::open(path) else {
            continue;
        };
        let Ok(len) = f.seek(SeekFrom::End(0)) else {
            continue;
        };
        if f.seek(SeekFrom::Start(len.saturating_sub(1048576)))
            .is_err()
        {
            continue;
        }
        let mut buf = vec![];
        if f.take(1048576).read_to_end(&mut buf).is_err() {
            continue;
        }
        for line in buf
            .rsplit(|b| *b == 10)
            .filter(|l| l.len() < 65536 && l.windows(13).any(|w| w == br#""rate_limits""#))
        {
            if let Ok(v) = serde_json::from_slice(line) {
                let s = codex(&v, now, false);
                if !s.rows.is_empty() && s.latest() > best.latest() {
                    best = s
                }
            }
        }
    }
    best
}
