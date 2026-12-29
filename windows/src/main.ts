import "./style.css";
import { RefreshTimer } from "./refresh";
import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import {
  restore,
  ids,
  demo,
  demoTime,
  demoIds,
  events,
  previewCalendar,
  preset,
  type Id,
  type Views,
  type Samples,
  type Calendar,
  type Lang,
} from "./core";
import { settings, widget, type State } from "./render";
import {
  native,
  win,
  limit,
  resize,
  desktop,
  updateTray,
  createTray,
  type Point,
} from "./native";

const q = new URLSearchParams(location.search);
const view = win?.label || q.get("view") || "widget",
  editor = view === "settings",
  popup = view === "popup";
const root = document.querySelector("main")!;
root.className = view;
if (!native)
  document.body.className = "studio " + (q.has("white") ? "white" : "");
const bus = new BroadcastChannel("quota-pulse");
let p = restore(localStorage.getItem("prefs")),
  preview = !native && view === "widget" && !q.has("live"),
  selected: Id = "codex";
let samples: Samples = {},
  busy = false,
  error = false,
  login = false,
  painting = 0,
  blurred = 0,
  active = false;
let scheduler: RefreshTimer | undefined;
let last: State;
const second = () => Math.floor(Date.now() / 1000);
const demoDate = new Date(2026, 11, 29, 13, 21, 15).getTime() / 1000;
if (!native) {
  if (q.has("lang")) p.lang = q.get("lang") as Lang;
  login = true;
  samples = {
    codex: {
      installed: true,
      failed: false,
      source: "rpc",
      rows: {
        "7d": {
          left: 95,
          at: demoDate,
          reset: new Date(2027, 0, 5, 7, 32).getTime() / 1000,
        },
      },
    },
    antigravity: {
      installed: true,
      failed: false,
      source: "agy",
      rows: {
        "5h": { left: 89, at: demoDate, reset: demoDate + 4 * 3600 },
        "7d": { left: 72, at: demoDate, reset: demoDate + 234000 },
      },
    },
  };
}
function offline(): Views {
  return Object.fromEntries(
    ids.map((id) => {
      const c = p.config[id],
        raw = c.manual ? {} : samples[id]?.rows || {},
        rows = { ...c.fallback, ...raw };
      return [
        id,
        {
          rows,
          manual: Object.keys(c.fallback).filter((k) => !(k in raw)),
          visible:
            c.enabled ??
            (!!samples[id]?.installed || !!Object.keys(rows).length),
          warning: false,
        },
      ];
    }),
  );
}
function optics() {
  const [a, r] = p[p.style];
  root.style.setProperty("--a", String(a / 100));
  root.style.setProperty("--r", String(r / 100));
  root
    .querySelectorAll<HTMLInputElement>("input[type=range]")
    .forEach((el) => el.style.setProperty("--v", el.value + "%"));
}
async function render() {
  const ticket = ++painting;
  const lang: Lang =
    p.lang === "system"
      ? navigator.language.startsWith("zh")
        ? "zh"
        : "en"
      : p.lang;
  document.documentElement.lang = lang === "zh" ? "zh-CN" : "en";
  const time = native ? second() : demoDate;
  const real = native
    ? await invoke<Views>("display", { samples, config: p.config, now: time })
    : offline();
  const now = preview ? demoTime : time,
    views = preview ? demo() : real,
    order = preview ? demoIds : p.order.filter((k) => real[k]?.visible);
  const list = events(order, views, now);
  const calendar = native
    ? await invoke<Calendar>("calendar", { events: list, now })
    : previewCalendar(list, now);
  if (ticket !== painting) return;
  last = {
    p,
    selected,
    lang,
    order,
    views,
    real,
    calendar,
    list,
    now,
    samples,
    busy,
    preview,
    login,
    error,
  };
  const scroll = root.querySelector(".cards")?.scrollTop || 0;
  root.innerHTML = editor ? settings(last) : widget(last, popup);
  if (scroll) root.querySelector(".cards")!.scrollTop = scroll;
  optics();
  if (win && !editor) {
    await resize(root);
    if (!popup) {
      await desktop(p, preview);
      await updateTray(p, lang, order, views, preview);
    }
  }
}
function save(sliding = false) {
  localStorage.setItem("prefs", JSON.stringify(p));
  if (sliding) optics();
  else void render();
}
function previewMode(on: boolean) {
  preview = on;
  bus.postMessage({ preview });
  void render();
}
async function refresh(manual = false) {
  if (!manual && !p.autoRefreshEnabled) return;
  if (!native) {
    busy = true;
    await render();
    setTimeout(() => {
      busy = false;
      void render();
    }, 700);
    return;
  }
  if (view !== "widget") {
    bus.postMessage({ refresh: manual });
    return;
  }
  await scheduler?.request(manual);
}
async function poll(manual: boolean): Promise<number | null> {
  if (manual) {
    busy = true;
    bus.postMessage({ busy });
    void render();
  }
  try {
    const [next, due] = await invoke<[Samples, number | null]>("refresh", {
      config: p.config,
      manual,
    });
    if (manual) await new Promise((resolve) => setTimeout(resolve, 650));
    error = false;
    if (JSON.stringify(samples) !== JSON.stringify(next) || manual) {
      samples = next;
      bus.postMessage({ samples, busy: false });
    }
    return due;
  } catch {
    error = true;
    bus.postMessage({ error: true, busy: false });
    return second() + 1200;
  } finally {
    busy = false;
    void render();
  }
}
async function hide() {
  active = false;
  await win?.hide();
}
async function show(which: string, id?: Id, point?: Point, force = false) {
  if (view !== which) {
    bus.postMessage({ which, id, point, force });
    return;
  }
  if (popup && !force && (active || Date.now() - blurred < 300)) {
    await hide();
    return;
  }
  if (id) selected = id;
  if (editor) await checkLogin();
  if (popup) {
    await limit(point);
    root.classList.remove("showing");
  }
  await render();
  if (editor) await win?.center();
  await win?.show();
  await win?.setFocus();
  if (popup) {
    active = true;
    root.classList.add("showing");
  }
}
async function checkLogin(enabled?: boolean) {
  try {
    login = native
      ? await invoke<boolean>("login", { enabled: enabled ?? null })
      : (enabled ?? login);
    error = false;
  } catch {
    error = true;
  }
}
async function action(key: string, point?: Point, id?: Id) {
  switch (key) {
    case "quit":
      if (native) await invoke("quit");
      return;
    case "done":
      if (preview) previewMode(false);
      await hide();
      return;
    case "refresh":
      return refresh(true);
    case "popup":
      return show("popup", undefined, point);
    case "settings":
    case "edit":
    case "agent":
      if (id) selected = id;
      if (editor) {
        void render();
        return;
      }
      if (popup) await hide();
      return show("settings", id);
    case "demo":
      previewMode(!preview);
      return;
    case "pin":
      p.pin = !p.pin;
      break;
    case "desktop":
      p.desktop = !p.desktop;
      break;
    case "autoRefresh": {
      const enabled = !p.autoRefreshEnabled;
      try {
        p.autoRefreshEnabled = native
          ? await invoke<boolean>("auto_refresh", { enabled })
          : enabled;
        error = false;
      } catch {
        error = true;
        void render();
        return;
      }
      break;
    }
    case "login":
      await checkLogin(!login);
      void render();
      return;
    case "system":
    case "zh":
    case "en":
      p.lang = key;
      break;
    case "clear":
    case "smoked":
      p.style = key;
      break;
    case "restore":
      p[p.style] = preset(p.style);
      break;
    case "auto":
    case "manual":
      p.config[selected].manual = key === "manual";
      break;
    case "resetAuto":
      for (const id of ids) delete p.config[id].enabled;
      break;
    case "up":
    case "down": {
      const i = p.order.indexOf(selected),
        j = i + (key === "up" ? -1 : 1);
      if (p.order[j]) [p.order[i], p.order[j]] = [p.order[j], p.order[i]];
      break;
    }
    default:
      return;
  }
  save();
  if (key === "auto" || key === "resetAuto") void refresh();
}
root.addEventListener("click", (e) => {
  const el = e.target as HTMLElement;
  if (el.closest("input,label")) return;
  const id = el.closest<HTMLElement>("[data-id]")?.dataset.id as Id | undefined;
  const key = el.closest<HTMLElement>("[data-act]")?.dataset.act;
  if (key) void action(key, undefined, id);
  else if (
    id &&
    (editor ||
      e.detail === 2 ||
      el.closest("article")?.querySelector(".missing"))
  )
    void action("agent", undefined, id);
});
root.addEventListener("mousedown", (e) => {
  const el = e.target as HTMLElement;
  if (
    !win ||
    e.button !== 0 ||
    el.closest("button,input,nav,label") ||
    popup ||
    (editor && !el.closest("header"))
  )
    return;
  const x = e.screenX,
    y = e.screenY;
  function move(ev: MouseEvent) {
    if (Math.hypot(ev.screenX - x, ev.screenY - y) > 4) {
      stop();
      void win?.startDragging();
    }
  }
  function stop() {
    window.removeEventListener("mousemove", move);
    window.removeEventListener("mouseup", stop);
  }
  window.addEventListener("mousemove", move);
  window.addEventListener("mouseup", stop);
});
root.addEventListener("input", (e) => {
  const el = e.target as HTMLInputElement;
  if (el.type !== "range") return;
  const opt = el.dataset.opt;
  el.parentElement!.querySelector("b")!.textContent = el.value + "%";
  if (opt) p[p.style][Number(opt)] = Number(el.value);
  else
    p.config[selected].fallback[el.parentElement!.dataset.period!].left =
      Number(el.value);
  save(true);
});
root.addEventListener("change", (e) => {
  const el = e.target as HTMLInputElement;
  if (el.type === "range") {
    if (el.dataset.opt === undefined) void render();
    return;
  }
  if (el.dataset.switch) {
    void action(el.dataset.switch);
    return;
  }
  if (el.dataset.toggle) {
    p.config[el.dataset.toggle as Id].enabled = el.checked;
    save();
    void refresh();
    return;
  }
  const k = el.parentElement?.dataset.period;
  if (!k) return;
  const f = p.config[selected].fallback,
    raw = samples[selected]?.rows[k],
    now = second();
  if (el.type === "checkbox") {
    if (!el.checked) delete f[k];
    else
      f[k] = {
        left: raw?.left ?? 50,
        at: now,
        reset:
          raw?.reset ??
          now + (k === "5h" ? 18000 : k === "7d" ? 604800 : 2592000),
      };
  } else if (el.value)
    f[k].reset = Math.floor(new Date(el.value).getTime() / 1000);
  save();
});
window.addEventListener("keydown", (e) => {
  if (e.key === "Escape") {
    if (!editor && !popup) return;
    if (popup) void hide();
    else void action("done");
    return;
  }
  if (!e.ctrlKey) return;
  const key = (
    { r: "refresh", ",": "settings", q: "quit" } as Record<string, string>
  )[e.key.toLowerCase()];
  if (key) {
    e.preventDefault();
    void action(key);
  }
});
function syncPreferences() {
  p = restore(localStorage.getItem("prefs"));
  scheduler?.setEnabled(p.autoRefreshEnabled);
}
bus.onmessage = ({ data }) => {
  if (data.which) {
    if (view === data.which)
      void show(data.which, data.id, data.point, data.force);
    return;
  }
  if (data.request) {
    if (view === "widget") bus.postMessage({ samples, preview, busy });
    return;
  }
  if ("refresh" in data) {
    if (view === "widget") {
      syncPreferences();
      void refresh(data.refresh);
    }
    return;
  }
  if ("preview" in data) preview = data.preview;
  if (data.samples) samples = data.samples;
  if ("busy" in data) busy = data.busy;
  error = !!data.error;
  void render();
};
window.addEventListener("storage", (e) => {
  if (e.key === "prefs") {
    syncPreferences();
    void render();
  }
});
window.addEventListener("languagechange", () => void render());
async function init() {
  if (win) {
    p.autoRefreshEnabled = await invoke<boolean>("auto_refresh", {
      enabled: null,
    });
    await invoke("glass");
    await win.onCloseRequested(async (e) => {
      e.preventDefault();
      if (editor && preview) previewMode(false);
      if (view === "widget") {
        p.desktop = false;
        save();
      } else await hide();
    });
    if (!editor) await limit();
    if (popup) {
      await win.onFocusChanged(({ payload }) => {
        if (!payload && active) {
          blurred = Date.now();
          void hide();
        }
      });
    }
    if (view === "widget") {
      // Seed detection even on a manual-only cold start, without a quota query.
      for (const id of await invoke<Id[]>("installed"))
        samples[id] = { installed: true, failed: false, rows: {}, source: "" };
      scheduler = new RefreshTimer(p.autoRefreshEnabled, poll);
      localStorage.setItem("prefs", JSON.stringify(p));
      bus.postMessage({ samples, preview, busy });
      await createTray(action);
      await listen("reopen", () => show("settings"));
      await win.onMoved(({ payload }) => {
        localStorage.setItem(
          "position",
          JSON.stringify({ x: payload.x, y: payload.y }),
        );
      });
      await win.onScaleChanged(async () => {
        await limit();
        void render();
      });
    } else bus.postMessage({ request: true });
  }
  await render();
  if (win && view === "widget") {
    void refresh();
    // Recheck wall time after sleep, without replaying skipped intervals.
    setInterval(() => {
      scheduler?.wake();
      void render();
    }, 10000);
  }
  if (win && popup)
    setInterval(() => {
      if (active) void render();
    }, 10000);
}
init().catch(async () => {
  error = true;
  await render();
  await win?.show();
});
