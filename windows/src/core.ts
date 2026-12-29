export const agents = {
  codex: ["Codex", "#79ebc1", "5h", "7d"],
  antigravity: ["Antigravity", "#8eccff", "5h", "7d"],
  claude: ["Claude Code", "#ffb28a", "5h", "7d"],
  cursor: ["Cursor", "#b8bcff", "month", "models", "other"],
  copilot: ["GitHub Copilot", "#a0e4f5", "AIC", "chat", "completion"],
  gemini: ["Gemini CLI", "#77e5f8", "model"],
  "opencode-go": ["OpenCode", "#d1adff", "5h", "7d", "month"],
};
export type Id = keyof typeof agents;
export const ids = Object.keys(agents) as Id[];
export type Row = { left: number; reset: number | null; at: number };
export type Rows = Record<string, Row>;
export type Sample = {
  installed: boolean;
  source: string;
  rows: Rows;
  failed: boolean;
};
export type Samples = Partial<Record<Id, Sample>>;
export type Config = { enabled?: boolean; manual: boolean; fallback: Rows };
export type View = {
  visible: boolean;
  rows: Rows;
  manual: string[];
  warning: boolean;
};
export type Views = Partial<Record<Id, View>>;
export type Reset = { agent: Id; period: string; time: number };
export type Calendar = [string[], Reset[]];
export type Lang = "zh" | "en";
export type Style = "clear" | "smoked";
export const preset = (style: Style) =>
  style === "clear" ? [66, 72] : [29, 55];
export const defaults = () => ({
  lang: "system" as Lang | "system",
  style: "clear" as Style,
  clear: preset("clear"),
  smoked: preset("smoked"),
  desktop: true,
  autoRefreshEnabled: true,
  pin: false,
  order: [...ids],
  config: Object.fromEntries(
    ids.map((id) => [id, { manual: false, fallback: {} }]),
  ) as Record<Id, Config>,
});
export type Prefs = ReturnType<typeof defaults>;
export function restore(s: string | null): Prefs {
  try {
    const p = JSON.parse(s || "null");
    if (
      p &&
      ids.every((id) => p.order.includes(id) && p.config[id]?.fallback) &&
      p.order.length === ids.length &&
      ["clear", "smoked"].includes(p.style) &&
      ["en", "zh", "system"].includes(p.lang) &&
      [p.clear, p.smoked].every(
        (a) =>
          a.length === 2 &&
          a.every((x: number) => Number.isFinite(x) && x >= 0 && x <= 100),
      )
    )
      return { ...p, autoRefreshEnabled: p.autoRefreshEnabled !== false };
  } catch {}
  return defaults();
}
export const strings = {
  title: ["Agent 管理与数据源校准", "Agents & Calibration"],
  system: ["跟随系统", "System"],
  refresh: ["刷新额度", "Refresh Quotas"],
  preview: ["示例", "Preview"],
  left: ["剩余 / 重置倒计时", "Left / Resets in"],
  low: ["额度偏低", "Low quota"],
  timeline: ["重置日程", "Reset Horizon"],
  today: ["今天", "Today"],
  empty: ["暂无数据 · 点击校准", "No data · Calibrate"],
  none: ["暂无重置日程", "No upcoming resets"],
  nodata: ["暂无数据", "No data"],
  noAgents: ["点击设置添加 Agent", "Open settings to add agents"],
  settings: ["设置…", "Settings…"],
  quit: ["退出 Quota Pulse", "Quit Quota Pulse"],
  show: ["显示桌面挂件", "Show Desktop Widget"],
  hide: ["隐藏桌面挂件", "Hide Desktop Widget"],
  pin: ["置顶悬浮", "Always on Top"],
  unpin: ["贴合桌面", "Keep on Desktop"],
  auto: ["自动读取", "Automatic"],
  manual: ["仅手动校准", "Manual Only"],
  automatic: ["自动显示", "Auto"],
  current: ["当前读数", "Current Quota"],
  source: ["数据来源 / 采样时间", "Source / Sample Time"],
  fallback: ["备用校准", "Manual Fallback"],
  hint: [
    "勾选要补充的窗口，仅在自动读数缺失或过期时使用。",
    "Selected values apply only when readings are missing or expired.",
  ],
  calibration: ["手动校准", "Manual Calibration"],
  manualHint: [
    "勾选窗口，设置剩余比例与下次重置时间。",
    "Select a window, then set the remaining quota and next reset.",
  ],
  date: ["未设置重置时间", "No reset time set"],
  detected: ["已检测到", "Detected"],
  glass: ["玻璃外观微调", "Glass Appearance"],
  clear: ["液态清透", "Liquid Clear"],
  smoked: ["深邃烟熏", "Smoked Glass"],
  trans: ["透明度", "Transparency"],
  spec: ["反光强度", "Specular"],
  restore: ["恢复推荐值", "Reset Defaults"],
  demo: ["预览四个 Agent", "Preview 4 Agents"],
  stop: ["退出预览", "End Preview"],
  desktop: ["桌面挂件", "Desktop Widget"],
  login: ["开机自启动", "Launch at Login"],
  autoRefresh: ["自动刷新", "Auto Refresh"],
  autoRefreshHint: [
    "关闭后仅在点击刷新时查询额度，后台不自动请求。",
    "When off, quotas update only when you click Refresh.",
  ],
  failed: ["刷新失败", "Refresh failed"],
  done: ["完成", "Done"],
  error: ["操作失败", "Action failed"],
  resetAuto: ["恢复自动显示", "Reset to Auto"],
  expired: ["校准已过期", "Calibration expired"],
  stale: ["数据已陈旧或刷新失败", "Stale data or refresh failed"],
  local: ["本地会话", "Session"],
  history: ["Orca 记录", "Orca History"],
  model: ["最低", "Lowest"],
  month: ["月度", "Monthly"],
  plan: ["账期", "Plan"],
  models: ["自研", "Cursor"],
  other: ["其他", "Other"],
  chat: ["对话", "Chat"],
  completion: ["补全", "Completions"],
  calibrated: ["手动校准", "Manual"],
  up: ["上移", "Move up"],
  down: ["下移", "Move down"],
  minimum: ["各模型最低剩余", "Lowest across models"],
  billing: ["账单周期", "Billing cycle"],
  time: ["重置时间", "Reset time"],
  loading: ["读取中", "Refreshing"],
};
export type Key = keyof typeof strings;
export const text = (l: Lang) => (k: Key) => strings[k][l === "zh" ? 0 : 1];
export const count = (l: Lang, n: number) =>
  l === "zh" ? n + " 个 Agent" : n + (n === 1 ? " Agent" : " Agents");
