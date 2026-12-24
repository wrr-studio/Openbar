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
    return told();
  };
  const told = () =>
    evaluate(`({told:told.map(n=>({title:n.title,detail:n.detail,session:n.session?.id})),
      expanded:island.getState().expanded,showing:!!document.querySelector('.n-notice')})`);
  // The sessions as they come every second while one waits.
  const read = async (snapshot = "snapshot(1)", ms = 700) => {
    await evaluate(`sessions.getState().receive(${snapshot})`);
    await settle(ms);
    return told();
  };
  const inFront = (context) => evaluate(`bridge.attention.current=async()=>(${JSON.stringify(context)})`);
  const app = { canAutoPresent: false, busy: true, fullscreen: false };
  const desk = { canAutoPresent: true, busy: false, fullscreen: false };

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

  // A second session's request keeps the first in the notice that takes its place.
  const both = await read("snapshot(2)");
  assert.deepEqual([both.told.length, both.told[1].detail], [2, "project-0, project-1"], "The first is still named");
  // A click opens the island on that session, though another app was in
  // front. Openbar is in front then, and answering leaves no notice behind.
  await load(app);
  await evaluate(`document.querySelector('.n-notice').click()`);
  await settle(300);
  assert.deepEqual(
    await evaluate(
      `({expanded:island.getState().expanded,selected:island.getState().selected,focused:sessions.getState().focused})`,
    ),
    { expanded: true, selected: "sessions", focused: "held0" },
  );
  await inFront(desk);
  await read();
  await evaluate(`island.getState().collapse()`);
  assert.equal((await read("snapshot(0)", 300)).showing, false, "An answered request must not come back in a notice");

  const several = await load(app, { waiting: 3 });
  assert.equal(several.told.length, 1, `Requests of one moment share a notice: ${JSON.stringify(several)}`);
  assert.equal(several.told[0].detail, "project-0, project-1, project-2");

  const quiet = {
    "whose own tab is in front": await load(app, { shownTabs: ["held0"] }),
    "in a full-screen app": await load({ ...app, fullscreen: true }),
    "in quiet hours": await load(app, {
      prefs: {
        quietHours: true,
        quietFrom: "00:00",
        quietTo: "23:59",
        quietDays: [0, 1, 2, 3, 4, 5, 6],
        quietAsksThrough: false,
      },
    }),
  };
  for (const [what, seen] of Object.entries(quiet))
    assert.deepEqual([seen.told.length, seen.expanded], [0, false], `A request ${what} must say nothing`);
  await evaluate(`sessions.setState(s=>({prefs:{...s.prefs,quietHours:false}}))`);
  assert.equal((await read()).told.length, 1, "It is told of when the quiet hours end");

  // Where only the closed island draws notices, one that would go unseen waits.
  const busy = {
    "open on another page": ["{expanded:true,selected:'music'}", "{expanded:false}"],
    "showing a message held open": [
      "{notice:{id:'m',kind:'notification',title:'Mail',priority:1,duration:60,notification:{id:1,app:'Mail',aumid:'m',time:0}},noticeExpanded:true}",
      "{notice:null,noticeExpanded:false}",
    ],
    "hidden until hover": [
      "{settings:{...island.getState().settings,opening:'hiddenUntilHover',hiddenShowsActivity:false}}",
      "{settings:{...island.getState().settings,opening:'click'}}",
    ],
  };
  for (const [what, [before, after]] of Object.entries(busy)) {
    await load(app, { waiting: 0 });
    await evaluate(`island.setState(${before})`);
    await evaluate(`told.length=0`);
    assert.equal((await read()).told.length, 0, `An island ${what} must keep the request for later`);
    await evaluate(`island.setState(${after})`);
    const later = await read();
    assert.deepEqual([later.told.length, later.showing], [1, true], `The request comes after an island ${what}`);
  }

  // Set not to open by itself (#382), the notice over the app was the one.
  await load(app, { prefs: { autoExpand: false } });
  await inFront(desk);
  const back = await read();
  assert.deepEqual([back.told.length, back.expanded], [1, false], "The desktop must bring no second notice");

  // Two that reach the desktop together share one there too.
  const pair = await load(desk, { waiting: 2, prefs: { autoExpand: false } });
  assert.equal(pair.told.at(-1).detail, "project-0, project-1", "Neither of two at the desktop may hide the other");

  // In the tray alone the sessions have a panel of their own (#331), whatever page the island is open on.
  await load(desk, { waiting: 0, prefs: { trayOpensPanel: true } });
  await evaluate(`(async()=>{
    const {usePlacement}=await import('/src/sessions/placement.ts');
    usePlacement.setState({placement:'tray',inIsland:false,inTray:true});
    window.panels=0; bridge.sessionsPanel.show=async()=>{panels++};
    const {settings}=island.getState();
    island.setState({settings:{...settings,hiddenModules:[...settings.hiddenModules,'sessions']},expanded:true,selected:'music'});
  })()`);
  await read();
  assert.equal(await evaluate("panels"), 1, "The tray's panel opens beside an island open on another page");

  // Behind the lock nothing is told of; after it, once, with a reminder due or not.
  await load(app, { waiting: 0 });
  await evaluate(`import('/src/sessions/awayWatcher.ts').then(m=>{window.away=m.awayState;away.locked=true})`);
  assert.equal((await read()).told.length, 0, "A request behind the lock must wait");
  await evaluate(`away.locked=false;away.returning=true`);
  assert.equal((await read()).told.length, 0, "The away card about to come goes first");
  await evaluate(`away.returning=false`);
  assert.equal((await read()).told.length, 1, "It is told of after the unlock");

  // The away card names its sessions already (#215).
  await load(app, { waiting: 0 });
  await evaluate(`sessions.setState({away:{since:0,lines:[{id:'held0'}]}})`);
  assert.equal((await read()).told.length, 0, "The away card names the session");

  // A question from a script (#410) that comes in a full-screen app waits for the way out of it.
  await load({ ...app, fullscreen: true }, { waiting: 0 });
  const ask = (...ids) =>
    evaluate(`import('/src/sessions/external.ts').then(m=>m.useExternal.setState({items:${JSON.stringify(ids)}.map(id=>({id,kind:'question',
    source:id+'.sh',text:'Ship it?',private:false,level:'info',yesNo:true,at:Date.now()/1000,options:['Yes','No'],deadline:Date.now()/1000+600}))}))`);
  await ask("q");
  assert.equal((await read("snapshot(0)")).told.length, 0, "A question in full screen must wait");
  await inFront(app);
  const question = await read("snapshot(0)");
  assert.deepEqual([question.told.length, question.showing], [1, true], "It comes on the way out");
  assert.equal((await read("snapshot(0)")).told.length, 1, "And once");
  // Two held, the first refused by a louder notice and answered meanwhile.
  await load({ ...app, fullscreen: true }, { waiting: 0 });
  await ask("first", "second");
  await read("snapshot(0)");
  await inFront(app);
  await evaluate(
    `island.setState({notice:{id:'loud',kind:'timer',title:'Timer',priority:9,duration:60}});told.length=0`,
  );
  await read("snapshot(0)");
  await ask("second");
  await evaluate(`island.setState({notice:null})`);
  assert.equal((await read("snapshot(0)")).told.length, 1, "The other question is still told of");

  const desktop = await load(desk);
  assert.deepEqual([desktop.told.length, desktop.expanded], [0, true], "On the desktop the island still opens");
  console.log("Held requests passed. Screenshot: build/held-request.png");
}
