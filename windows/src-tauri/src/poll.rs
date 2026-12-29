use crate::model::*;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
#[derive(Default, Debug, Serialize, Deserialize)]
pub struct Slot {
    pub automatic: i64,
    pub manual: i64,
    pub failures: u8,
    #[serde(skip)]
    pub busy: bool,
}
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Attempt {
    Local,
    Ok,
    Failed,
}
impl Slot {
    pub fn begin(&mut self, now: i64, manual: bool) -> bool {
        let deadline = if manual && self.failures == 0 {
            self.manual
        } else {
            self.automatic
        };
        if self.busy || now < deadline {
            return false;
        }
        self.busy = true;
        self.automatic = now + INTERVAL;
        self.manual = now + 60;
        true
    }
    pub fn finish(&mut self, now: i64, attempt: Attempt, jitter: i64) {
        if !self.busy {
            return;
        }
        self.busy = false;
        self.failures = match attempt {
            Attempt::Ok => 0,
            Attempt::Local => self.failures,
            Attempt::Failed => self.failures.saturating_add(1).min(3),
        };
        self.automatic = now
            + INTERVAL
                * match self.failures {
                    0 | 1 => 1,
                    2 => 2,
                    _ => 4,
                }
            + jitter.clamp(0, 60);
        self.manual = now + 60;
    }
}
pub type Schedule = BTreeMap<String, Slot>;
pub fn select(
    mut local: Sample,
    now: i64,
    manual: bool,
    command: impl FnOnce() -> Option<Sample>,
) -> (Sample, Attempt) {
    local.prune(now);
    if !manual && !local.rows.is_empty() && now - local.latest() < INTERVAL {
        return (local, Attempt::Local);
    }
    let Some(mut remote) = command() else {
        return (local, Attempt::Local);
    };
    remote.prune(now);
    if remote.rows.is_empty() {
        local.failed = true;
        (local, Attempt::Failed)
    } else {
        (remote, Attempt::Ok)
    }
}
