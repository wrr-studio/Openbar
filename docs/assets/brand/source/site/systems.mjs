// The three desktops in the README's hero. Each is the site's demo screen (/screen) with the app's
// own island on sample sessions; this file gives the Windows and the Linux one their system's look
// and puts the island where people keep it there. Used by render.mjs.

/** Where the pretend Windows taskbar has free room, as the app's probe reports it (taskbar/probe.ts). */
const TASKBAR = 48;
const APPS_END = 190;
const TRAY = 148;

/** Patches for the files the dev server sends: they only apply to screens opened with ?os=…. */
export async function routeSystems(context) {
  const patch = async (glob, re, to) =>
    context.route(glob, async (route) => {
      // Always the whole file: three screens ask for it, and a 304 would have no body to patch.
      const { "if-none-match": _, ...headers } = route.request().headers();
      const response = await route.fetch({ headers });
      const body = await response.text();
      if (!re.test(body)) throw new Error(`the site's code changed: ${re} no longer matches ${route.request().url()}`);
      await route.fulfill({ response, body: body.replace(re, to) });
    });
  await patch(
    /\/taskbar\/probe\.ts/,
    /export async function probeTaskbar\([^{]*\{/,
    `$& if (/os=windows/.test(location.search)) return { supported: true, reason: "", leftAligned: true, x: 0,
      y: (innerHeight - ${TASKBAR}) * devicePixelRatio, height: ${TASKBAR} * devicePixelRatio, leftStart: 0, leftEnd: 0,
      rightStart: ${APPS_END} * devicePixelRatio, rightEnd: (innerWidth - ${TRAY}) * devicePixelRatio, lightTaskbar: false };`,
  );
  // The Mac's shortcut names stay on the Mac.
  await patch(/\/screen\/ScreenApp\.tsx/, /(\n\s*)(applyMacStrings\(\);)/, "$1if (!/os=/.test(location.search)) $2");
}

const SHARED = `
  .mac-notch, .mac-dock-wrap, .mac-menubar { display: none !important; }
  .mac-lights { display: none !important; }
`;

const WINDOWS_CSS = `${SHARED}
  .screen { --mac-font: "Segoe UI Variable", "Inter Variable", system-ui, sans-serif; }
  .mac-window { border-radius: 8px !important; }
  .mac-titlebar { justify-content: flex-start !important; padding: 0 !important; height: 36px !important; }
  .mac-title { position: static !important; transform: none !important; margin: 5px 0 0 8px; padding: 0 34px 0 12px !important; height: 31px; line-height: 31px;
    border-radius: 7px 7px 0 0; background: rgb(255 255 255 / 0.07); font-weight: 400 !important; font-size: 12px; text-align: left; }
  .rd-caption { margin-left: auto; display: flex; height: 100%; }
  .rd-caption i { width: 42px; display: grid; place-items: center; }
  .rd-taskbar { position: absolute; inset: auto 0 0; height: ${TASKBAR}px; z-index: 30; display: flex; align-items: center;
    background: rgb(28 28 30 / 0.94); border-top: 1px solid rgb(255 255 255 / 0.08); color: #fff; padding: 0 12px 0 8px; }
  .rd-app { position: relative; width: 44px; height: 44px; display: grid; place-items: center; border-radius: 6px; }
  .rd-start { width: 21px; height: 21px; background: #6cb8f6; -webkit-mask: url(/brand/windows.svg) center / contain no-repeat; mask: url(/brand/windows.svg) center / contain no-repeat; }
  .rd-app.is-running::after { content: ""; position: absolute; bottom: 2px; width: 6px; height: 3px; border-radius: 2px; background: rgb(255 255 255 / 0.55); }
  .rd-app.is-front { background: rgb(255 255 255 / 0.08); }
  .rd-app.is-front::after { width: 16px; background: #8ab4e8; }
  .rd-tray { margin-left: auto; display: flex; align-items: center; gap: 11px; font-size: 12px; line-height: 16px; text-align: right; }
`;

const LINUX_CSS = `${SHARED}
  .screen { --mac-font: "Adwaita Sans", "Inter Variable", system-ui, sans-serif; }
  .mac-window { border-radius: 14px !important; }
  .mac-titlebar { height: 40px !important; }
  .rd-caption { position: absolute; right: 8px; top: 8px; }
  .rd-caption i { width: 24px; height: 24px; display: grid; place-items: center; border-radius: 50%; background: rgb(255 255 255 / 0.1); }
  .rd-panel { position: absolute; inset: 0 0 auto; height: 32px; z-index: 30; display: flex; align-items: center; justify-content: space-between;
    background: rgb(0 0 0 / 0.72); color: #fff; padding: 0 16px; font-size: 13px; font-weight: 600; }
  .rd-panel .rd-dots { display: flex; gap: 6px; align-items: center; }
  .rd-panel .rd-dots i { width: 7px; height: 7px; border-radius: 9px; background: rgb(255 255 255 / 0.45); }
  .rd-panel .rd-dots i:first-child { width: 28px; background: #fff; }
  .rd-panel .rd-clock { position: absolute; left: 50%; transform: translateX(-50%); }
  .rd-tray { display: flex; gap: 10px; align-items: center; }
`;

/** Run inside a screen: dresses its desktop, places the island and sets the windows. */
export function dress({ os, css, windows, island, icons, time: at }) {
  const now = new Date(at);
  const time = now.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });
  document.documentElement.style.setProperty("--rd-time", JSON.stringify(time));
  const add = (html) => document.querySelector(".mac").insertAdjacentHTML("beforeend", html);
  const style = document.createElement("style");
  style.textContent = css;
  document.head.append(style);
  const svg = (d, s = 16) =>
    `<svg width="${s}" height="${s}" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
  const WIFI = svg('<path d="M1.5 6.2a9.5 9.5 0 0 1 13 0M4 8.9a6 6 0 0 1 8 0M6.4 11.5a2.4 2.4 0 0 1 3.2 0"/>');
  const SOUND = svg('<path d="M2 6.2h2.4L8 3.2v9.6l-3.6-3H2zM10.6 5.6a3.4 3.4 0 0 1 0 4.8M12.6 3.8a6 6 0 0 1 0 8.4"/>');
  const POWER = svg('<rect x="1.5" y="5" width="11.5" height="6.5" rx="1.6"/><path d="M14.6 7.3v1.9M3.6 7h5.6v2.5H3.6z"/>');
  const CLOSE = svg('<path d="M4.5 4.5l7 7M11.5 4.5l-7 7"/>', 13);
  if (os === "windows") {
    const MIN = svg('<path d="M3.5 8h9"/>', 13);
    const MAX = svg('<rect x="3.8" y="3.8" width="8.4" height="8.4" rx="1"/>', 13);
    for (const bar of document.querySelectorAll(".mac-titlebar"))
      bar.insertAdjacentHTML("beforeend", `<span class="rd-caption"><i>${MIN}</i><i>${MAX}</i><i>${CLOSE}</i></span>`);
    // The marks are cells of the site's row of terminals (src/data/terminalPages.ts).
    const k = 26 / 40;
    const mark = ([x, y]) =>
      `<b style="width:26px;height:26px;background:url(${icons.row}) ${-x * k}px ${-y * k}px / ${icons.width * k}px auto"></b>`;
    const app = (inner, cls = "") => `<span class="rd-app ${cls}">${inner}</span>`;
    add(`<div class="rd-taskbar">${app('<b class="rd-start"></b>')}${app(mark(icons.terminal), "is-running is-front")}${app(mark(icons.code), "is-running")}${app(mark(icons.cursor))}
      <span class="rd-tray">${WIFI}${SOUND}<span>${time}<br>${now.toLocaleDateString("en-US")}</span></span></div>`);
  }
  if (os === "linux") {
    for (const bar of document.querySelectorAll(".mac-titlebar"))
      bar.insertAdjacentHTML("beforeend", `<span class="rd-caption"><i>${CLOSE}</i></span>`);
    add(`<div class="rd-panel"><span class="rd-dots"><i></i><i></i><i></i></span><span class="rd-clock">${now.toLocaleDateString("en-US", { month: "short", day: "numeric" })}&ensp;${time}</span><span class="rd-tray">${WIFI}${SOUND}${POWER}</span></div>`);
  }
  const { useIsland, world } = window.__demo;
  world.useWorld.setState((s) => ({
    terms: s.terms.map((t) => (windows[t.id] ? { ...t, frame: windows[t.id] } : t)),
    revision: s.revision + 1,
  }));
  useIsland.setState((s) => ({ settings: { ...s.settings, ...island } }));
}

// The screen is cut to its middle: the menu bar keeps only what fits beside the open island.
const MAC_CSS = `
  .mac-dock-wrap, .mac-menu, .mac-menubar .mac-status:not(.is-openbar) { display: none !important; }
  .mac-clock { font-size: 0; }
  .mac-clock::after { content: var(--rd-time); font-size: 13px; }
`;

export const CSS = { windows: WINDOWS_CSS, linux: LINUX_CSS, mac: MAC_CSS };
