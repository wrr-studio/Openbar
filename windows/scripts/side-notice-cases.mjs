// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const cover =
  "data:image/svg+xml," +
  encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8" fill="#888"/></svg>',
  );

const discord =
  "data:image/svg+xml," +
  encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8" rx="2" fill="#5865F2"/></svg>',
  );

const NOTICES = {
  track: { kind: "track", title: "Canal St. (feat. Bones)", detail: "A$AP Rocky", image: cover },
  long: {
    kind: "track",
    title: "Nothing Was the Same (Deluxe Edition) — Started From the Bottom, Extended Remix",
    detail: "Drake, The Weeknd, Lil Wayne and a few more friends on the track",
    image: cover,
  },
  word: { kind: "clipboard", title: "Supercalifragilisticexpialidocious-and-then-some-more-letters" },
  short: { kind: "clipboard", title: "Copied" },
  download: { kind: "downloads", title: "openbar-3.9.0-arm64.dmg", detail: "42 MB of 120 MB", progress: 0.35 },
  banner: {
    kind: "systemNotification",
    title: "Discord · Kacper Wiśniewski (#general, The late-night match and meme crew)",
    image: discord,
    notification: {
      id: 7,
      app: "Discord",
      sender: "Kacper Wiśniewski (#general, The late-night match and meme crew)",
      body: "Hey all, I pushed the new build to the server, check whether the map takes this long to load for you too",
      aumid: "com.squirrel.Discord.Discord",
      time: 1793450000,
    },
  },
};

/**
 * On a left or right edge a notice is a slim column by default (Settings ›
 * Layout › Notices on the side): its symbol over a one-line title and two
 * lines of detail at most, hardly wider than the strip. "Card" keeps the
 * wider card, whose texts wrap onto two lines. Both keep room above and
 * below their text, inside the outline. The top and bottom edges keep the
 * one-line strip.
 */
