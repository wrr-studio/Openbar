// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Start a session later, and queue a prompt for when a turn ends (#512): Start
// now and Start at… on New session's last step and its time picker, the
// Scheduled list with a missed and a failed start and an unsent prompt, a
// row's Edit, Send when done and the prompts waiting under a working
// session's reply box, and the clock on the closed island. Each fits every
// island size, the side edge and the enlarged page, in English and in the
// longest languages, German and Russian; rows grow in on a spring, and with
// reduced motion only fade; the picker works from the keyboard.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const SIZES = [
  { key: "compact", settings: { layout: "compact" } },
  { key: "spacious", settings: { layout: "spacious" } },
  { key: "small", settings: { layout: "custom", customWidth: 360, customHeight: 300 } },
  { key: "wide", settings: { layout: "custom", customWidth: 600, customHeight: 420 } },
  { key: "enlarged", settings: { layout: "custom", customWidth: 600, customHeight: 420 }, enlarged: true },
  { key: "side", settings: { layout: "custom", customWidth: 440, customHeight: 420 }, position: { x: 0, y: 0.4 } },
];
const LANGUAGES = ["en-US", "de", "ru"];
const LONG = "customer-analytics-dashboard-with-a-very-long-name";

export async function checkScheduled({ send, evaluate, base }) {
  await send("Page.navigate", { url: `${base}island.html?sessions` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.s-strip, .n-activation')`).catch(() => false)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.sessions=(await import('/src/sessions/store.ts')).useSessions;
    window.agentsStore=(await import('/src/agents/store.ts')).useAgents;
    window.i18n=await import('/src/i18n/index.ts');
    window.prefs=await import('/src/shared/prefs.ts');
    const {bridge}=await import('/src/shared/bridge.ts');
    bridge.sessions.recentFolders=async()=>[{path:'C:/code/${LONG}',name:'${LONG}'}];
    const demo=(await import('/src/sessions/demo.ts')).demoSnapshot();
    const now=Date.now()/1000;
    const request=(agent,prompt)=>({folder:'C:/code/${LONG}',configHome:null,prompt,background:true,agent,
      model:null,effort:null,sameFolder:false,safeCommands:['npm test']});
    const working={...demo.sessions.find(s=>s.id==='d1')??demo.sessions[0],id:'work-512',provider:'claude',
      phase:'generating',project:'${LONG}',acceptsReplies:true,permission:undefined,laterAsks:undefined,
      waitingFor:undefined,ended:undefined};
    window.later512={
      scheduled:[
        {id:'a',at:now+3725,limitReset:false,request:request('claude','Migrate the reporting pipeline to the new warehouse and keep every dashboard working'),
          project:'${LONG}',created:now,state:'waiting'},
        {id:'b',at:now+605,limitReset:true,request:request('codex','Run the whole test suite and fix what fails'),
          project:'api',created:now,state:'waiting'},
        {id:'c',at:now-3600,limitReset:false,request:request('claude','Overnight refactor of the billing module'),
          project:'billing',created:now-7200,state:'missed'},
        {id:'d',at:now-60,limitReset:false,request:request('codex',''),project:'web',created:now-600,state:'failed',reason:'notTrusted'},
      ],
      queued:[
        {id:'q1',session:'work-512',text:'Now update the changelog and the docs for the new warehouse',created:now,provider:'claude',project:'${LONG}',name:'n',state:'waiting'},
        {id:'q2',session:'work-512',text:'Then open a pull request',created:now,provider:'claude',project:'${LONG}',name:'n',state:'waiting'},
        {id:'q3',session:'gone',text:'Write the release notes for version two of the importer',created:now,provider:'codex',project:'importer',name:'n',state:'unsent',reason:'ended'},
      ],
    };
    window.show512=(what)=>{
      const base={...demo,canStart:true,canStartCodex:true,backgroundAvailable:true};
      if(what==='empty')return sessions.setState({snapshot:{...base,sessions:[],counts:{...demo.counts,working:0,workingCodex:0,waiting:0,limited:0,finished:0,open:0},scheduled:later512.scheduled.slice(0,2),queued:[]}});
      if(what==='running')return sessions.setState({snapshot:{...base,sessions:[working],counts:{...demo.counts,working:1,workingCodex:0,waiting:0,limited:0,finished:0,open:0},scheduled:later512.scheduled,queued:[]}});
      if(what==='none')return sessions.setState({snapshot:{...base,sessions:[working,...demo.sessions.filter(s=>s.id!==working.id)],scheduled:[],queued:[]}});
      sessions.setState({snapshot:{...base,sessions:[working,...demo.sessions.filter(s=>s.id!==working.id)],
        scheduled:later512.scheduled,queued:later512.queued}});
    };
    // A spent five-hour window, for "When my limit resets".
    const snap=agentsStore.getState().snapshot;
    agentsStore.setState({snapshot:{...snap,limits:{...snap.limits,claude:{provider:'claude',windows:[
      {id:'5h',kind:'session',minutes:300,scope:null,usedPercent:100,resetsAt:(now+5400)*1000,estimatedResetsAt:null}]}}}});
    await document.fonts.ready;
  })()`);
  const settle = () => evaluate(`(async()=>{for(let i=0;i<24;i++)await new Promise(requestAnimationFrame)})()`);
  const pause = (ms = 250) => new Promise((r) => setTimeout(r, ms));
  await mkdir(resolve("../build/scheduled"), { recursive: true });
  const shot = async (name) => {
    const image = await send("Page.captureScreenshot", { format: "png" });
    await writeFile(resolve(`../build/scheduled/${name}.png`), Buffer.from(image.data, "base64"));
  };
  /** Every element `selector` finds stays inside the element `within` finds, and spills nothing. */
  const fits = (within, selector) =>
    evaluate(`(()=>{
      const box=document.querySelector(${JSON.stringify(within)});
      if(!box)return {missing:${JSON.stringify(within)}};
      const b=box.getBoundingClientRect();
      const bad=[];
      for(const e of document.querySelectorAll(${JSON.stringify(selector)})){
        const r=e.getBoundingClientRect();
        if(r.width===0&&r.height===0)continue;
        if(r.left<b.left-1||r.right>b.right+1)bad.push((e.className||e.tagName)+' '+Math.round(r.left)+'..'+Math.round(r.right)+' in '+Math.round(b.left)+'..'+Math.round(b.right));
        if(e.scrollWidth-e.clientWidth>1&&getComputedStyle(e).overflowX==='visible')bad.push((e.className||e.tagName)+' spills '+(e.scrollWidth-e.clientWidth));
      }
      return {count:document.querySelectorAll(${JSON.stringify(selector)}).length,bad};
    })()`);
  const expectFit = async (where, within, selector, least = 1) => {
    const seen = await fits(within, selector);
    assert(!seen.missing, `${where}: ${seen.missing} shows`);
    assert(seen.count >= least, `${where}: ${selector} shows (${seen.count})`);
    assert.deepEqual(seen.bad, [], `${where}: ${selector} stays inside ${within}`);
  };

  for (const language of LANGUAGES) {
    await evaluate(`i18n.applyLanguage(${JSON.stringify(language)})`);
    for (const size of SIZES) {
      const where = `${language} ${size.key}`;
      await evaluate(`(async()=>{
        await prefs.setPrefs({island:{position:${JSON.stringify(size.position ?? { x: 0.5, y: 0 })}}});
        island.setState(s=>({expanded:true,pinned:true,selected:'sessions',notice:null,showingSections:false,
          sessionsEnlarged:${!!size.enlarged},settings:{...s.settings,...${JSON.stringify(size.settings)}}}));
        show512('all');
        sessions.setState({focused:null,composing:false});
      })()`);
      await settle();
      await pause();

      // The Scheduled list and the unsent prompt, above the sessions.
      await expectFit(`${where} list`, ".s-list", ".s-later-card", 5);
      await expectFit(`${where} list`, ".s-list", ".s-later-actions button", 9);
      const row = await evaluate(`(()=>{
        const out=[];
        for(const row of document.querySelectorAll('.s-later-row')){
          const r=row.getBoundingClientRect();
          const acts=row.querySelector('.s-later-actions').getBoundingClientRect();
          const name=row.querySelector('.s-row-name').getBoundingClientRect();
          const session=document.querySelector('.s-row:not(.s-later-row)')?.getBoundingClientRect().height??46;
          out.push({right:r.right,acts:acts.right,actsLeft:acts.left,nameRight:name.right,height:r.height,session});
        }
        return out;
      })()`);
      for (const r of row) {
        assert(r.acts <= r.right + 1, `${where}: a row's buttons stay inside it`);
        assert(r.nameRight <= r.actsLeft + 1, `${where}: a long prompt truncates before the buttons`);
        assert(
          Math.abs(r.height - r.session) <= 1,
          `${where}: a row keeps the session rows' height (${r.height} vs ${r.session})`,
        );
      }
      await shot(`list-${language}-${size.key}`);

      // Edit opens under the row and fits.
      await evaluate(`document.querySelectorAll('.s-later-card')[2].querySelectorAll('.s-later-icon')[1].click()`);
      await settle();
      await pause(400);
      await expectFit(`${where} edit`, ".s-list", ".s-later-edit, .s-later-edit .s-later-picker > *", 3);
      if (language !== "en-US" || size.key === "wide") await shot(`edit-${language}-${size.key}`);
      await evaluate(`document.querySelector('.s-later-edit .s-later-picker .s-step-arrow').click()`);
      await settle();

      // New session's last step: Start now and Start at…
      await evaluate(`sessions.setState({composing:true})`);
      await settle();
      await pause(300);
      await evaluate(`document.querySelectorAll('.s-step-bar .s-step')[3].click()`);
      await settle();
      await pause(300);
      await expectFit(`${where} new session`, ".s-new-session", ".s-step-footer > *", 2);
      const footer = await evaluate(`(()=>{
        const open=document.querySelector('.s-later-open');const start=document.querySelector('.s-new-start');
        const r=e=>e.getBoundingClientRect();
        return open&&start?{open:r(open).right,start:r(start).left,openText:open.innerText,startText:start.innerText,
          sameRow:Math.abs(r(open).top-r(start).top)<2}:null;
      })()`);
      assert(footer, `${where}: Start at… shows beside Start now`);
      assert(footer.open <= footer.start + 1 && footer.sameRow, `${where}: Start at… sits before Start now`);
      await shot(`new-${language}-${size.key}`);
      await evaluate(`document.querySelector('.s-later-open').click()`);
      await settle();
      await pause(300);
      await expectFit(`${where} picker`, ".s-new-session", ".s-later-picker > *, .s-later-day", 6);
      const picker = await evaluate(`(()=>{
        const days=[...document.querySelectorAll('.s-later-day')].map(b=>b.getAttribute('aria-label'));
        const confirm=document.querySelector('.s-later-confirm');
        return {days,confirm:confirm?.innerText,overflow:confirm?confirm.scrollWidth-confirm.clientWidth:0};
      })()`);
      assert.equal(picker.days.length, 3, `${where}: today, tomorrow and the limit's reset`);
      assert(picker.overflow <= 1, `${where}: the schedule button's words fit`);
      await shot(`picker-${language}-${size.key}`);
      await evaluate(`document.querySelectorAll('.s-later-day')[2].click()`);
      await settle();
      await pause(300);
      await expectFit(`${where} reset`, ".s-new-session", ".s-later-picker > *", 3);
      if (language !== "en-US" || size.key === "wide") await shot(`picker-reset-${language}-${size.key}`);
      await evaluate(`sessions.setState({composing:false})`);
      await settle();

      // A working session's page: Send when done and the prompts waiting under its reply box.
      await evaluate(
        `(()=>{sessions.setState({focused:'work-512'});sessions.getState().setDraft('work-512','And then run the linter on every package')})()`,
      );
      await settle();
      await pause(300);
      await expectFit(`${where} queued`, ".s-reply", ".s-queued-row, .s-queued-title, .s-reply-row, .s-send-later", 4);
      const reply = await evaluate(`(()=>{
        const later=document.querySelector('.s-send-later')?.getBoundingClientRect();
        const send=document.querySelector('.s-reply-row .s-send:not(.s-send-later)')?.getBoundingClientRect();
        const field=document.querySelector('.s-reply-field');
        return later&&send?{gap:send.left-later.right,padding:parseFloat(getComputedStyle(field).paddingRight)}:null;
      })()`);
      assert(reply, `${where}: Send when done shows beside Send`);
      assert(reply.gap >= 0, `${where}: Send when done doesn't cover Send`);
      assert(reply.padding >= 60, `${where}: the words stop before both buttons`);
      await shot(`reply-${language}-${size.key}`);
      await evaluate(`(()=>{sessions.getState().setDraft('work-512','');sessions.setState({focused:null})})()`);
      await settle();
    }
  }

  // The closed island: the clock while only starts wait, beside the counts while sessions run.
  await evaluate(`i18n.applyLanguage('en-US')`);
  for (const [key, position] of [
    ["top", { x: 0.5, y: 0 }],
    ["side", { x: 0, y: 0.4 }],
  ]) {
    // Nothing waits on the person here: a wait opens the island by itself.
    for (const what of ["empty", "running"]) {
      await evaluate(`(async()=>{
        await prefs.setPrefs({island:{position:${JSON.stringify(position)}}});
        island.setState(s=>({expanded:false,pinned:false,notice:null,sessionsEnlarged:false,
          settings:{...s.settings,layout:'compact'}}));
        sessions.setState({focused:null,composing:false});
        show512(${JSON.stringify(what)});
      })()`);
      await settle();
      await pause(400);
      const clock = await evaluate(`(()=>{
        const strip=document.querySelector('.s-strip, .s-side');
        if(!strip)return null;
        const marks=[...strip.querySelectorAll('svg.lucide-clock')];
        const b=strip.getBoundingClientRect();
        return {count:marks.length,inside:marks.every(m=>{const r=m.getBoundingClientRect();
          return r.left>=b.left-1&&r.right<=b.right+1&&r.top>=b.top-1&&r.bottom<=b.bottom+1})};
      })()`);
      if (!clock?.count) {
        await shot(`closed-${key}-${what}-failed`);
        console.log(await evaluate(`document.querySelector('.n-island, body')?.innerText.slice(0,300)`));
        console.log(
          await evaluate(
            `JSON.stringify({expanded:island.getState().expanded,notice:island.getState().notice?.kind,act:Object.keys(island.getState().activities??{})})`,
          ),
        );
      }
      assert(clock && clock.count >= 1, `closed ${key} ${what}: the clock shows`);
      assert(clock.inside, `closed ${key} ${what}: the clock stays inside the island`);
      await shot(`closed-${key}-${what}`);
    }
  }

  // Rows grow in on a spring; with reduced motion they only fade.
  await evaluate(`(async()=>{
    await prefs.setPrefs({island:{position:{x:0.5,y:0}}});
    island.setState(s=>({expanded:true,pinned:true,selected:'sessions',sessionsEnlarged:false,
      settings:{...s.settings,layout:'custom',customWidth:600,customHeight:420}}));
  })()`);
  for (const reduced of [false, true]) {
    await send("Emulation.setEmulatedMedia", {
      features: [{ name: "prefers-reduced-motion", value: reduced ? "reduce" : "no-preference" }],
    });
    await evaluate(`(()=>{sessions.setState({focused:'work-512'});show512('none')})()`);
    await settle();
    await evaluate(`sessions.setState({focused:null})`);
    await settle();
    const frames = await evaluate(`(async()=>{
      show512('all');
      const heights=[];
      const start=performance.now();
      while(performance.now()-start<600){
        await new Promise(requestAnimationFrame);
        heights.push(document.querySelector('.s-later-section')?.getBoundingClientRect().height??0);
      }
      return heights;
    })()`);
    const end = frames.at(-1);
    assert(end > 100, "the Scheduled list takes its room");
    const between = frames.some((h) => h > 1 && h < end - 1);
    if (reduced) assert(!between, "reduced motion keeps the change and drops the growing");
    else assert(between, "the Scheduled list grows in over several frames");
  }
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "reduce" }] });

  // Keyboard: Start at… opens the picker, arrows move between the days, the
  // fields step with the arrows, Escape closes it.
  await evaluate(`(()=>{show512('all');sessions.setState({focused:null,composing:true})})()`);
  await settle();
  await pause(300);
  await evaluate(`document.querySelectorAll('.s-step-bar .s-step')[3].click()`);
  await settle();
  await pause(300);
  await evaluate(`document.querySelector('.s-later-open').focus()`);
  assert(
    await evaluate(`document.activeElement?.classList.contains('s-later-open')`),
    "Start at… takes keyboard focus",
  );
  await evaluate(`document.activeElement.click()`);
  await settle();
  await evaluate(`document.querySelector('.s-later-day.is-selected').focus()`);
  const before = await evaluate(`document.querySelector('.s-later-day.is-selected').innerText`);
  await evaluate(`document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight',bubbles:true}))`);
  await settle();
  const after = await evaluate(`document.activeElement?.innerText`);
  assert.notEqual(before, after, "the right arrow picks the next day");
  await evaluate(`document.querySelectorAll('.s-later-day')[0].click()`);
  await settle();
  await evaluate(`document.querySelector('.s-later-field').focus()`);
  const hour = await evaluate(`document.activeElement.value`);
  await evaluate(`document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowUp',bubbles:true}))`);
  await settle();
  const stepped = await evaluate(`document.querySelector('.s-later-field').value`);
  assert.equal(Number(stepped), (Number(hour) + 1) % 24, "the up arrow steps the hour");
  await shot("picker-en-US-focus");
  await evaluate(
    `document.querySelector('.s-later-field').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))`,
  );
  await settle();
  assert(
    await evaluate(`!document.querySelector('.s-later-picker') && !!document.querySelector('.s-later-open')`),
    "Escape closes the picker and keeps New session",
  );
  await evaluate(`sessions.setState({composing:false})`);
  console.log(
    `Scheduled: ${LANGUAGES.length} languages × ${SIZES.length} sizes fit (list, edit, New session, picker, reply); closed island, motion and keyboard passed.`,
  );
}
