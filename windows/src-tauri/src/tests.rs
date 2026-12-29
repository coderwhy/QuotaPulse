use crate::{model::*, poll::*, providers::*};
use serde_json::json;
const NOW: i64 = 1800000000;
fn cached(age: i64) -> Sample {
    let mut s = Sample::from("orca");
    s.put("7d", Reading::new(70., NOW - age, Some(NOW + 86400)));
    s
}
fn file(id: &str, account: &str, key: &str, minutes: i64) -> serde_json::Value {
    let k = format!("local|{id}|{account}|{key}");
    json!({"version":1,"series":{k:{"windowMinutes":minutes,"points":[[NOW-10,30,NOW+3600]]}}})
}
#[test]
fn seven_histories() {
    for (id, key, m, p) in [
        ("codex", "weekly", 10080, "7d"),
        ("antigravity", "gemini-5h", 300, "5h"),
        ("claude", "session", 300, "5h"),
        ("cursor", "Other Models", 40000, "other"),
        ("copilot", "AIC", 40000, "AIC"),
        ("gemini", "Flash", 60, "model"),
        ("opencode-go", "monthly", 44000, "month"),
    ] {
        assert_eq!(
            history(&[file(id, "default", key, m)], id, NOW).rows[p].left,
            70
        )
    }
}
#[test]
fn disallow_mixed_accounts_and_named_agy() {
    let id = "antigravity";
    let named = file(id, "a", "gemini-5h", 300);
    assert!(history(std::slice::from_ref(&named), id, NOW)
        .rows
        .is_empty());
    assert!(history(
        &[named, file(id, "default", "gemini-weekly", 10080)],
        id,
        NOW
    )
    .rows
    .is_empty());
}
#[test]
fn lowest_model() {
    let mut second = file("gemini", "default", "Pro", 60);
    second["series"]["local|gemini|default|Pro"]["points"][0][1] = json!(85);
    assert_eq!(
        history(
            &[second, file("gemini", "default", "Flash", 60)],
            "gemini",
            NOW
        )
        .rows["model"]
            .left,
        15
    );
}
#[test]
fn codex_rpc_weekly_only() {
    let data = json!({"result":{"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":10080,"usedPercent":5}}}}});
    let s = codex(&data, NOW, true);
    assert_eq!(s.rows["7d"].left, 95);
    assert_eq!(s.rows.len(), 1);
}
#[test]
fn codex_limited_file_tail() {
    let root = std::env::temp_dir().join(format!("quota-fixture-{}", rand::random::<u64>()));
    let now = chrono::Local::now();
    let dir = root.join(now.format("%Y/%m/%d").to_string());
    std::fs::create_dir_all(&dir).unwrap();
    let line = json!({"timestamp":now.to_rfc3339(),"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"window_minutes":300,"used_percent":8}}}});
    std::fs::write(
        dir.join("rollout-test.jsonl"),
        format!("{line}\n{}\n{line}\n", " ".repeat(1048576)),
    )
    .unwrap();
    let s = session(&root, now.timestamp());
    assert_eq!(s.rows["5h"].left, 92);
    std::fs::remove_dir_all(root).unwrap();
}
#[test]
fn gemini_buckets_only() {
    let v = json!({"command":{"data":{"groups":[{"buckets":[{"id":"gemini-5h","remaining_fraction":0.42},{"id":"gemini-weekly","remaining_fraction":0.6},{"id":"3p-weekly","remaining_fraction":0}]}]}}});
    let s = agy(&v, NOW);
    assert_eq!(s.rows["5h"].left, 42);
    assert_eq!(s.rows["7d"].left, 60);
}
#[test]
fn copilot_finite() {
    let s = copilot(
        &json!({"quota_snapshots":{"chat":{"entitlement":80,"remaining":20},"completions":{"unlimited":true,"percent_remaining":100}}}),
        NOW,
    );
    assert_eq!(s.rows["chat"].left, 25);
    assert_eq!(s.rows.len(), 1)
}
#[test]
fn fresh_is_offline() {
    assert_eq!(
        select(cached(1199), NOW, false, || panic!()).1,
        Attempt::Local
    )
}
#[test]
fn expired_and_manual_call_once() {
    for manual in [true, false] {
        let mut calls = 0;
        let (s, a) = select(cached(if manual { 10 } else { 1200 }), NOW, manual, || {
            calls += 1;
            Some(Sample::default())
        });
        assert!(s.failed);
        assert_eq!(calls, 1);
        assert_eq!(a, Attempt::Failed);
        assert!(!s.rows.is_empty())
    }
}
#[test]
fn single_flight() {
    let mut s = Slot::default();
    assert!(s.begin(NOW, false));
    assert!(!s.begin(NOW + 5000, true));
    s.finish(NOW, Attempt::Ok, 0);
    assert!(!s.begin(NOW + 59, true));
    assert!(s.begin(NOW + 60, true))
}
#[test]
fn jitter_and_wake() {
    for jitter in [0, 30, 60] {
        let mut s = Slot::default();
        s.begin(NOW, false);
        s.finish(NOW, Attempt::Ok, jitter);
        assert!(!s.begin(NOW + 1199 + jitter, false));
        assert!(s.begin(NOW + 1200 + jitter, false));
    }
}
#[test]
fn persisted_backoff() {
    let mut s = Slot::default();
    let mut t = NOW;
    for wait in [1200, 2400, 4800, 4800] {
        assert!(s.begin(t, false));
        s.finish(t, Attempt::Failed, 15);
        s = serde_json::from_str(&serde_json::to_string(&s).unwrap()).unwrap();
        t += wait + 15;
        assert!(!s.begin(t - 1, true));
        assert_eq!(s.automatic, t)
    }
    s.begin(t, false);
    s.finish(t, Attempt::Ok, 0);
    assert_eq!(s.failures, 0)
}
#[test]
fn stale_and_no_reset() {
    let c = Config::default();
    assert!(!resolve(&cached(2699), &c, NOW, true).warning);
    assert!(resolve(&cached(2700), &c, NOW, true).warning);
    assert!(!Reading::new(40., NOW - 2700, None).unwrap().valid(NOW))
}
#[test]
fn calibration_round_trip() {
    let mut c = Config::default();
    c.fallback
        .insert("5h".into(), Reading::new(11., NOW, Some(NOW + 20)).unwrap());
    let c = serde_json::from_str(&serde_json::to_string(&c).unwrap()).unwrap();
    assert_eq!(resolve(&cached(30), &c, NOW, true).rows.len(), 2);
    assert_eq!(resolve(&cached(30), &c, NOW + 20, true).rows.len(), 1)
}
#[test]
fn calendar_rollover() {
    let date = |s: &str| horizon(s.parse().unwrap());
    assert_eq!(date("2026-12-28")[7], "2027-01-04");
    assert_eq!(date("2024-02-28")[1], "2024-02-29")
}
#[test]
fn reserve_cycle() {
    let e = ["5h", "5h", "5h", "7d"]
        .iter()
        .enumerate()
        .map(|(i, p)| Event {
            agent: "codex".into(),
            period: p.to_string(),
            time: NOW + 1 + i as i64,
        })
        .collect();
    let s = summary(e, NOW);
    assert_eq!(s.len(), 3);
    assert_eq!(s[2].period, "7d")
}
#[test]
fn monitor_bounds() {
    assert_eq!(
        anchor([-1920, 0, 1920, 1000], [344, 585], [0, 1070]),
        [-344, 415]
    );
    assert_eq!(anchor([0, 40, 1000, 900], [344, 392], [0, 24]), [0, 40]);
}

#[test]
fn only_manual_failure_warns_when_automatic_is_off() {
    let mut sample = cached(2800);
    let mut c = Config::default();
    assert!(!resolve(&sample, &c, NOW, false).warning);
    sample.failed = true;
    assert!(!resolve(&sample, &c, NOW, false).warning);
    sample.manual_failure = true;
    assert!(resolve(&sample, &c, NOW, false).warning);
    c.manual = true;
    assert!(!resolve(&sample, &c, NOW, false).warning);
}