export async function checkSideNotice({ send, evaluate, base }) {
  await send("Page.navigate", { url: `${base}island.html?desktop` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.island-root')`).catch(() => false)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.prefs=await import('/src/shared/prefs.ts');
    await document.fonts.ready;
  })()`);
  const settle = () => evaluate(`(async()=>{for(let i=0;i<20;i++)await new Promise(requestAnimationFrame)})()`);
  await mkdir(resolve("../build"), { recursive: true });
  // The column is the default; nothing saved yet reads as it.
  assert.equal(
    await evaluate(`island.getState().settings.sideNotices`),
    "compact",
    "a side notice is compact by default",
  );
  const positions = {
    left: { x: 0, y: 0.4 },
    right: { x: 1, y: 0.4 },
    top: { x: 0.5, y: 0 },
    bottom: { x: 0.5, y: 1 },
  };
  const measure = () =>
    evaluate(`(()=>{
      const r=e=>{const b=e.getBoundingClientRect();return{left:b.left,right:b.right,top:b.top,bottom:b.bottom,width:b.width,height:b.height}};
      const lines=e=>e?Math.round(e.getBoundingClientRect().height/parseFloat(getComputedStyle(e).lineHeight)):0;
      const tile=document.querySelector('.n-notice-tile');
      const column=document.querySelector('.n-notice-column');
      const strip=document.querySelector('.n-notice');
      const box=tile??column;
      if(!box) return {tile:false,column:false,strip:!!strip};
      const kind=tile?'tile':'column';
      const title=box.querySelector('.n-notice-'+kind+'-title');
      const detail=box.querySelector('.n-notice-'+kind+'-detail');
      const text=box.querySelector('.n-notice-'+kind+'-text');
      const mark=box.querySelector('.n-notice-'+kind+'-mark');
      return {tile:!!tile,column:!!column,box:r(box),text:r(text),mark:mark?r(mark):null,
        titleText:title?.textContent??'',detailText:detail?.textContent??'',
        titleLines:lines(title),detailLines:lines(detail),
        titleOverflow:title?(tile?title.scrollWidth>title.clientWidth+1:title.getBoundingClientRect().width>text.getBoundingClientRect().width+0.5):false,
        detailOverflow:detail?detail.scrollWidth>detail.clientWidth+1:false,
        frame:r(document.querySelector('.island-frame'))};
    })()`);
  for (const style of ["compact", "card"]) {
    for (const silhouette of ["notch", "capsule"]) {
      for (const [edge, position] of Object.entries(positions)) {
        await evaluate(
          `prefs.setPrefs({island:{sideNotices:${JSON.stringify(style)},silhouette:${JSON.stringify(silhouette)},position:${JSON.stringify(position)}}})`,
        );
        await settle();
        for (const [name, notice] of Object.entries(NOTICES)) {
          await evaluate(`(()=>{island.setState({notice:null});
          island.getState().showNotice({...${JSON.stringify(notice)},id:${JSON.stringify(`${style}-${silhouette}-${edge}-${name}`)},priority:3,duration:600});})()`);
          await settle();
          const seen = await measure();
          const label = `${style}/${silhouette}/${edge}/${name}`;
          if (edge === "top" || edge === "bottom") {
            assert(
              !seen.tile && !seen.column && seen.strip,
              `${label}: the top and bottom edges keep the one-line notice`,
            );
            continue;
          }
          // Room above and below the texts, and the texts inside the shape.
          assert(seen.text.top - seen.box.top >= 10, `${label}: no room above the text (${JSON.stringify(seen)})`);
          assert(
            seen.box.bottom - seen.text.bottom >= 10,
            `${label}: no room below the text (${JSON.stringify(seen)})`,
          );
          if (style === "card") {
            assert(seen.tile, `${label}: "Card" draws a side-edge notice as a card`);
            assert(seen.titleLines >= 1 && seen.titleLines <= 2, `${label}: title takes ${seen.titleLines} lines`);
            assert(seen.detailLines <= 2, `${label}: detail takes ${seen.detailLines} lines`);
            assert(!seen.titleOverflow && !seen.detailOverflow, `${label}: text runs out of the card sideways`);
            assert(seen.box.width <= 262, `${label}: card is ${seen.box.width}px wide`);
            assert(
              seen.text.left >= seen.box.left + 10 && seen.text.right <= seen.box.right - 10,
              `${label}: text off the card`,
            );
            if (name === "long" || name === "word")
              assert.equal(seen.titleLines, 2, `${label}: a long title wraps onto a second line`);
            if (name === "short")
              assert(seen.box.height <= 48, `${label}: a one-word card stays small (${seen.box.height})`);
          } else {
            assert(seen.column, `${label}: a side-edge notice is a slim column by default`);
            const float = silhouette === "capsule" ? 16 : 0;
            assert(seen.box.width <= 64 + float + 0.5, `${label}: column is ${seen.box.width}px wide`);
            assert.equal(seen.titleLines, 1, `${label}: the title takes one line`);
            assert(seen.detailLines <= 2, `${label}: detail takes ${seen.detailLines} lines`);
            assert(!seen.titleOverflow && !seen.detailOverflow, `${label}: text runs out of the column sideways`);
            assert(
              seen.text.left >= seen.box.left + 5 && seen.text.right <= seen.box.right - 5,
              `${label}: text off the column (${JSON.stringify(seen)})`,
            );
            if (seen.mark) assert(seen.mark.bottom <= seen.text.top + 0.5, `${label}: the symbol stands over the text`);
            assert(seen.box.height <= 130, `${label}: column is ${seen.box.height}px long`);
            if (name === "banner") {
              assert(seen.titleText.startsWith("Kacper"), `${label}: a banner's column names its sender`);
              assert(!seen.titleText.includes("Discord"), `${label}: without the app's name, which its icon shows`);
              assert(seen.detailText.startsWith("Hey all"), `${label}: and starts its message`);
              assert.equal(seen.detailLines, 2, `${label}: on two lines`);
            }
          }
          if (silhouette === "notch" && (name === "banner" || name === "track") && edge === "right") {
            const x = Math.max(0, seen.frame.left - 60);
            const y = Math.max(0, seen.frame.top - 40);
            const shot = await send("Page.captureScreenshot", {
              format: "png",
              clip: { x, y, width: 1440 - x, height: seen.frame.height + 80, scale: 2 },
            });
            await writeFile(resolve(`../build/side-notice-${style}-${name}.png`), Buffer.from(shot.data, "base64"));
          }
        }
      }
    }
  }
  await evaluate(`island.setState({notice:null})`);
  console.log(
    "Side notices: compact columns and cards on left and right edges, one line at the top and bottom, passed.",
  );
}

