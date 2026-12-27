// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

export async function checkActivityPicker({ send, evaluate, base }) {
  await send("Page.navigate", { url: `${base}island.html?music&sessions` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.s-strip, .m-strip')`)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.music=(await import('/src/music/store.ts')).useMusic;
    window.sessions=(await import('/src/sessions/store.ts')).useSessions;
    window.demoMusic=(await import('/src/music/demo.ts')).demoNowPlaying;
    window.demoSessions=(await import('/src/sessions/demo.ts')).demoSnapshot;
    music.getState().receive(demoMusic());sessions.getState().receive(demoSessions());
    island.setState({expanded:false,inside:false,hoverSuppressed:false,notice:null,autoPresentAllowed:true,activityPickerOpen:false});
  })()`);
  const frames = () => evaluate(`(async()=>{for(let i=0;i<6;i++)await new Promise(requestAnimationFrame)})()`);
  await frames();
  const restingSize = await evaluate(
    `(()=>{const r=document.querySelector('.island-frame').getBoundingClientRect();return[r.width,r.height]})()`,
  );
  // As on the Mac, the pointer on the island shows the choices; no click is needed.
  await evaluate(`island.getState().pointerEnter()`);
  await frames();
  assert.equal(await evaluate(`island.getState().expanded`), false);
  assert.deepEqual(
    await evaluate(`[...document.querySelectorAll('.n-activity-choice')].map(e=>e.textContent)`),
    ["Sessions", "Music"],
    "Hover must reveal the choices",
  );
  const sizeBefore = await evaluate(
    `(()=>{const r=document.querySelector('.island-frame').getBoundingClientRect();return[r.width,r.height]})()`,
  );
  // The arrow keys and a click on a choice only choose the strip; the strip opens the page (checked below).
  await evaluate(`document.querySelector('.n-activity-choice[aria-label="Sessions"]').focus()`);
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: "ArrowRight", code: "ArrowRight" });
  await frames();
  assert.equal(await evaluate(`island.getState().pickedActivity`), "music");
  assert.equal(await evaluate(`island.getState().expanded`), false);
  assert(await evaluate(`!!document.querySelector('.n-activity-picker-header :is(.m-strip,.m-side)')`));
  assert.deepEqual(
    await evaluate(
      `(()=>{const r=document.querySelector('.island-frame').getBoundingClientRect();return[r.width,r.height]})()`,
    ),
    sizeBefore,
  );
  assert.equal(
    await evaluate(`getComputedStyle(document.querySelector('.n-activity-choice[aria-pressed="true"]')).color`),
    "rgb(17, 17, 17)",
  );
  assert.equal(
    await evaluate(`getComputedStyle(document.querySelector('.n-activity-choice-highlight')).backgroundColor`),
    "rgb(243, 243, 243)",
  );
  await evaluate(`document.querySelector('.n-activity-choice[aria-label="Music"]').focus()`);
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: "ArrowLeft", code: "ArrowLeft" });
  await frames();
  assert.equal(await evaluate(`island.getState().pickedActivity`), "sessions");
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: "ArrowRight", code: "ArrowRight" });
  await frames();
  const screenshot = await send("Page.captureScreenshot", { format: "png" });
  await mkdir(resolve("../build"), { recursive: true });
  await writeFile(resolve("../build/activity-picker.png"), Buffer.from(screenshot.data, "base64"));
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "no-preference" }] });
  await new Promise((r) => setTimeout(r, 300));
  const closing = await evaluate(`(async()=>{
    const original=document.querySelector('.n-activity-picker-header :is(.m-strip,.m-side)');
    const top=original.getBoundingClientRect().top;
    island.getState().pointerExit();
    const samples=[];
    for(let i=0;i<50;i++){
      await new Promise(requestAnimationFrame);
      const strip=document.querySelector('.n-activity-picker-header :is(.m-strip,.m-side)');
      samples.push({layers:document.querySelectorAll('.island-layer').length,strips:document.querySelectorAll('.m-strip').length,same:strip===original,top:strip?.getBoundingClientRect().top,height:document.querySelector('.island-layer').getBoundingClientRect().height});
    }
    return {top,samples};
  })()`);
  assert(
    closing.samples.every((s) => s.layers === 1 && s.strips === 1 && s.same),
    "Closing duplicated or replaced the live strip",
  );
  assert(
    closing.samples.every((s) => Math.abs(s.top - closing.top) < 0.1),
    "Closing made the strip jump vertically",
  );
  assert(
    closing.samples.every((s, i) => !i || s.height <= closing.samples[i - 1].height + 0.5),
    "Closing ran the resize twice",
  );
  assert.equal(await evaluate(`document.querySelectorAll('.n-activity-picker').length`), 0);
  // With one live activity there is nothing to choose: hover only grows the strip a little.
  for (const activity of ["music", "sessions"]) {
    await evaluate(
      activity === "music"
        ? `sessions.getState().receive({...demoSessions(),sessions:[],counts:{working:0,workingCodex:0,waiting:0,finished:0}});music.getState().receive(demoMusic())`
        : // Working sessions only: a waiting one would open the island by itself.
          `music.setState({playback:null});const d=demoSessions();sessions.getState().receive({...d,sessions:d.sessions.filter(x=>!x.permission&&!x.phase.startsWith('waiting')),counts:{working:2,workingCodex:1,waiting:0,finished:0}})`,
    );
    await new Promise((r) => setTimeout(r, 250));
    const hover = await evaluate(`(async()=>{
      const samples=[];
      for(const action of ['pointerEnter','pointerExit','pointerEnter','pointerExit']) {
        island.getState()[action]();
        for(let i=0;i<12;i++) {
          await new Promise(requestAnimationFrame);
          const header=document.querySelector('.n-activity-picker-strip');
          const content=header.firstElementChild;
          const surface=document.querySelector('.island-backdrop path[id]').getBBox();
          const ends=[...content.querySelectorAll('.mr-activity-content > div > * > *')];
          const moved=(e)=>parseFloat(getComputedStyle(e).translate)||0;
          samples.push({out:(surface.width-parseFloat(header.style.width))/2,first:moved(ends[0]),last:moved(ends.at(-1)),ends:ends.length,scaled:getComputedStyle(content).transform!=='none'});
        }
      }
      return samples;
    })()`);
    assert(
      hover.every((s) => s.ends > 1 && Math.abs(s.first + s.out) < 0.02 && Math.abs(s.last - s.out) < 0.02),
      `${activity} icons must follow the backdrop on every hover frame, including interrupted motion`,
    );
    // Scaled text jumps up and down by a pixel from frame to frame.
    assert(!hover.some((s) => s.scaled), `${activity} strip must be moved under the pointer, never scaled`);
    assert(
      hover.some((s) => s.out > 0.3 && s.out < Math.max(...hover.map((h) => h.out)) - 0.3),
      "Hover must include intermediate frames",
    );
    await new Promise((r) => setTimeout(r, 600));
  }
  // A 64th of a pixel off is enough for its text to jump by a whole one. An
  // emulated scale lays out in CSS pixels, a real one in the screen's own, so
  // only at 100% are the two the same.
  const metrics = { width: 1440, height: 1000, screenWidth: 1440, screenHeight: 1000, mobile: false };
  await send("Emulation.setDeviceMetricsOverride", { ...metrics, deviceScaleFactor: 1 });
  const placed = await evaluate("({...island.getState().settings.position})");
  for (const position of [
    { x: 0.5, y: 0 },
    { x: 0.5, y: 1 },
    { x: 1, y: 1 },
    { x: 0, y: 0.5 },
    { x: 1, y: 0.23 },
  ]) {
    await evaluate(`island.setState(s=>({settings:{...s.settings,position:${JSON.stringify(position)}}}))`);
    await new Promise((r) => setTimeout(r, 700));
    const places = await evaluate(`(async()=>{
      const places=[];let widest=0;
      const frame=()=>document.querySelector('.island-frame').getBoundingClientRect();
      for(const action of [null,'pointerEnter','pointerExit','pointerEnter','pointerExit']) {
        if(action) island.getState()[action]();
        for(let i=0;i<12;i++) {
          await new Promise(requestAnimationFrame);
          const strip=document.querySelector('.n-activity-picker-strip').getBoundingClientRect();
          places.push([strip.left,strip.top]);
          widest=Math.max(widest,frame().width*frame().height);
        }
      }
      return {x:places.map(p=>p[0]),y:places.map(p=>p[1]),grew:widest/(frame().width*frame().height)};
    })()`);
    const spread = (values) => Math.max(...values) - Math.min(...values);
    assert(placed && places.grew > 1.02, `The island must swell under the pointer at ${JSON.stringify(position)}`);
    assert(
      spread(places.x) < 0.002 && spread(places.y) < 0.002,
      `The strip must keep its place under the pointer at ${JSON.stringify(position)}: ${spread(places.x)}, ${spread(places.y)}`,
    );
  }
  await evaluate(`island.setState(s=>({settings:{...s.settings,position:${JSON.stringify(placed)}}}))`);
  await send("Emulation.setDeviceMetricsOverride", { ...metrics, deviceScaleFactor: 1.25 });
  await new Promise((r) => setTimeout(r, 300));
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "reduce" }] });
  // A waiting session coming back would open the island by itself; keep it closed meanwhile.
  await evaluate(
    `island.setState({autoPresentAllowed:false});music.getState().receive(demoMusic());sessions.getState().receive(demoSessions())`,
  );
  await new Promise((r) => setTimeout(r, 400));
  await evaluate(
    `island.getState().collapse();island.getState().pointerExit();island.setState({notice:null,activityPickerOpen:false,autoPresentAllowed:true})`,
  );
  await frames();
  await evaluate(`island.getState().activateActivity('music')`);
  await frames();
  await evaluate(`document.querySelector('.n-activity-picker-header :is(.m-strip,.m-side)').click()`);
  await frames();
  assert(
    await evaluate(
      `island.getState().expanded && island.getState().selected==='music' && !!document.querySelector('.m-page')`,
    ),
  );
  await evaluate(`island.getState().collapse();music.setState(s=>({playback:{...s.playback,isPlaying:false}}));`);
  await frames();
  assert.equal(await evaluate(`document.querySelectorAll('.n-activity-picker').length`), 0);
  await evaluate(`document.querySelector('.s-strip').click()`);
  await frames();
  assert(await evaluate(`island.getState().expanded && island.getState().selected==='sessions'`));
  await evaluate(
    `island.getState().collapse();music.getState().receive(demoMusic());sessions.getState().receive(demoSessions());`,
  );
  for (const silhouette of ["notch", "capsule"])
    for (const roundness of [0, 100, 200])
      for (const notchHeight of [20, 64]) {
        await evaluate(
          `island.setState(s=>({expanded:false,inside:false,hoverSuppressed:false,activityPickerOpen:true,pickedActivity:'music',settings:{...s.settings,silhouette:${JSON.stringify(silhouette)},roundness:${roundness},notchHeight:${notchHeight},shoulderWidth:300}}))`,
        );
        await frames();
        const result = await evaluate(
          `(()=>{const frame=document.querySelector('.island-frame').getBoundingClientRect();const parts=[...document.querySelectorAll('.n-activity-choice,.n-activity-picker-strip')];return parts.every(e=>{const r=e.getBoundingClientRect();return r.left>=frame.left-1&&r.right<=frame.right+1&&r.top>=frame.top-1&&r.bottom<=frame.bottom+1})})()`,
        );
        assert(result, `Picker overflow: ${silhouette}, roundness ${roundness}, strip ${notchHeight}`);
      }
  await evaluate(
    `(async()=>{const{useDownloads}=await import('/src/downloads/Downloads.tsx');useDownloads.setState({items:[{id:'test',name:'example.zip',path:'',source:'Browser',received:100,total:1000,speed:100,status:'downloading'}]});island.setState(s=>({settings:{...s.settings}}))})()`,
  );
  await frames();
  assert.equal(await evaluate(`document.querySelectorAll('.n-activity-choice').length`), 3);
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: "Escape", code: "Escape" });
  await new Promise((r) => setTimeout(r, 250));
  await frames();
  assert.equal(await evaluate(`island.getState().activityPickerOpen`), false);
  assert.equal(await evaluate(`document.querySelectorAll('.n-activity-picker').length`), 0);
  await evaluate(
    `(async()=>{const{useDownloads}=await import('/src/downloads/Downloads.tsx');useDownloads.setState({items:[]})})()`,
  );
  // On every edge hover shows the choices, a choice only switches the strip
  // and the strip opens its page; an upright side strip is as tall as its readings.
  for (const [edge, position] of [
    ["top", { x: 0.5, y: 0 }],
    ["bottom", { x: 0.5, y: 1 }],
    ["left", { x: 0, y: 0.5 }],
    ["right", { x: 1, y: 0.5 }],
  ]) {
    await evaluate(
      `island.setState(s=>({expanded:false,inside:false,hoverSuppressed:false,activityPickerOpen:false,pickedActivity:'sessions',notice:null,settings:{...s.settings,silhouette:'notch',position:${JSON.stringify(position)}}}))`,
    );
    await new Promise((r) => setTimeout(r, 250));
    await frames();
    if (edge === "left" || edge === "right") {
      const fit = await evaluate(`(()=>{
        const strip=document.querySelector('.s-side').getBoundingClientRect();
        const parts=[...document.querySelectorAll('.s-side .side-item > *')].map(e=>e.getBoundingClientRect());
        return {height:strip.height,thickness:strip.width,lead:Math.min(...parts.map(r=>r.top))-strip.top,slack:strip.bottom-Math.max(...parts.map(r=>r.bottom)),inside:parts.every(r=>r.left>=strip.left-0.5&&r.right<=strip.right+0.5&&r.top>=strip.top&&r.bottom<=strip.bottom)};
      })()`);
      assert(fit.inside, `${edge}: the upright strip's readings leave it`);
      // Notch fit holds on a side edge too (the loop above left a 64 px notch with 300 % ears):
      // the strip is as thick as the notch and its readings stay between the ears.
      const notchFit = await evaluate(`(()=>{
        const frame=document.querySelector('.island-frame').getBoundingClientRect();
        const parts=[...document.querySelectorAll('.s-side .side-item > *')].map(e=>e.getBoundingClientRect());
        return {thickness:frame.width,first:Math.min(...parts.map(r=>r.top))-frame.top,last:frame.bottom-Math.max(...parts.map(r=>r.bottom))};
      })()`);
      const ears = Math.min(14, 64 * 0.19) * 3;
      assert(
        Math.abs(notchFit.thickness - 64) < 1 && notchFit.first > ears && notchFit.last > ears,
        `${edge}: Notch fit is not followed on a side edge (${JSON.stringify(notchFit)})`,
      );
      // The room left at each end (sideFrame: the ears, then the rounded corner's room, at
      // most half the thickness) is the same at both ends, and no more than that.
      const end = ears + fit.thickness / 2;
      assert(
        fit.slack <= end + 2 && Math.abs(fit.lead - fit.slack) <= 2,
        `${edge}: the upright strip is taller than what it shows (${JSON.stringify(fit)})`,
      );
    }
    await evaluate(`island.getState().pointerEnter()`);
    await new Promise((r) => setTimeout(r, 300));
    await frames();
    assert.equal(
      await evaluate(`document.querySelectorAll('.n-activity-choice').length`),
      2,
      `${edge}: hover did not show the choices`,
    );
    await evaluate(`document.querySelector('.n-activity-choice[aria-label="Music"]').click()`);
    await new Promise((r) => setTimeout(r, 150));
    await frames();
    assert(
      await evaluate(
        `!island.getState().expanded && island.getState().pickedActivity==='music' && !!document.querySelector('.n-activity-picker-header :is(.m-strip,.m-side)') && document.querySelectorAll('.n-activity-choice').length===2`,
      ),
      `${edge}: a choice must only switch the strip`,
    );
    await evaluate(`document.querySelector('.n-activity-picker-header :is(.m-strip,.m-side)').click()`);
    await frames();
    assert(
      await evaluate(`island.getState().expanded && island.getState().selected==='music'`),
      `${edge}: the strip did not open its page`,
    );
    await evaluate(`island.getState().collapse();island.getState().pointerExit()`);
    await frames();
  }
  // A notch on the bottom edge is the top's turned over: the same Notch fit
  // gives the same strip, with the readings as far from its ends, at both edges.
  const flipped = {};
  for (const [edge, position] of [
    ["top", { x: 0.5, y: 0 }],
    ["bottom", { x: 0.5, y: 1 }],
  ]) {
    await evaluate(
      `island.setState(s=>({expanded:false,inside:false,hoverSuppressed:false,activityPickerOpen:false,pickedActivity:'sessions',notice:null,settings:{...s.settings,silhouette:'notch',roundness:100,notchWidth:100,notchHeight:28,shoulderWidth:20,shoulderHeight:300,position:${JSON.stringify(position)}}}))`,
    );
    await new Promise((r) => setTimeout(r, 300));
    await frames();
    flipped[edge] = await evaluate(`(()=>{
      const frame=document.querySelector('.island-frame').getBoundingClientRect();
      const parts=[...document.querySelectorAll('.s-strip > *')].map(e=>e.getBoundingClientRect()).filter(r=>r.width>0);
      return {width:Math.round(frame.width),height:Math.round(frame.height),
        lead:Math.round(Math.min(...parts.map(r=>r.left))-frame.left),trail:Math.round(frame.right-Math.max(...parts.map(r=>r.right))),
        clip:{x:frame.left-20,y:frame.top-10,width:frame.width+40,height:frame.height+20,scale:2}};
    })()`);
    const shot = await send("Page.captureScreenshot", { format: "png", clip: flipped[edge].clip });
    await writeFile(resolve(`../build/notch-${edge}.png`), Buffer.from(shot.data, "base64"));
  }
  const { clip: _top, ...top } = flipped.top;
  const { clip: _bottom, ...bottom } = flipped.bottom;
  assert.deepEqual(bottom, top, "a notch on the bottom edge must be the top's, at the same sizes");
  console.log(
    `Activity picker passed: real music and Codex/Claude sessions, choices on hover, stable size, selection and keyboard, full page opening, paused music, 12 contour variants, third live activity, Escape, on every edge a choice switches the strip and the strip opens its page, upright strips fit their readings, a bottom notch is the top's (${JSON.stringify(top)}). Screenshots: build/activity-picker.png, build/notch-top.png, build/notch-bottom.png`,
  );
}
