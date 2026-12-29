import {
  agents,
  ids,
  periods,
  day,
  pad,
  clock,
  countdown,
  text,
  count,
  type Lang,
  type Id,
  type Prefs,
  type Samples,
  type Views,
  type Calendar,
  type Reset,
  type Key,
} from "./core";
import { signal, badge, icon } from "./icons";
export type State = {
  p: Prefs;
  lang: Lang;
  views: Views;
  real: Views;
  samples: Samples;
  order: Id[];
  calendar: Calendar;
  list: Reset[];
  now: number;
  selected: Id;
  preview: boolean;
  login: boolean;
  busy: boolean;
  error: boolean;
};
export const label = (l: Lang, id: Id, p: string) =>
  p === "month" && id === "cursor"
    ? text(l)("plan")
    : ["5h", "7d", "AIC"].includes(p)
      ? p
      : text(l)(p as Key);
export function source(l: Lang, key?: string) {
  return (
    {
      rpc: "Codex RPC",
      session: "Codex " + text(l)("local"),
      agy: "agy · Gemini",
      gh: "GitHub CLI",
      orca: text(l)("history"),
    }[key || ""] || text(l)("nodata")
  );
}
const btn = (
  key: string,
  content: string,
  title = "",
  cl = "",
  disabled = false,
) =>
  `<button data-act="${key}" class="${cl}" title="${title}" ${disabled ? "disabled" : ""}>${content}</button>`;
const dot = (id: Id) => `<i class="dot" style="--ink:${agents[id][1]}"></i>`;
const dateLabel = (d: Date, l: Lang) =>
  l === "zh"
    ? d.getMonth() + 1 + "/" + d.getDate()
    : d.toLocaleString("en-US", { month: "short", day: "numeric" });