export function countdown(l: Lang, delta: number) {
  let m = Math.max(0, Math.ceil(delta / 60)),
    h = Math.floor(m / 60),
    z = l === "zh";
  if (h >= 24)
    return (
      Math.floor(h / 24) + (z ? "天 " : "d ") + (h % 24) + (z ? "时" : "h")
    );
  return (h ? h + (z ? "时 " : "h ") : "") + (m % 60) + (z ? "分" : "m");
}
export function periods(id: Id, rows: Rows) {
  return agents[id].slice(2).filter((p) => rows[p]);
}
export function events(order: Id[], views: Views, now: number) {
  return order
    .flatMap((agent) =>
      Object.entries(views[agent]?.rows || {}).map(([period, r]) => ({
        agent,
        period,
        time: r.reset || 0,
      })),
    )
    .filter((e) => e.time > now)
    .sort((a, b) => a.time - b.time);
}
export const pad = (n: number) => String(n).padStart(2, "0");
export const day = (d: Date) =>
  [d.getFullYear(), pad(d.getMonth() + 1), pad(d.getDate())].join("-");
export const clock = (d: Date) => pad(d.getHours()) + ":" + pad(d.getMinutes());
export const demoTime = new Date(2026, 11, 28, 16, 14).getTime() / 1000;
export const demoIds: Id[] = ["codex", "antigravity", "claude", "opencode-go"];
export function demo(): Views {
  const values = [
    [78, 54, 126, 162],
    [93, 72, 247, 67],
    [18, 62, 43, 111],
    [64, 83, 202, 39],
  ];
  return Object.fromEntries(
    demoIds.map((id, i) => {
      const [a, b, m, h] = values[i];
      return [
        id,
        {
          visible: true,
          manual: [],
          warning: false,
          rows: {
            "5h": { left: a, at: demoTime, reset: demoTime + m * 60 },
            "7d": { left: b, at: demoTime, reset: demoTime + h * 3600 },
          },
        },
      ];
    }),
  );
}
export function previewCalendar(list: Reset[], now: number): Calendar {
  const days = Array.from({ length: 8 }, (_, i) => {
    const d = new Date(now * 1000);
    d.setDate(d.getDate() + i);
    return day(d);
  });
  const summary = list.slice(0, 3),
    cycle = list.find((e) => ["7d", "month"].includes(e.period));
  if (summary.length === 3 && summary.every((e) => e.period === "5h") && cycle)
    summary[2] = cycle;
  return [days, summary];
}
