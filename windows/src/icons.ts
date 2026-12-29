import { agents, type Id } from "./core";
const mark: Record<Id, string> = {
  codex: Array.from(
    { length: 6 },
    (_, i) =>
      '<path transform="translate(12,12) rotate(' +
      i * 60 +
      ')" stroke-width="1.44" d="M-3.35 1.934V-6.16L.7-8.5C5.12-11.05 10.5-7.1 9.43-2.16"/>',
  ).join(""),
  antigravity:
    '<path fill="currentColor" stroke="none" d="M.8 20.2C4.3 15.5 5.8 9.7 7.1 6.3Q7.8 4.2 10.2 4.2H13.8Q16.2 4.2 16.9 6.3C18.2 9.7 19.7 15.5 23.2 20.2C18.5 20.2 16.2 12.4 12 12.4S5.5 20.2 .8 20.2"/>',
  claude: Array.from(
    { length: 14 },
    (_, i) =>
      '<path stroke-width="2.3" transform="translate(12 12) rotate(' +
      (i * 360) / 14 +
      ')" d="M0 2L' +
      (i % 3 ? 0 : 0.9) +
      " " +
      (i % 2 ? 8 : 10) +
      '"/>',
  ).join(""),
  cursor: '<path d="M3 3L21 11L14 13L12 21Z M4 4L14 13"/>',
  copilot:
    '<rect x="2" y="5" width="9" height="8" rx="3"/><rect x="13" y="5" width="9" height="8" rx="3"/><path d="M2 14Q12 27 22 14"/>',
  gemini:
    '<path fill="currentColor" stroke="none" d="M12 1Q12 12 23 12Q12 12 12 23Q12 12 1 12Q12 12 12 1"/>',
  "opencode-go":
    '<rect x="3" y="2" width="18" height="20" rx="3" stroke-width="2.5"/><path stroke="none" fill="currentColor" d="M8 10h8v7H8z"/>',
};
const paths = {
  refresh: "M20 10a8 8 0 1 1-4-5L19 7M19 2v5h-5",
  gear: "M10 2h4l.6 2.7 2 .9 2.4-1.3 2.5 3-1.6 2 .6 2.4 2 1v3l-2.7.5-1.4 2 1 2-3.5 1.8-1.6-2-2.6.1L10 22l-3-1.3.4-2.4-2-2-2.5.4L2 13l2-1.4.7-2.4L3 7l2.4-2.7 2.3 1.3 2-.9Z M16 12a4 4 0 1 0-8 0 4 4 0 1 0 8 0",
  pin: "M9 3h11v2l-2 1-3 7 1 3-1 1-9-9 1-1 3 1 2-3M10 13l-7 8",
  calendar:
    "M3 6h16v9H3ZM3 10h16M7 3v5M15 3v5M6 13h1M10 13h1M20 19a3 3 0 1 0-6 0 3 3 0 1 0 6 0M17 18v1h1",
  globe:
    "M22 12a10 10 0 1 0-20 0 10 10 0 1 0 20 0M2 12h20M5 6h14M5 18h14M12 2C5 7 5 17 12 22C19 17 19 7 12 2",
  tune: "M2 6h5m4 0h11M2 12h12m4 0h4M2 18h5m4 0h11M7 6a2 2 0 1 0 4 0 2 2 0 1 0-4 0M14 12a2 2 0 1 0 4 0 2 2 0 1 0-4 0M7 18a2 2 0 1 0 4 0 2 2 0 1 0-4 0",
  up: "M12 21V3M4 11l8-8 8 8",
  down: "M12 3v18M4 13l8 8 8-8",
  alert: "M12 7v6m0 3v.5M22 12a10 10 0 1 0-20 0 10 10 0 1 0 20 0",
};
const svg = (body: string, size: number) =>
  '<svg aria-hidden="true" width="' +
  size +
  '" height="' +
  size +
  '" viewBox="0 0 24 24" stroke="currentColor" fill="none" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
  body +
  "</svg>";
export const icon = (id: keyof typeof paths, size = 14) =>
  svg('<path d="' + paths[id] + '"/>', size);
export const badge = (id: Id, size = 32) =>
  '<span class="badge" style="--ink:' +
  agents[id][1] +
  ";--s:" +
  size +
  'px">' +
  svg(mark[id], size * 0.62) +
  "</span>";
export const signal =
  '<span class="signal">' +
  [6, 12, 17, 10, 4].map((h) => '<i style="height:' + h + 'px"></i>').join("") +
  "</span>";
