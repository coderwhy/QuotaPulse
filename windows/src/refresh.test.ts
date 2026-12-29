import { afterEach, expect, test, vi } from "vitest";
import { RefreshTimer } from "./refresh";
import { defaults, restore, text } from "./core";
import { settings, widget, type State } from "./render";

afterEach(() => {
  vi.useRealTimers();
});

test("old preferences default to auto and manual-only survives reload", () => {
  const p = defaults();
  expect(p.autoRefreshEnabled).toBe(true);
  expect(
    restore(JSON.stringify({ ...p, autoRefreshEnabled: undefined }))
      .autoRefreshEnabled,
  ).toBe(true);
  p.autoRefreshEnabled = false;
  expect(restore(JSON.stringify(p))).toEqual(p);
});

test("off ignores startup, wake and agent changes and allows a single manual poll", async () => {
  vi.useFakeTimers();
  const poll = vi.fn(async (_manual: boolean) => Date.now() / 1000 + 1200);
  const timer = new RefreshTimer(false, poll);
  await timer.request();
  timer.wake();
  await timer.request();
  expect(poll).not.toHaveBeenCalled();
  await Promise.all([timer.request(true), timer.request(true)]);
  expect(poll.mock.calls).toEqual([[true]]);
  await vi.advanceTimersByTimeAsync(7200000);
  timer.wake();
  expect(vi.getTimerCount()).toBe(0);
  expect(poll).toHaveBeenCalledTimes(1);
});

test("cancels the deadline and rechecks on enable without replaying missed polls", async () => {
  vi.useFakeTimers();
  const poll = vi.fn(async (_manual: boolean) => Date.now() / 1000 + 1260);
  const timer = new RefreshTimer(true, poll);
  await timer.request();
  expect(vi.getTimerCount()).toBe(1);
  timer.setEnabled(false);
  expect(vi.getTimerCount()).toBe(0);
  await vi.advanceTimersByTimeAsync(3600000);
  timer.wake();
  expect(poll).toHaveBeenCalledTimes(1);
  timer.setEnabled(true);
  await vi.advanceTimersByTimeAsync(1259999);
  expect(poll).toHaveBeenCalledTimes(2);
  await vi.advanceTimersByTimeAsync(1);
  expect(poll).toHaveBeenCalledTimes(3);
  timer.setEnabled(false);
});

test("late completion cannot rearm a disabled timer", async () => {
  vi.useFakeTimers();
  const timer = new RefreshTimer(true, async () => Date.now() / 1000 + 1200);
  const running = timer.request();
  timer.setEnabled(false);
  await running;
  expect(vi.getTimerCount()).toBe(0);
});

test("the bilingual switch only appears in settings", () => {
  for (const lang of ["en", "zh"] as const) {
    const state: State = {
      p: defaults(),
      lang,
      selected: "codex",
      order: [],
      views: {},
      real: {},
      samples: {},
      calendar: [
        [
          "2026-12-29",
          "2026-12-30",
          "2026-12-31",
          "2027-01-01",
          "2027-01-02",
          "2027-01-03",
          "2027-01-04",
          "2027-01-05",
        ],
        [],
      ],
      list: [],
      now: 0,
      preview: false,
      busy: false,
      login: false,
      error: false,
    };
    expect(settings(state)).toContain(text(lang)("autoRefreshHint"));
    expect(settings(state)).toContain(text(lang)("autoRefresh"));
    expect(settings(state)).toContain('data-switch="autoRefresh" checked');
    state.p.autoRefreshEnabled = false;
    expect(settings(state)).not.toContain('data-switch="autoRefresh" checked');
    for (const popup of [true, false]) {
      expect(widget(state, popup)).not.toContain('data-switch="autoRefresh"');
      expect(widget(state, popup)).toContain('data-act="refresh"');
    }
  }
});
