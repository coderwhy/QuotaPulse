use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
pub const AGENTS: [&str; 7] = [
    "codex",
    "antigravity",
    "claude",
    "cursor",
    "copilot",
    "gemini",
    "opencode-go",
];
pub const INTERVAL: i64 = 1200;
pub const STALE: i64 = 2700;
#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct Reading {
    pub left: u8,
    pub at: i64,
    pub reset: Option<i64>,
}
impl Reading {
    pub fn new(left: f64, at: i64, reset: Option<i64>) -> Option<Self> {
        if !(0.0..=100.0).contains(&left) || reset.is_some_and(|r| r <= 0 || r >= 253402300800) {
            return None;
        }
        Some(Self {
            left: left.round() as u8,
            at,
            reset,
        })
    }
    pub fn valid(&self, now: i64) -> bool {
        self.left <= 100
            && (now.saturating_sub(86400)..=now.saturating_add(60)).contains(&self.at)
            && self.at > now - 86400
            && self.reset.map_or(now - self.at < STALE, |r| r > now)
    }
}
pub type Rows = BTreeMap<String, Reading>;
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct Sample {
    pub source: String,
    pub rows: Rows,
    pub installed: bool,
    pub failed: bool,
    #[serde(default)]
    pub manual_failure: bool,
}
impl Sample {
    pub fn from(source: &str) -> Self {
        Self {
            source: source.into(),
            ..Self::default()
        }
    }
    pub fn put(&mut self, period: &str, r: Option<Reading>) {
        if let Some(r) = r {
            self.rows.insert(period.into(), r);
        }
    }
    pub fn prune(&mut self, now: i64) {
        self.rows.retain(|_, r| r.valid(now));
    }
    pub fn latest(&self) -> i64 {
        self.rows.values().map(|r| r.at).max().unwrap_or(0)
    }
}
#[derive(Default, Clone, Deserialize, Serialize)]
pub struct Config {
    pub enabled: Option<bool>,
    #[serde(default)]
    pub manual: bool,
    #[serde(default)]
    pub fallback: Rows,
}
pub type Settings = BTreeMap<String, Config>;
pub type Samples = BTreeMap<String, Sample>;
#[derive(Serialize, Default)]
pub struct View {
    pub rows: Rows,
    pub manual: Vec<String>,
    pub warning: bool,
    pub visible: bool,
}
pub fn resolve(sample: &Sample, c: &Config, now: i64, auto_refresh_enabled: bool) -> View {
    let mut v = View::default();
    if !c.manual {
        v.rows = sample.rows.clone();
        v.rows.retain(|_, r| r.valid(now));
        v.warning = sample.manual_failure
            || (auto_refresh_enabled
                && (sample.failed || v.rows.values().any(|r| now - r.at >= STALE)));
    }
    for (k, r) in &c.fallback {
        if r.left <= 100 && r.reset.is_some_and(|t| t > now) && !v.rows.contains_key(k) {
            v.manual.push(k.clone());
            v.rows.insert(k.clone(), r.clone());
        }
    }
    v.visible = c
        .enabled
        .unwrap_or(sample.installed || !v.rows.is_empty() || !c.fallback.is_empty());
    v
}
#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Event {
    pub agent: String,
    pub period: String,
    pub time: i64,
}
pub fn summary(mut events: Vec<Event>, now: i64) -> Vec<Event> {
    events.retain(|e| e.time > now);
    events.sort_by_key(|e| e.time);
    if events.len() > 3 && events[..3].iter().all(|e| e.period == "5h") {
        if let Some(i) = events
            .iter()
            .position(|e| matches!(e.period.as_str(), "7d" | "month"))
        {
            events.swap(2, i)
        }
    }
    events.truncate(3);
    events
}
pub fn horizon(first: chrono::NaiveDate) -> Vec<String> {
    (0..8)
        .filter_map(|i| first.checked_add_days(chrono::Days::new(i)))
        .map(|d| d.to_string())
        .collect()
}
pub fn anchor(area: [i32; 4], size: [i32; 2], point: [i32; 2]) -> [i32; 2] {
    let [x, y, w, h] = area;
    let [a, b] = size;
    [
        (point[0] - a / 2).clamp(x, x + (w - a).max(0)),
        (point[1] - b - 8).clamp(y, y + (h - b).max(0)),
    ]
}
