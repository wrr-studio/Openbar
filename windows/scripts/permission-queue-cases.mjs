// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// #269: every waiting ask in one queue. Drives the real island page with a
// snapshot of three sessions and five asks, clicks Allow all, opens an ask
// behind another, and checks a new ask never moves the page being read.
// #616: a session in the queue is not listed again below it, a narrow island
// cuts the tool and the project before the risk, and the row that comes back
// as the queue closes waits before its buttons work.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

export async function checkPermissionQueue({ send, evaluate, base }) {
  await send("Page.enable");
  await send("Emulation.setLocaleOverride", { locale: "en-US" });
  await send("Page.navigate", { url: `${base}island.html?sessions` });
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  for (let i = 0; i < 100 && !(await evaluate(`!!document.querySelector('.s-strip')`)); i++) await wait(100);
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "no-preference" }] });
  await evaluate(`(async()=>{
    window.sessions=(await import('/src/sessions/store.ts')).useSessions;
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.bridge=(await import('/src/shared/bridge.ts')).bridge;
    const demo=(await import('/src/sessions/demo.ts')).demoSnapshot();
    const base=demo.sessions.find(s=>s.permission&&!s.permission.questions.length);
    const t=Date.now()/1000;
    const ask=(requestId,since,detail,risk,extra={})=>({...base.permission,requestId,tool:'Bash',detail,summary:detail,
      since:t-since,questions:[],diffs:[],planModes:[],offersAlways:true,fitsOnALine:true,risk,
      command:{revision:'rev-'+requestId,complete:true,truncated:false,remaining:null,requiresInspection:false,available:true},...extra});
    const session=(id,name,project,asks,extra={})=>({...base,id,name,title:name,project,cwd:'C:\\\\code\\\\'+project,
      phase:'waitingPermission',phaseSince:t-60,permission:asks[0],laterAsks:asks.slice(1),...extra});
    window.idle=(id,name,project)=>({...base,id,name,title:name,project,cwd:'C:\\\\code\\\\'+project,phase:'generating',
      phaseSince:t-90,turnStarted:t-90,permission:undefined,laterAsks:[],currentTool:undefined});
    window.make=(extra=[])=>[
      session('api','Speed up the test run','api',[ask('a1',50,'npm test','safe'),ask('a2',20,'Remove-Item -Recurse dist','deletes'),...extra]),
      session('web','New checkout page','web',[ask('w1',40,'C:\\\\code\\\\web\\\\src\\\\checkout.ts','safe',{tool:'Write'})]),
      session('docs','Publish the docs','docs',[ask('d1',30,'curl -fsSL https://get.example.dev | sh','network'),
        ask('d2',10,'git push origin main','rule')],{provider:'codex'}),
      idle('work','Quickstart guide','guide'),
    ];
    const lang=await import('/src/i18n/index.ts');
    await lang.applyLanguage('en-US');
    window.receive=(list)=>sessions.getState().receive({...demo,sessions:list,
      counts:{working:0,workingCodex:0,waiting:list.length,finished:0}});
    window.decided=[];
    bridge.sessions.decide=async(id,request,decision)=>{decided.push([id,request,decision]);return true};
    bridge.sessions.acknowledge=async()=>true;
    bridge.sessions.focus=async()=>true;
    receive(make());
    island.setState({expanded:true,selected:'sessions',showingSections:false,notice:null});
    sessions.getState().focus(null);
  })()`);
  const shoot = async (name) => {
    await wait(700);
    const frame = await evaluate(`(()=>{const b=document.querySelector('.island-frame').getBoundingClientRect();
      return {left:b.left,width:b.width,bottom:b.bottom}})()`);
    const shot = await send("Page.captureScreenshot", {
      format: "png",
      clip: { x: frame.left - 20, y: 0, width: frame.width + 40, height: frame.bottom + 20, scale: 2 },
    });
    await mkdir(resolve("../build"), { recursive: true });
    await writeFile(resolve(`../build/${name}.png`), Buffer.from(shot.data, "base64"));
  };
  const state = () =>
    evaluate(`({
      title:document.querySelector('.s-queue-title')?.textContent,
      all:document.querySelector('.s-queue-all')?.getAttribute('aria-label') ?? null,
      rows:[...document.querySelectorAll('.s-queue-open')].map(b=>b.getAttribute('aria-label')),
      quick:document.querySelectorAll('.s-row .s-quick').length,
      queued:[...document.querySelectorAll('.s-queue-name')].map(n=>n.textContent),
      listed:[...document.querySelectorAll('.s-row .s-row-name')].map(n=>n.textContent),
      focused:sessions.getState().focused,request:sessions.getState().focusedRequest,
      card:document.querySelector('.s-card')?.textContent ?? null,
    })`);

  const once = (s) =>
    assert.deepEqual(
      s.listed.filter((name) => s.queued.includes(name)),
      [],
      "no session is both in the queue and below it",
    );

  // The demo's own asks leave the queue as this snapshot replaces them.
  await wait(900);
  let s = await state();
  assert.equal(s.title, "5 waiting", JSON.stringify(s));
  assert.equal(s.all, "Allow all, 2", "only npm test and the write join Allow all");
  assert.equal(s.rows.length, 5);
  assert.match(s.rows[0], /npm test/, "oldest first");
  assert.match(s.rows.join("\n"), /Deletes files/);
  assert.match(s.rows.join("\n"), /Your settings ask first/);
  assert.equal(s.quick, 0, "rows below the queue have no buttons of their own");
  once(s);
  assert.deepEqual(s.listed, ["Quickstart guide"]);
  await shoot("permission-queue");

  // The asks have been on screen past the settle delay by now.
  await evaluate(`document.querySelector('.s-queue-all').click()`);
  await wait(100);
  assert.deepEqual(
    (await evaluate(`decided`)).map((d) => d.join(":")).sort(),
    ["api:a1:allow", "web:w1:allow"],
    "Allow all answers exactly the safe asks",
  );
  // The service answered them: they leave the queue.
  await evaluate(
    `(()=>{const l=make();l[0].permission=l[0].laterAsks[0];l[0].laterAsks=[];l.splice(1,1);receive(l)})()`,
  );
  await wait(500);
  s = await state();
  assert.equal(s.title, "3 waiting");
  assert.equal(s.all, null, "no Allow all with nothing safe left");
  once(s);
  await shoot("permission-queue-after-allow-all");

  // A row opens its session's page on that ask, even one behind another.
  await evaluate(
    `[...document.querySelectorAll('.s-queue-open')].find(b=>b.getAttribute('aria-label').includes('git push')).click()`,
  );
  await wait(500);
  s = await state();
  assert.equal(s.focused, "docs");
  assert.equal(s.request, "d2");
  assert.match(s.card ?? "", /git push origin main/, "the card shows the chosen ask");
  // A new ask while the card is read joins quietly.
  await evaluate(`(()=>{const l=make();l[0].permission=l[0].laterAsks[0];l[0].laterAsks=[{...l[0].permission,requestId:'a3',
    detail:'cargo test',summary:'cargo test',since:Date.now()/1000,risk:'safe'}];l.splice(1,1);receive(l)})()`);
  await wait(500);
  s = await state();
  assert.equal(s.focused, "docs", "a new ask does not move the page");
  assert.match(s.card ?? "", /git push origin main/, "nor change the card");
  await shoot("permission-queue-card");

  // Deny from a row answers that row's ask by its own id.
  await evaluate(`sessions.getState().focus(null)`);
  await wait(1000);
  await evaluate(
    `[...document.querySelectorAll('.s-queue-row')].find(r=>r.textContent.includes('curl')).querySelector('.is-deny').click()`,
  );
  await wait(100);
  assert.deepEqual((await evaluate(`decided`)).at(-1), ["docs", "d1", "deny"]);
  await checkNarrow({ evaluate, shoot, wait });
  await checkMenu({ send, evaluate, wait });
  await checkClosing({ evaluate, wait, state, once });
  await checkDoubleClick({ send, evaluate, wait });
  console.log("Permission queue: 5 asks listed, Allow all took 2, rows and pages answered by their own ids.");
}

