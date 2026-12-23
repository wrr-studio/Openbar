// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

// #594: a request that comes while the person works in another app, on the
// same desktop or another one, says so in a notice instead of waiting unseen
// for a return to the desktop. The page's own path from a snapshot, with only
// what the system reports as in front, and as shown in a terminal, set here.
export async function checkHeldRequests({ send, evaluate, base }) {
  const settle = (ms) => new Promise((r) => setTimeout(r, ms));
  const load = async (context, { shownTabs = [], waiting = 1, prefs = {} } = {}) => {
    await send("Page.navigate", { url: `${base}island.html` });
    for (let i = 0; i < 100; i++) {
      if (await evaluate(`!!document.querySelector('.n-activation')`)) break;
      await settle(100);
    }
    await evaluate(`(async()=>{
      window.island=(await import('/src/island/store.ts')).useIsland;
      window.sessions=(await import('/src/sessions/store.ts')).useSessions;
      window.bridge=(await import('/src/shared/bridge.ts')).bridge;
      const demo=(await import('/src/sessions/demo.ts')).demoSnapshot();
      await document.fonts.ready;
      bridge.attention.current=async()=>(${JSON.stringify(context)});
      bridge.sessions.terminalShown=async(ids)=>ids.every(id=>${JSON.stringify(shownTabs)}.includes(id));
      window.told=[];
      island.subscribe((s,p)=>{if(s.notice&&s.notice!==p.notice)told.push(s.notice)});
      sessions.setState(s=>({prefs:{...s.prefs,...${JSON.stringify(prefs)}},names:Object.fromEntries([0,1,2].map(i=>['held'+i,'project-'+i]))}));
      const ask=demo.sessions.find(s=>s.phase==='waitingPermission');
      window.snapshot=(n)=>({...demo,sessions:Array.from({length:n},(_,i)=>({...ask,id:'held'+i,
        permission:{...ask.permission,requestId:'r'+i}}))});
      sessions.getState().receive(snapshot(${waiting}));
    })()`);
    await settle(700);
    return evaluate(`({told:told.map(n=>({title:n.title,detail:n.detail,session:n.session?.id})),
      expanded:island.getState().expanded,showing:!!document.querySelector('.n-notice')})`);
  };
  const app = { canAutoPresent: false, busy: true, fullscreen: false };

  const one = await load(app);
  assert.equal(one.told.length, 1, `A request over another app must say so once: ${JSON.stringify(one)}`);
  assert.equal(one.told[0].session, "held0");
  assert(one.showing && !one.expanded, "In a notice, not by opening over the work");
  const frame = await evaluate(
    `(()=>{const b=document.querySelector('.island-frame').getBoundingClientRect();return{x:b.left-20,y:0,width:b.width+40,height:60}})()`,
  );
  const shot = await send("Page.captureScreenshot", { format: "png", clip: { ...frame, scale: 3 } });
  await mkdir(resolve("../build"), { recursive: true });
  await writeFile(resolve("../build/held-request.png"), Buffer.from(shot.data, "base64"));

  // A click opens the island on that session, though another app was in front.
  await evaluate(`document.querySelector('.n-notice').click()`);
  await settle(300);
  assert.deepEqual(
    await evaluate(
      `({expanded:island.getState().expanded,selected:island.getState().selected,focused:sessions.getState().focused})`,
    ),
    { expanded: true, selected: "sessions", focused: "held0" },
  );

  const several = await load(app, { waiting: 3 });
  assert.equal(several.told.length, 1, `Requests of one moment share a notice: ${JSON.stringify(several)}`);
  assert.equal(several.told[0].detail, "project-0, project-1, project-2");

  const quiet = {
    "whose own tab is in front": await load(app, { shownTabs: ["held0"] }),
    "in a full-screen app": await load({ ...app, fullscreen: true }),
  };
  for (const [what, seen] of Object.entries(quiet))
    assert.deepEqual([seen.told.length, seen.expanded], [0, false], `A request ${what} must say nothing`);

  const desktop = await load({ canAutoPresent: true, busy: false, fullscreen: false });
  assert.deepEqual([desktop.told.length, desktop.expanded], [0, true], "On the desktop the island still opens");
  console.log("Held requests passed. Screenshot: build/held-request.png");
}
