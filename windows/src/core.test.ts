import { test, expect } from "vitest";
import {
  count,
  countdown,
  defaults,
  demo,
  demoIds,
  demoTime,
  events,
  periods,
  preset,
  previewCalendar,
  restore,
  strings,
  text,
  ids,
} from "./core";
import { badge } from "./icons";
import { label } from "./render";

test("both languages cover every key", () => {
  for (const [zh, en] of Object.values(strings)) {
    expect(zh.trim()).not.toBe("");
    expect(en).toMatch(/[a-z]/i);
    expect(en).not.toMatch(/[\u4e00-\u9fff]/);
  }
  expect(text("zh")("login")).toBe("开机自启动");
});
test("agent counts", () => {
  expect(count("en", 1)).toBe("1 Agent");
  expect(count("en", 0)).toBe("0 Agents");
  expect(count("en", 7)).toBe("7 Agents");
  expect(count("zh", 7)).toBe("7 个 Agent");
});
test("day hour and minute countdown", () => {
  expect(countdown("zh", 162 * 3600)).toBe("6天 18时");
  expect(countdown("zh", 126 * 60)).toBe("2时 6分");
  expect(countdown("zh", 43 * 60)).toBe("43分");
  expect(countdown("en", 247 * 60)).toBe("4h 7m");
  expect(countdown("en", 1)).toBe("1m");
  expect(countdown("en", -1)).toBe("0m");
});
test("preset tuning round trip", () => {
  const p = defaults();
  p.clear[0] = 43;
  p.smoked[1] = 19;
  p.lang = "zh";
  p.style = "smoked";
  const saved = restore(JSON.stringify(p));
  expect(saved).toEqual(p);
  saved.smoked = preset("smoked");
  expect(saved.smoked).toEqual([29, 55]);
  expect(saved.clear).toEqual([43, 72]);
  expect(preset("clear")).toEqual([66, 72]);
});
test("corrupt preferences", () => {
  expect(restore("{")).toEqual(defaults());
  expect(restore(null)).toEqual(defaults());
});
test("seven marks and periods", () => {
  expect(ids).toHaveLength(7);
  for (const id of ids) expect(badge(id)).toContain("<svg");
  expect(label("en", "cursor", "month")).toBe("Plan");
  expect(label("zh", "opencode-go", "month")).toBe("月度");
  expect(periods("codex", { "7d": { left: 95, reset: null, at: 1 } })).toEqual([
    "7d",
  ]);
});
test("fixed preview crosses year and retains cycle", () => {
  const [days, summary] = previewCalendar(
    events(demoIds, demo(), demoTime),
    demoTime,
  );
  expect(days[7]).toBe("2027-01-04");
  expect(summary.map((e) => e.agent)).toEqual([
    "claude",
    "codex",
    "opencode-go",
  ]);
  expect(summary[2].period).toBe("7d");
});
test("fallback and ordering persist", () => {
  const p = defaults();
  p.order.reverse();
  p.config.codex.fallback["5h"] = { left: 22, at: 12, reset: 900 };
  expect(restore(JSON.stringify(p))).toEqual(p);
});
