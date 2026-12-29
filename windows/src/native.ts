import { invoke } from "@tauri-apps/api/core";
import {
  getCurrentWindow,
  monitorFromPoint,
  currentMonitor,
  primaryMonitor,
  PhysicalPosition,
  LogicalSize,
  availableMonitors,
  type Monitor,
} from "@tauri-apps/api/window";
import { TrayIcon } from "@tauri-apps/api/tray";
import { Menu, MenuItem } from "@tauri-apps/api/menu";
import { Image } from "@tauri-apps/api/image";
import {
  agents,
  text,
  periods,
  type Id,
  type Lang,
  type Prefs,
  type Views,
} from "./core";
import { label } from "./render";

export const native = "__TAURI_INTERNALS__" in window;
export const win = native ? getCurrentWindow() : null;
export type Point = [number, number];
let tray: TrayIcon,
  items: MenuItem[] = [],
  lastMenu = "",
  lastTip = "";
export async function createTray(action: (key: string, point?: Point) => void) {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = 32;
  const ctx = canvas.getContext("2d")!;
  ctx.lineCap = "round";
  ctx.strokeStyle = "#fff";
  ctx.lineWidth = 3.5;
  [9, 18, 26, 15, 6].forEach((h, i) => {
    ctx.beginPath();
    ctx.moveTo(3 + i * 6.5, 16 - h / 2);
    ctx.lineTo(3 + i * 6.5, 16 + h / 2);
    ctx.stroke();
  });
  const image = await Image.new(
    new Uint8Array(ctx.getImageData(0, 0, 32, 32).data),
    32,
    32,
  );
  items = await Promise.all(
    ["desktop", "pin", "settings", "quit"].map((id) =>
      MenuItem.new({ id, text: id, action: () => action(id) }),
    ),
  );
  const menu = await Menu.new({ items });
  tray = await TrayIcon.new({
    id: "quota",
    menu,
    icon: image,
    tooltip: "Quota Pulse",
    showMenuOnLeftClick: false,
    action: (event) => {
      if (
        event.type === "Click" &&
        event.button === "Left" &&
        event.buttonState === "Up"
      ) {
        const { position, size } = event.rect;
        action(
          "popup",
          size.width
            ? [Math.round(position.x + size.width / 2), Math.round(position.y)]
            : [Math.round(event.position.x), Math.round(event.position.y)],
        );
      }
    },
  });
}
export async function updateTray(
  p: Prefs,
  l: Lang,
  order: Id[],
  views: Views,
  preview: boolean,
) {
  if (!tray) return;
  const t = text(l);
  const labels = [
    t(p.desktop ? "hide" : "show"),
    t(p.pin ? "unpin" : "pin"),
    t("settings"),
    t("quit"),
  ];
  if (labels.join() !== lastMenu) {
    lastMenu = labels.join();
    await Promise.all(items.map((it, i) => it.setText(labels[i])));
  }
  let tip = "Quota Pulse" + (preview ? " · " + t("preview") : "");
  for (const id of order) {
    const rows = views[id]?.rows || {},
      k = periods(id, rows)[0];
    const bit =
      " · " +
      agents[id][0] +
      " " +
      (k ? label(l, id, k) + " " + rows[k].left + "%" : t("nodata"));
    if (tip.length + bit.length > 126) {
      tip += "…";
      break;
    }
    tip += bit;
  }
  if (tip !== lastTip) {
    lastTip = tip;
    await tray.setTooltip(tip);
  }
}

let selectedMonitor: Monitor | null = null,
  anchor: Point | undefined;
export async function limit(point?: Point) {
  anchor = point;
  selectedMonitor =
    (point ? await monitorFromPoint(...point) : await currentMonitor()) ||
    (await primaryMonitor());
  if (selectedMonitor)
    document.documentElement.style.setProperty(
      "--max",
      Math.floor(
        selectedMonitor.workArea.size.height / selectedMonitor.scaleFactor,
      ) -
        12 +
        "px",
    );
}
let lastSize = "",
  initial = true;
export async function resize(element: HTMLElement) {
  if (!win || win.label === "settings") return;
  const popup = win.label === "popup";
  const h = Math.ceil(element.getBoundingClientRect().height);
  const stamp = JSON.stringify([h, anchor, selectedMonitor?.scaleFactor]);
  if (!initial && stamp === lastSize) return;
  lastSize = stamp;
  const mon = selectedMonitor;
  if (mon && popup && anchor) {
    const { position: q, size: r } = mon.workArea;
    const pos = await invoke<Point>("place", {
      area: [q.x, q.y, r.width, r.height],
      size: [344, h].map((n) => Math.ceil(n * mon.scaleFactor)),
      point: anchor,
    });
    await win.setPosition(new PhysicalPosition(...pos));
  }
  if (!popup && initial) {
    const pos = JSON.parse(localStorage.getItem("position") || "null");
    if (
      pos &&
      (await availableMonitors()).some((m) => {
        const { position: q, size: r } = m.workArea;
        return (
          pos.x >= q.x &&
          pos.x + 100 < q.x + r.width &&
          pos.y >= q.y &&
          pos.y + 50 < q.y + r.height
        );
      })
    ) {
      await win.setPosition(new PhysicalPosition(pos.x, pos.y));
    } else if (mon) {
      const { position: q, size: r } = mon.workArea;
      await win.setPosition(
        new PhysicalPosition(
          Math.round(q.x + r.width - 364 * mon.scaleFactor),
          q.y + 24,
        ),
      );
    }
    await limit();
  }
  await win.setSize(new LogicalSize(344, h));
  if (!popup) {
    const pos = await win.outerPosition(),
      m = await currentMonitor();
    if (m) {
      const { position: q, size: r } = m.workArea;
      const y = Math.max(
        q.y,
        Math.min(pos.y, q.y + r.height - Math.ceil(h * m.scaleFactor)),
      );
      const x = Math.max(
        q.x,
        Math.min(pos.x, q.x + r.width - Math.ceil(344 * m.scaleFactor)),
      );
      if (x !== pos.x || y !== pos.y)
        await win.setPosition(new PhysicalPosition(x, y));
    }
  }
  initial = false;
}
let level = "",
  visible: boolean | undefined;
export async function desktop(p: Prefs, preview: boolean) {
  if (!win || win.label !== "widget") return;
  const pin = p.pin || preview,
    show = preview || p.desktop;
  if (level !== String(pin)) {
    if (pin) {
      await win.setAlwaysOnBottom(false);
      await win.setAlwaysOnTop(true);
    } else {
      await win.setAlwaysOnTop(false);
      await win.setAlwaysOnBottom(true);
    }
    level = String(pin);
  }
  if (visible !== show) {
    visible = show;
    await (show ? win.show() : win.hide());
  }
}
