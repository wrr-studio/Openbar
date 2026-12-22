// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const KEYS = { ArrowDown: 40, ArrowRight: 39, Enter: 13 };

/**
 * The section gallery with Edge Light tiles, at 125% and with the island
 * scaled to fit: at rest no tile is lit, the light sits under the pointer,
 * icons start on whole device pixels, and Return opens only what is marked.
 */
export async function checkSectionGallery({ send, evaluate, base }) {
  await send("Page.navigate", { url: `${base}island.html?desktop` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.island-root')`).catch(() => false)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    await document.fonts.ready;
  })()`);
  const settle = () => new Promise((r) => setTimeout(r, 600));
  const key = async (name) => {
    for (const type of ["keyDown", "keyUp"])
      await send("Input.dispatchKeyEvent", { type, key: name, code: name, windowsVirtualKeyCode: KEYS[name] });
    await settle();
  };
  const gallery = async (custom) => {
    await evaluate(`(()=>{const s=island.getState();s.collapse();
      island.setState({settings:{...s.settings,sectionTileStyle:'glass',
        ...(${custom}?{layout:'custom',customWidth:460,customHeight:300}:{layout:'spacious'})}});
      island.getState().open('clipboard',{sections:true});})()`);
    await settle();
  };
  const state = () =>
    evaluate(`({lit:document.querySelector('.n-tile.is-highlighted')?.getAttribute('aria-label')??null,
      selected:island.getState().selected,gallery:island.getState().showingSections})`);
  const names = async () => evaluate(`[...document.querySelectorAll('.n-tile')].map(t=>t.getAttribute('aria-label'))`);

  for (const custom of [false, true]) {
    await gallery(custom);
    const zoom = await evaluate(`+document.querySelector('.n-expanded-layout').style.zoom||1`);
    assert.equal(zoom < 0.95, custom, `the small island is scaled to fit: ${zoom}`);
    const off = await evaluate(`[...document.querySelectorAll('.n-tile-icon')].map(i=>{
      const b=i.getBoundingClientRect(),r=devicePixelRatio;
      return Math.max(...[b.left*r,b.top*r].map(v=>Math.abs(v-Math.round(v))))})`);
    assert(Math.max(...off) < 0.1, `an icon starts off the pixel grid at zoom ${zoom}: ${off}`);

    const tile = await evaluate(`(()=>{const b=document.querySelectorAll('.n-tile')[6].getBoundingClientRect();
      return {left:b.left,top:b.top,width:b.width,height:b.height}})()`);
    for (const [fx, fy] of [
      [0.3, 0.3],
      [0.9, 0.8],
    ]) {
      const x = tile.left + tile.width * fx;
      const y = tile.top + tile.height * fy;
      await send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y });
      await settle();
      const light = await evaluate(`(()=>{const t=document.querySelectorAll('.n-tile')[6];
        return {x:parseFloat(t.style.getPropertyValue('--n-ring-x')),y:parseFloat(t.style.getPropertyValue('--n-ring-y')),
          on:getComputedStyle(t.querySelector('.n-tile-face'),'::before').opacity}})()`);
      // The rim's box sits 5 px and 3 px inside the tile, in the tile's own pixels.
      assert(
        Math.abs(tile.left + (light.x + 5) * zoom - x) < 1.5 && Math.abs(tile.top + (light.y + 3) * zoom - y) < 1.5,
        `the light is off the pointer at zoom ${zoom}: ${JSON.stringify(light)}`,
      );
      assert.equal(light.on, "1", "the rim lights up under the pointer");
    }
    const shot = await send("Page.captureScreenshot", { format: "png" });
    await mkdir(resolve("../build"), { recursive: true });
    await writeFile(
      resolve(`../build/section-gallery-${custom ? "fitted" : "full"}.png`),
      Buffer.from(shot.data, "base64"),
    );
    await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 5, y: 900 });
  }

  await gallery(false);
  const tiles = await names();
  const open = await evaluate(`document.querySelector('.n-tile[aria-current]').getAttribute('aria-label')`);
  assert.equal((await state()).lit, null, "no tile is lit as the gallery opens");
  await key("Enter");
  assert.deepEqual(
    await state(),
    { lit: null, selected: "clipboard", gallery: false },
    "Return with no tile lit goes back to the open section",
  );

  await gallery(false);
  await key("ArrowDown");
  assert.equal((await state()).lit, open, "the first arrow lights the open section");
  await key("ArrowRight");
  const next = tiles[tiles.indexOf(open) + 1];
  assert.equal((await state()).lit, next, "the next arrow moves the light");
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 720, y: 200 });
  await settle();
  assert.equal((await state()).lit, null, "moving the pointer over the gallery puts the keyboard's light out");
  await key("ArrowDown");
  await key("ArrowRight");
  await key("Enter");
  const chosen = await state();
  assert(!chosen.gallery && chosen.selected !== "clipboard", "Return opens the lit tile");

  await gallery(false);
  await evaluate(`island.getState().setSectionQuery(${JSON.stringify(next)})`);
  await settle();
  assert.equal((await state()).lit, next, "a search lights its first result");
  await evaluate(`island.getState().setSectionQuery("")`);
  await settle();
  await key("ArrowRight");
  await key("ArrowRight");
  await evaluate(`island.getState().setSectionQuery("m")`);
  await settle();
  await evaluate(`island.getState().setSectionQuery("")`);
  await settle();
  assert.equal((await state()).lit, null, "clearing a search leaves no tile lit, even after an arrow");
  await evaluate(
    `island.setState(s=>({settings:{...s.settings,hiddenModules:[...s.settings.hiddenModules,'clipboard']}}))`,
  );
  await settle();
  await key("Enter");
  assert.equal(
    (await state()).selected,
    "clipboard",
    "Return opens no unlit tile when the open section was just hidden",
  );

  // A row that steps in under a resting pointer is lit where the pointer is.
  await evaluate(
    `island.setState(s=>({settings:{...s.settings,hiddenModules:s.settings.hiddenModules.filter(m=>m!=='clipboard')}}))`,
  );
  await gallery(false);
  const spot = await evaluate(`(()=>{const b=document.querySelectorAll('.n-tile')[6].getBoundingClientRect();
    return {x:b.left+b.width*.8,y:b.top+b.height*.3}})()`);
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", ...spot });
  await send("Input.dispatchMouseEvent", { type: "mouseWheel", ...spot, deltaX: 0, deltaY: 120 });
  await settle();
  const stepped = await evaluate(`(()=>{const t=document.querySelector('.n-tile:hover'),b=t.getBoundingClientRect();
    return {index:[...document.querySelectorAll('.n-tile')].indexOf(t),x:b.left+5+parseFloat(t.style.getPropertyValue('--n-ring-x')),
      y:b.top+3+parseFloat(t.style.getPropertyValue('--n-ring-y'))}})()`);
  assert(
    stepped.index > 6 && Math.abs(stepped.x - spot.x) < 1.5 && Math.abs(stepped.y - spot.y) < 1.5,
    `a stepped-in tile is lit away from the pointer: ${JSON.stringify({ stepped, spot })}`,
  );
  console.log("Section gallery: light under the pointer, icons on the grid, keyboard and search passed.");
}
