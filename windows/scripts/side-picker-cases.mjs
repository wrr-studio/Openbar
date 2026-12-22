// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

/** Room every choice keeps from the outline, rounded corners and ears included, in CSS px. */
const MARGIN = 12;
/** The languages with the longest names for the choices, and English. */
const LANGUAGES = ["en-US", "de", "ru", "fr", "pt-BR", "uk", "sk", "pl", "ja"];

function configs() {
  const list = [];
  for (const x of [0, 1])
    for (const silhouette of ["notch", "capsule"])
      for (const dpr of [1, 2])
        for (const notchHeight of silhouette === "notch" ? [20, 40, 64] : [24])
          for (const shoulderWidth of silhouette === "notch" ? [0, 100, 300] : [100])
            for (const roundness of [0, 100, 200])
              list.push({ x, silhouette, dpr, notchHeight, shoulderWidth, roundness });
  return list;
}

/**
 * The chooser beside a strip standing on a left or right edge: every choice
 * keeps MARGIN from the outline (its far side, its ends, its rounded corners),
 * reads its whole name in every language, and the strip stays where it stood
 * against the edge, for every shape, Notch fit, roundness and display scale.
 */
export async function checkSidePicker({ send, evaluate, base }) {
  await mkdir(resolve("../build"), { recursive: true });
  await send("Page.navigate", { url: `${base}island.html?music&sessions&timer=stopwatch` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.island-frame')`).catch(() => false)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  const failures = [];
  let checked = 0;
  for (const language of LANGUAGES) {
    const results = await evaluate(`(async () => {
      const {useIsland}=await import('/src/island/store.ts');
      const {applyLanguage}=await import('/src/i18n/index.ts');
      const {useMusic}=await import('/src/music/store.ts');
      const {useSessions}=await import('/src/sessions/store.ts');
      useMusic.getState().receive((await import('/src/music/demo.ts')).demoNowPlaying());
      useSessions.getState().receive((await import('/src/sessions/demo.ts')).demoSnapshot());
      await applyLanguage(${JSON.stringify(language)});
      await document.fonts.ready;
      const frame=document.querySelector('.island-frame');
      const settle=async()=>{
        let last='', r;
        for (let i=0;i<80;i++) { await new Promise(requestAnimationFrame); r=frame.getBoundingClientRect();
          const k=[r.left,r.top,r.width,r.height].map(Math.round).join(); if (k===last && i>3) break; last=k; }
        return r;
      };
      const out=[];
      const all=${JSON.stringify(configs())};
      for (const c of [all[0], ...all]) {
        const settings=s=>({...s.settings,silhouette:c.silhouette,position:{x:c.x,y:0.5},notchHeight:c.notchHeight,
          shoulderWidth:c.shoulderWidth,roundness:c.roundness});
        useIsland.setState(s=>({expanded:false,notice:null,peeking:false,inside:false,activityPickerOpen:false,
          pickedActivity:'sessions',devicePixelRatio:c.dpr,settings:settings(s)}));
        await settle();
        const strip=()=>document.querySelector('.n-activity-picker-strip')?.getBoundingClientRect();
        const before=strip();
        useIsland.setState({activityPickerOpen:true});
        const fr=await settle();
        const after=strip();
        const path=frame.querySelector('.island-backdrop path');
        const bad=[];
        const choices=[...frame.querySelectorAll('.n-activity-choice')];
        if (choices.length<3) bad.push('only '+choices.length+' choices');
        const M=${MARGIN};
        for (const el of choices) {
          const r=el.getBoundingClientRect();
          const label=el.querySelector('span:not(.n-activity-choice-highlight)');
          if (label && label.scrollWidth>label.clientWidth+0.5) bad.push('"'+label.textContent+'" is cut ('+label.scrollWidth+' > '+label.clientWidth+')');
          // Every point M from the choice: along its sides, and around its corners.
          const points=[[(r.left+r.right)/2,r.top-M],[(r.left+r.right)/2,r.bottom+M],[r.left-M,(r.top+r.bottom)/2],[r.right+M,(r.top+r.bottom)/2]];
          for (const [x,y,sx,sy] of [[r.left,r.top,-1,-1],[r.right,r.top,1,-1],[r.left,r.bottom,-1,1],[r.right,r.bottom,1,1]])
            for (let a=0;a<=90;a+=15) points.push([x+sx*M*Math.cos(a*Math.PI/180),y+sy*M*Math.sin(a*Math.PI/180)]);
          if (points.some(([x,y])=>!path.isPointInFill(new DOMPoint(x-fr.left,y-fr.top))))
            bad.push('"'+el.textContent+'" is within '+M+' px of the outline');
        }
        if (before && after && Math.abs((c.x? before.right-after.right : before.left-after.left))>0.5)
          bad.push('the strip moved '+Math.round(c.x? after.right-before.right : after.left-before.left)+' px across as the choices opened');
        out.push({c,size:[Math.round(fr.width),Math.round(fr.height)],bad});
      }
      useIsland.setState({activityPickerOpen:false});
      return out.slice(1);
    })()`);
    for (const r of results) {
      checked++;
      if (r.bad.length) failures.push(`${language} ${JSON.stringify(r.c)} ${r.size}: ${r.bad.slice(0, 3).join("; ")}`);
    }
  }
  await evaluate(`(async()=>{const {useIsland}=await import('/src/island/store.ts');const {applyLanguage}=await import('/src/i18n/index.ts');
    await applyLanguage('de');
    useIsland.setState(s=>({devicePixelRatio:1.25,activityPickerOpen:true,pickedActivity:'sessions',
      settings:{...s.settings,silhouette:'notch',position:{x:Number(${JSON.stringify(process.env.SIDE_PICKER_X ?? "1")}),y:0.5},notchHeight:24,shoulderWidth:100,roundness:100}}));
    for(let i=0;i<40;i++)await new Promise(requestAnimationFrame);})()`);
  const shot = await send("Page.captureScreenshot", { format: "png" });
  await writeFile(resolve("../build/side-picker.png"), Buffer.from(shot.data, "base64"));
  assert.equal(
    failures.length,
    0,
    `Side choosers come too close to their outline or cut their names (${failures.length} of ${checked}):\n${failures.slice(0, 20).join("\n")}`,
  );
  await checkFigureArrival({ send, evaluate, base });
  console.log(
    `Side picker passed: ${checked} choosers (${LANGUAGES.length} languages × both side edges, notch and capsule, 2 scales, Notch fit, ears and roundness) keep ${MARGIN} px from the outline, read whole names and keep the strip in place; a new figure grows in and the others slide apart (at once with Reduce Motion). Screenshot: build/side-picker.png`,
  );
}

/** A session joining the upright strip grows in over several frames, its neighbours sliding, instead of appearing at once. */
async function checkFigureArrival({ send, evaluate, base }) {
  const run = async (reduce) => {
    await send("Emulation.setEmulatedMedia", {
      features: [{ name: "prefers-reduced-motion", value: reduce ? "reduce" : "no-preference" }],
    });
    await send("Page.navigate", { url: `${base}island.html?sessions` });
    for (let i = 0; i < 100; i++) {
      if (await evaluate(`!!document.querySelector('.island-frame')`).catch(() => false)) break;
      await new Promise((r) => setTimeout(r, 100));
    }
    return evaluate(`(async () => {
      const {useIsland}=await import('/src/island/store.ts');
      const demo=await import('/src/sessions/demo.ts'); const {useSessions}=await import('/src/sessions/store.ts');
      const t=Date.now()/1000; const tpl=demo.demoSnapshot().sessions[0];
      const make=ids=>({sessions:ids.map((id,i)=>({...tpl,id,provider:i?'codex':'claude',phase:'runningTool',permission:undefined,phaseSince:t-60})),
        counts:{waiting:0,working:ids.length,finished:0},previews:true,hooksInstalled:true});
      useIsland.setState(s=>({expanded:false,notice:null,activityPickerOpen:false,pickedActivity:'sessions',
        settings:{...s.settings,silhouette:'notch',position:{x:1,y:0.5},sideFigures:'moving'}}));
      useSessions.getState().receive(make(['arrive-a']));
      for (let i=0;i<90;i++) await new Promise(requestAnimationFrame);
      const first=()=>document.querySelector('.s-side .side-item')?.getBoundingClientRect().top;
      const before=first();
      useSessions.getState().receive(make(['arrive-a','arrive-b']));
      const samples=[];
      for (let i=0;i<60;i++) { await new Promise(requestAnimationFrame);
        const items=[...document.querySelectorAll('.s-side .side-item')];
        const added=items[1]; samples.push({n:items.length,opacity:added?Number(getComputedStyle(added).opacity):null,
          height:added?.getBoundingClientRect().height??null,top:first()}); }
      return {before,samples};
    })()`);
  };
  const moving = await run(false);
  const partial = moving.samples.filter((s) => s.n === 2 && s.opacity !== null && s.opacity > 0.05 && s.opacity < 0.95);
  assert(
    partial.length >= 3,
    `A new figure must fade and grow in over frames: ${JSON.stringify(moving.samples.slice(0, 8))}`,
  );
  const tops = moving.samples.map((s) => s.top);
  const steps = tops.slice(1).map((top, i) => Math.abs(top - tops[i]));
  assert(
    Math.max(...steps) < Math.abs(tops.at(-1) - moving.before) * 0.6,
    `The figure already there must slide, not jump: ${JSON.stringify(tops.slice(0, 12))}`,
  );
  const still = await run(true);
  assert(
    still.samples.slice(2).every((s) => s.n === 2 && s.opacity > 0.99),
    `With Reduce Motion a new figure shows at once: ${JSON.stringify(still.samples.slice(0, 6))}`,
  );
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "reduce" }] });
}