/** Settings › Layout draws the taskbar the system keeps out of the work area. */
export async function checkPreviewTaskbar({ send, evaluate, base }) {
  await send("Page.enable");
  const visit = async (bar) => {
    const script = await send("Page.addScriptToEvaluateOnNewDocument", {
      source: `(() => { const W=screen.width,H=screen.height,b=${JSON.stringify(bar)};
        const d=(k,v)=>Object.defineProperty(Screen.prototype,k,{get:()=>v,configurable:true});
        if(!b) return; d('availTop',b.edge==='top'?b.size:0); d('availLeft',b.edge==='left'?b.size:0);
        d('availHeight',b.edge==='top'||b.edge==='bottom'?H-b.size:H); d('availWidth',b.edge==='left'||b.edge==='right'?W-b.size:W); })();`,
    });
    // A new document each time (a changed hash alone would not run the script).
    await send("Page.navigate", { url: `${base}settings.html?bar=${bar?.edge ?? "none"}#layout` });
    for (let i = 0; i < 100; i++) {
      if (await evaluate(`!!document.querySelector('.st-island-drag')`).catch(() => false)) break;
      await new Promise((r) => setTimeout(r, 100));
    }
    const seen = await evaluate(`(()=>{
      const monitor=document.querySelector('.st-island-monitor').getBoundingClientRect();
      const bars=[...document.querySelectorAll('.st-preview-bar')].map(g=>{const b=g.querySelector('rect').getBoundingClientRect();
        return {edge:[...g.classList].find(c=>c.startsWith('is-')).slice(3),left:b.left-monitor.left,top:b.top-monitor.top,
          right:monitor.right-b.right,bottom:monitor.bottom-b.bottom,width:b.width,height:b.height,icons:g.querySelectorAll('rect,circle,path').length}});
      return {bars,monitor:{width:monitor.width,height:monitor.height},screen:{width:screen.width,height:screen.height}};
    })()`);
    await send("Page.removeScriptToEvaluateOnNewDocument", { identifier: script.identifier });
    return seen;
  };
  const none = await visit(null);
  assert.equal(none.bars.length, 0, "no taskbar is drawn when the system reserves nothing");
  const bottom = await visit({ edge: "bottom", size: 48 });
  assert.equal(bottom.bars.length, 1, "the bottom taskbar is drawn");
  const [bar] = bottom.bars;
  assert.equal(bar.edge, "bottom");
  // Flush with the screen inside the monitor's 1px frame.
  assert(
    [bar.bottom, bar.left, bar.right].every((gap) => Math.abs(gap - 1) < 0.6),
    `taskbar not flush: ${JSON.stringify(bar)}`,
  );
  const expected = (48 * (bottom.monitor.height - 2)) / bottom.screen.height;
  assert(Math.abs(bar.height - expected) < 1, `taskbar is ${bar.height}px, expected ${expected}`);
  assert(bar.icons > 6, "the taskbar shows its buttons");
  const left = await visit({ edge: "left", size: 64 });
  assert.deepEqual(
    left.bars.map((b) => b.edge),
    ["left"],
    "a dock on the left is drawn on the left",
  );
  const shot = await send("Page.captureScreenshot", { format: "png" });
  await writeFile(resolve("../build/preview-taskbar.png"), Buffer.from(shot.data, "base64"));
  console.log("Preview taskbar: none, bottom and left bars passed.");
}