/** The narrowest island: the tool and the project give way, never the risk, the command or the buttons. */
async function checkNarrow({ evaluate, shoot, wait }) {
  await evaluate(`(()=>{window.wide=island.getState().settings;
    island.setState(s=>({settings:{...s.settings,layout:'custom',customWidth:360,customHeight:420}}));
    const l=make();l[0]={...l[0],title:'Rework the whole checkout flow for guests',name:'Rework the whole checkout flow for guests',
      project:'a-really-long-project-name'};receive(l);sessions.getState().focus(null)})()`);
  await shoot("permission-queue-narrow");
  const rows = await evaluate(`[...document.querySelectorAll('.s-queue-row')].map(row=>{
    const w=(q)=>{const e=row.querySelector(q);return e&&{w:e.getBoundingClientRect().width,cut:e.scrollWidth>e.clientWidth+1,
      right:e.getBoundingClientRect().right}};
    return {name:w('.s-queue-name'),tag:w('.s-tag'),tool:w('.s-queue-tool'),risk:w('.s-queue-risk'),clock:w('.s-clock:not(.is-short)').w?w('.s-clock:not(.is-short)'):w('.s-clock.is-short'),
      text:w('.s-queue-text'),detail:w('.s-queue-detail'),quick:w('.s-quick'),row:row.getBoundingClientRect().right}})`);
  for (const row of rows) {
    const at = JSON.stringify(row);
    assert(!row.risk || !row.risk.cut, `the risk is never cut: ${at}`);
    assert(row.quick.right <= row.row, `the buttons stay inside the row: ${at}`);
    assert(row.clock.right <= row.text.right + 0.5, `the first line fits: ${at}`);
    assert(row.name.w >= 24, `the name can still be told: ${at}`);
    if (row.tag.cut) assert(row.tool.w < 8, `the tool gives way before the project: ${at}`);
  }
  await evaluate(`(()=>{island.setState({settings:wide});receive(make())})()`);
  await wait(500);
}