export function widget(s: State, popup: boolean) {
  const {
      views,
      lang: l,
      order,
      now,
      list,
      calendar: [days, summary],
    } = s,
    t = text(l);
  const cards = order
    .map((id) => {
      const v = views[id]!,
        keys = periods(id, v.rows),
        low = keys.some((k) => v.rows[k].left <= 20);
      const rows = keys
        .map((k) => {
          let r = v.rows[k],
            name = label(l, id, k),
            width =
              l === "zh"
                ? 24
                : {
                    completion: 69,
                    month: 44,
                    models: 44,
                    model: 44,
                    chat: 34,
                    other: 34,
                  }[k] || 24;
          let meter = Array.from(
            { length: 10 },
            (_, i) =>
              `<i style="--fill:${Math.min(100, Math.max(0, r.left * 10 - i * 100))}%"></i>`,
          ).join("");
          return `<div class="row ${r.left <= 20 ? "low" : ""}" style="--label:${width}px" title="${v.manual.includes(k) ? t("calibrated") : s.preview ? t("preview") : source(l, s.samples[id]?.source)}"><span>${name}</span><div class="meter">${meter}</div><b>${r.left}%</b><span>${r.reset ? countdown(l, r.reset - now) : "—"}</span></div>`;
        })
        .join("");
      return `<article data-id="${id}" style="--ink:${agents[id][1]}">${badge(id)}<section><div class="cardname">${agents[id][0]}${dot(id)}${v.warning ? `<i class="warn" title="${t(s.p.autoRefreshEnabled ? "stale" : "failed")}"></i>` : ""}${low ? `<em>${icon("alert", 11)} ${t("low")}</em>` : ""}</div>${rows || btn("edit", t("empty"), "", "missing")}</section></article>`;
    })
    .join("");
  const entry = (e: Reset) => {
    const d = new Date(e.time * 1000);
    return `<div class="entry">${dot(e.agent)}${agents[e.agent][0]}<span>${label(l, e.agent, e.period)}</span><b>${day(d) === days[0] ? t("today") : dateLabel(d, l)}</b>${clock(d)}</div>`;
  };
  const dates = days
    .map((key, i) => {
      const date = new Date(key + "T12:00:00"),
        items = list.filter((e) => day(new Date(e.time * 1000)) === key);
      return `<div class="day" tabindex="0"><span>${i ? date.toLocaleString(l === "zh" ? "zh-CN" : "en-US", { weekday: l === "zh" ? "narrow" : "short" }) : t("today")}</span><strong>${date.getDate()}</strong><div>${[...new Set(items.map((e) => e.agent))].slice(0, 4).map(dot).join("")}</div><aside>${dateLabel(date, l)}${items.map(entry).join("") || " · " + t("none")}</aside></div>`;
    })
    .join("");
  return `<header data-drag>${signal}Quota Pulse ${s.preview ? `<small>${t("preview")}</small>` : ""}<span class="legend">${t("left")}</span><nav class="${popup ? "always" : ""}">${btn("refresh", icon("refresh"), t("refresh"), s.busy ? "busy" : "", s.busy)}${popup ? "" : btn("pin", icon("pin"), t(s.p.pin ? "unpin" : "pin"), s.p.pin ? "lit" : "")}${btn("settings", icon("gear"), t("settings"))}</nav></header>
<div class="cards" aria-label="${count(l, order.length)}">${cards || btn("settings", t("noAgents"), "", "add")}</div>
<div class="horizon">${icon("calendar", 16)}${t("timeline")}<span>${dateLabel(new Date(days[0] + "T12:00"), l)}　→　${dateLabel(new Date(days[7] + "T12:00"), l)}</span></div>
<div class="days">${dates}</div><div class="rule"></div><div class="summary">${summary.map(entry).join("") || `<div class="entry">${t("none")}</div>`}</div>`;
}
export function settings(s: State) {
  const { lang: l, p, selected: id, samples, real } = s,
    t = text(l),
    c = p.config[id],
    v = real[id],
    sample = samples[id],
    z = l === "zh",
    index = p.order.indexOf(id);
  const opts = (items: string[][], selected: string) =>
    `<div class="seg">${items.map(([key, name]) => btn(key, name, "", selected === key ? "active" : "")).join("")}</div>`;
  const auto = p.order.some((k) => p.config[k].enabled !== undefined);
  const left = p.order
    .map(
      (k) =>
        `<div class="agent ${id === k ? "active" : ""}" data-id="${k}"><input type="checkbox" aria-label="${agents[k][0]}" ${real[k]?.visible ? "checked" : ""} data-toggle="${k}">${badge(k, 25)}${agents[k][0]}${samples[k]?.installed || Object.keys(samples[k]?.rows || {}).length ? dot(k) : ""}</div>`,
    )
    .join("");
  const methods: Record<Id, string> = {
    codex: "Codex RPC · " + t("local") + " · " + t("history"),
    antigravity: "agy · " + t("history"),
    copilot: "GitHub CLI · " + t("history"),
    claude: t("history") + " · Claude Code",
    gemini: t("history") + " · " + t("minimum"),
    cursor: t("history") + " · " + t("billing"),
    "opencode-go": t("history") + " · OpenCode Go",
  };
  const keys = agents[id].slice(2);
  const readings = keys
    .map((k) => {
      const r = v?.rows[k],
        d = new Date((r?.at || 0) * 1000);
      return `<div class="reading">${label(l, id, k)}<b>${r ? r.left + "%" : "—"}</b><span>${r ? (v?.manual.includes(k) ? t("calibrated") : source(l, sample?.source)) + "　" + dateLabel(d, l) + " " + clock(d) + ":" + pad(d.getSeconds()) : t("nodata")}</span></div>`;
    })
    .join("");
  const calibrate = keys
    .map((k) => {
      const r = c.fallback[k],
        value = r || sample?.rows[k],
        d = value?.reset ? new Date(value.reset * 1000) : null;
      return `<div class="cal ${r ? "" : "disabled"}" data-period="${k}"><input type="checkbox" aria-label="${label(l, id, k)}" ${r ? "checked" : ""}>${label(l, id, k)}<input aria-label="${label(l, id, k)} %" type="range" value="${value?.left ?? 0}" ${r ? "" : "disabled"}><b>${value ? value.left + "%" : "—"}</b>${r ? `<input aria-label="${t("time")}" type="datetime-local" value="${d ? day(d) + "T" + clock(d) : ""}" ${d && d.getTime() < Date.now() ? 'class="expired" title="' + t("expired") + '"' : ""}>` : `<span>${d ? d.toLocaleDateString(z ? "zh-CN" : "en-US", z ? {} : { year: "numeric", month: "short", day: "numeric" }) + " " + clock(d) : t("date")}</span>`}</div>`;
    })
    .join("");
  const slider = (k: Key, i: number) =>
    `<label>${t(k)}<b>${p[p.style][i]}%</b><input type="range" data-opt="${i}" value="${p[p.style][i]}"></label>`;
  const toggle = (key: Key, on: boolean, hint = "") =>
    `<label title="${hint}">${t(key)}<input type="checkbox" class="switch" data-switch="${key}" ${on ? "checked" : ""}></label>`;
  return `<header data-drag>${signal}${t("title")}${icon("globe")}${opts(
    [
      ["system", t("system")],
      ["zh", "中文"],
      ["en", "English"],
    ],
    p.lang,
  )}${btn("refresh", icon("refresh") + t("refresh"), "", s.busy ? "busy" : "", s.busy)}</header>
<div class="workspace"><section class="sidebar">${left}<div class="sidefoot">${btn("up", icon("up"), t("up"), "", index === 0)}${btn("down", icon("down"), t("down"), "", index === ids.length - 1)}${auto ? btn("resetAuto", t("resetAuto")) : dot("codex") + t("detected")}</div></section>
<section class="detail"><div class="heading">${badge(id, 36)}<div>${agents[id][0]}<span>${methods[id]}</span></div>${v?.warning ? `<i class="warn" title="${t(s.p.autoRefreshEnabled ? "stale" : "failed")}"></i>` : ""}<b>${c.manual ? t("calibrated") : t("automatic")}</b></div>
${opts(
  [
    ["auto", t("auto")],
    ["manual", t("manual")],
  ],
  c.manual ? "manual" : "auto",
)}
<div class="current"><div>${t("current")}<span>${t("source")}</span></div>${readings}</div>
<h3>${t(c.manual ? "calibration" : "fallback")}</h3><p>${t(c.manual ? "manualHint" : "hint")}</p>${calibrate}</section></div>
<div class="tuning"><div><h3>${icon("tune")}${t("glass")}</h3>${opts(
    [
      ["clear", t("clear")],
      ["smoked", t("smoked")],
    ],
    p.style,
  )}</div>${slider("trans", 0)}${slider("spec", 1)}${btn("restore", t("restore"))}</div>
<footer>${btn("demo", t(s.preview ? "stop" : "demo"))}${toggle("desktop", p.desktop)}${btn("pin", icon("pin"), t(p.pin ? "unpin" : "pin"), p.pin ? "lit" : "")}${toggle("login", s.login)}${toggle("autoRefresh", p.autoRefreshEnabled, t("autoRefreshHint"))}${s.error ? '<span role="alert">' + t("error") + "</span>" : ""}${btn("done", t("done"))}</footer>`;
}