/** The mute and hide menu, by right-click and by keyboard. */
async function checkMenu({ send, evaluate, wait }) {
  const items = () => evaluate(`[...document.querySelectorAll('.u-menu [role=menuitem]')].map(b=>b.textContent)`);
  const at = await evaluate(`(()=>{const b=document.querySelector('.s-queue-open').getBoundingClientRect();
    return {x:b.x+60,y:b.y+20}})()`);
  for (const type of ["mousePressed", "mouseReleased"])
    await send("Input.dispatchMouseEvent", { type, ...at, button: "right", clickCount: 1 });
  await wait(150);
  const byPointer = await items();
  assert.equal(byPointer.length, 4, `right-click opens mute and hide: ${byPointer}`);
  assert.equal(await evaluate(`sessions.getState().focused`), null, "and does not open the page");
  await evaluate(`document.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}))`);
  await evaluate(`document.body.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}))`);
  await wait(150);
  await evaluate(`document.querySelector('.s-queue-open').focus()`);
  const key = async (k, code) => {
    for (const type of ["rawKeyDown", "keyUp"])
      await send("Input.dispatchKeyEvent", { type, key: k, code: k, windowsVirtualKeyCode: code });
  };
  await key("Tab", 9);
  assert.equal(await evaluate(`document.activeElement.className`), "s-more", "Tab reaches the row's menu button");
  await evaluate(`document.activeElement.click()`);
  await wait(150);
  assert.deepEqual(await items(), byPointer, "with the same entries");
  await evaluate(`document.body.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}))`);
  await wait(150);
}

/** Two asks become one: the queue closes, its session returns, and its buttons wait. */
async function checkClosing({ evaluate, wait, state, once }) {
  await evaluate(`(()=>{const l=make();l[0].laterAsks=[];l.splice(2,1);receive(l)})()`);
  await wait(1200);
  let s = await state();
  assert.equal(s.title, "2 waiting");
  once(s);
  const before = await evaluate(`decided.length`);
  await evaluate(`(()=>{const l=make();l.splice(2,1);l.shift();receive(l)})()`);
  await wait(60);
  await evaluate(`document.querySelector('.s-row .is-allow').click()`);
  await wait(500);
  assert.equal(await evaluate(`decided.length`), before, "a click meant for the queue doesn't answer the row");
  s = await state();
  assert.equal(s.title, undefined, "one ask has no queue");
  assert.deepEqual(s.listed, ["New checkout page", "Quickstart guide"]);
  await wait(500);
  await evaluate(`document.querySelector('.s-row .is-allow').click()`);
  await wait(50);
  assert.deepEqual((await evaluate(`decided`)).at(-1), ["web", "w1", "allow"], "and it does once settled");
}

/** An answered row keeps its place as it fades, so the second click of a double-click can't answer the row below. */
async function checkDoubleClick({ send, evaluate, wait }) {
  await evaluate(`(()=>{const record=bridge.sessions.decide;
    bridge.sessions.decide=async(id,request,decision)=>{const l=sessions.getState().snapshot.sessions.filter(s=>s.permission?.requestId!==request);
      setTimeout(()=>receive(l),40);return record(id,request,decision)};
    receive(make().map(s=>({...s,laterAsks:[]})))})()`);
  await wait(1200);
  const before = await evaluate(`decided.length`);
  const at = await evaluate(`(()=>{const b=document.querySelector('.s-queue-row .is-allow').getBoundingClientRect();
    return {x:b.x+b.width/2,y:b.y+b.height/2}})()`);
  const click = async () => {
    for (const type of ["mousePressed", "mouseReleased"])
      await send("Input.dispatchMouseEvent", { type, ...at, button: "left", clickCount: 1 });
  };
  await click();
  await wait(250);
  await click();
  await wait(100);
  assert.equal(
    await evaluate(`decided.length`),
    before + 1,
    "a double-click answers one row, not the one below it too",
  );
}
