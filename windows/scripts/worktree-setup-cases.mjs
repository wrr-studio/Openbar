// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors
// A session that gets its own copy because another agent uses the folder
// (#686), and what that copy gets before the session starts (#639): the line,
// the copied files and the setup command on New session's options, and a setup
// that runs, one that failed and one with a file missing on their rows. Each
// fits every island size and the side edge, in English and in the longest
// languages; the folder is shared and not, a file is added and taken away and
// a command picked as a person would.
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const SIZES = [
  { key: "compact", settings: { layout: "compact" } },
  { key: "spacious", settings: { layout: "spacious" } },
  { key: "small", settings: { layout: "custom", customWidth: 360, customHeight: 300 } },
  { key: "wide", settings: { layout: "custom", customWidth: 600, customHeight: 420 } },
  { key: "side", settings: { layout: "custom", customWidth: 440, customHeight: 420 }, position: { x: 0, y: 0.4 } },
];
const LANGUAGES = ["en-US", "de", "ru"];

export async function checkWorktreeSetup({ send, evaluate, base }) {
  await send("Page.navigate", { url: `${base}island.html?sessions` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.s-strip, .n-activation')`).catch(() => false)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.sessions=(await import('/src/sessions/store.ts')).useSessions;
    window.i18n=await import('/src/i18n/index.ts');
    window.prefs=await import('/src/shared/prefs.ts');
    const {bridge}=await import('/src/shared/bridge.ts');
    bridge.sessions.recentFolders=async()=>[{path:'/code/shop',name:'shop'}];
    window.user686='codex';
    bridge.sessions.folderUse=async()=>({repository:true,...(user686?{agent:user686}:{})});
    window.started686=[];
    bridge.sessions.start=async(...args)=>{started686.push(args[6]);return 'unavailable'};
    // A service in small: it keeps what is saved and matches by name.
    const there=['.env','.env.local','config/dev.local.json','config/ci.local.json'];
    const brings=(p)=>p==='config/*.local.json'?there.slice(2):there.filter(f=>f===p);
    window.kept639={copy:['config/*.local.json'],command:''};
    const answer=()=>({root:'/code/shop',shared:['.env'],copy:kept639.copy,
      suggested:['.env.local'].filter(p=>!kept639.copy.includes(p)),
      files:[...new Set(['.env',...kept639.copy].flatMap(brings))],command:kept639.command,
      commands:[{command:'npm ci && npm run db:migrate',source:'orca.yaml'},{command:'npm ci',source:'package-lock.json'}],
      claudeHook:false});
    bridge.sessions.worktreeSetup=async()=>answer();
    bridge.sessions.worktreeSetupSave=async(root,copy,command)=>{kept639={copy,command:command.trim()};return answer()};
    window.asked639=[];
    for(const name of ['scheduleCancel','scheduleStartNow','scheduleSetUpAgain'])
      bridge.sessions[name]=async(id)=>{asked639.push(name+' '+id);return null};
    const demo=(await import('/src/sessions/demo.ts')).demoSnapshot();
    const now=Date.now()/1000;
    const request=(agent,prompt)=>({folder:'/code/shop',configHome:null,prompt,background:true,agent,
      model:null,effort:null,sameFolder:false,safeCommands:[]});
    const setup=(over)=>({worktree:'/code/shop/.openbar/worktrees/fix',name:'fix',command:'npm ci && npm run db:migrate',
      copied:['.env','config/ci.local.json','config/dev.local.json'],copiedCount:3,missed:[],began:now-42,output:'',code:null,...over});
    const row=(id,agent,project,prompt,state,over,reason)=>({id,at:now-42,limitReset:false,request:request(agent,prompt),
      project,created:now-42,state,reason,setup:setup(over)});
    window.rows639={
      running:row('a','claude','shop','Fix the checkout total when a coupon is removed','settingUp',
        {output:'added 412 packages in 21s\\n\\n> shop@2.4.0 db:migrate\\n> prisma migrate dev\\n\\nApplying migration 20261204_coupons'}),
      failed:row('b','codex','shop','Add retries to the payment webhook','setupFailed',
        {code:1,output:'npm error code ERESOLVE\\nnpm error ERESOLVE could not resolve\\nnpm error\\nnpm error While resolving: @shop/web@2.4.0\\nnpm error Found: react@19.2.0\\nnpm error\\nnpm error Could not resolve dependency:\\nnpm error peer react@\\"^18\\" from react-dnd@16.0.1'}),
      missed:row('c','codex','customer-analytics-dashboard-with-a-long-name','','setupFailed',
        {copiedCount:1,copied:['.env'],missed:['certs/dev.pem'],command:''},'copy'),
    };
    window.show639=(names)=>sessions.setState({snapshot:{...demo,canStart:true,canStartCodex:true,backgroundAvailable:true,
      scheduled:names.map(n=>rows639[n]),queued:[]}});
    await document.fonts.ready;
  })()`);
  const pause = (ms = 250) => new Promise((r) => setTimeout(r, ms));
  await mkdir(resolve("../build/worktree-setup"), { recursive: true });
  const shot = async (name) => {
    const image = await send("Page.captureScreenshot", { format: "png" });
    await writeFile(resolve(`../build/worktree-setup/${name}.png`), Buffer.from(image.data, "base64"));
  };
  const expectFit = async (where, within, selector, least) => {
    const seen = await evaluate(`(()=>{
      const box=document.querySelector(${JSON.stringify(within)});
      if(!box)return {count:0,bad:['no '+${JSON.stringify(within)}]};
      const b=box.getBoundingClientRect(),found=[...document.querySelectorAll(${JSON.stringify(selector)})];
      return {count:found.length,bad:found.flatMap(e=>{
        const r=e.getBoundingClientRect(),name=e.className||e.tagName;
        return r.left<b.left-1||r.right>b.right+1?[name+' '+Math.round(r.left)+'..'+Math.round(r.right)+' in '+Math.round(b.left)+'..'+Math.round(b.right)]
          :e.scrollWidth-e.clientWidth>1&&getComputedStyle(e).overflowX==='visible'?[name+' spills '+(e.scrollWidth-e.clientWidth)]:[];
      })};
    })()`);
    assert.deepEqual(seen.bad, [], `${where}: ${selector} stays inside ${within}`);
    assert(seen.count >= least, `${where}: ${selector} shows (${seen.count})`);
  };
  const press = (selector, text) =>
    evaluate(`(()=>{const e=[...document.querySelectorAll(${JSON.stringify(selector)})]
      .find(e=>e.textContent.includes(${JSON.stringify(text)})||(e.getAttribute('aria-label')??'').includes(${JSON.stringify(text)}));
      if(!e)return false;e.click();return true})()`);

  for (const language of LANGUAGES) {
    await evaluate(`i18n.applyLanguage(${JSON.stringify(language)})`);
    for (const size of SIZES) {
      const where = `${language} ${size.key}`;
      await evaluate(`(async()=>{
        await prefs.setPrefs({island:{position:${JSON.stringify(size.position ?? { x: 0.5, y: 0 })}}});
        island.setState(s=>({expanded:true,pinned:true,selected:'sessions',notice:null,showingSections:false,
          sessionsEnlarged:false,settings:{...s.settings,...${JSON.stringify(size.settings)}}}));
        kept639={copy:['config/*.local.json'],command:''};
        show639(['running','failed','missed']);
        sessions.setState({focused:null,composing:false});
      })()`);
      await pause(400);
      await expectFit(`${where} rows`, ".s-list", ".s-later-card, .s-setup-log, .s-setup-answers, .s-later-pill", 11);
      await shot(`rows-${language}-${size.key}`);

      await evaluate(`sessions.setState({composing:true})`);
      await pause(300);
      await evaluate(`document.querySelectorAll('.s-step')[2].click()`);
      await pause(400);
      await expectFit(`${where} in use`, ".s-new-options", ".s-apart, .s-apart-text, .s-apart button", 4);
      await shot(`in-use-${language}-${size.key}`);
      await evaluate(`document.querySelector('.s-apart-settings').click()`);
      await pause(500);
      await expectFit(
        `${where} options`,
        ".s-new-options",
        ".s-setup-card, .s-setup-card .s-safe-chip, .s-setup-field",
        8,
      );
      await shot(`options-${language}-${size.key}`);
    }
  }

  // The folder is shared for this start alone, and given back.
  await evaluate(`i18n.applyLanguage('en-US')`);
  await evaluate(`(async()=>{await prefs.setPrefs({island:{position:{x:0.5,y:0}}});
    island.setState(s=>({settings:{...s.settings,layout:'spacious'}}))})()`);
  await pause(500);
  await evaluate(`document.querySelectorAll('.s-step')[2].click()`);
  await pause(400);
  const line = () => evaluate(`document.querySelector('.s-apart-text')?.textContent ?? null`);
  const cards = () => evaluate(`document.querySelectorAll('.s-setup-card').length`);
  const startNow = async () => {
    await evaluate(`document.querySelector('.s-new-start').click()`);
    await pause(100);
  };
  assert.equal(await line(), "Codex uses this folder, so this session gets a copy.");
  assert.equal(await cards(), 0, "a tap away");
  assert(await press(".s-apart button", "Setup command"));
  await pause(500);
  assert.equal(await cards(), 2);
  assert(await press(".s-apart button", "Share folder"));
  await pause(600);
  assert.equal(await line(), "This session shares the folder with Codex.");
  assert.equal(await cards(), 0, "nothing to set up in a shared folder");
  await shot("options-shared");
  assert(await press(".s-apart button", "Use a copy"));
  await pause(600);
  assert.equal(await cards(), 2);
  await evaluate(`document.querySelectorAll('.s-step')[3].click()`);
  await pause(400);
  assert(await evaluate(`document.querySelector('.s-recipe').textContent.includes('Own copy')`));
  await shot("prompt-copy");
  await evaluate(`(()=>{const e=document.querySelector('.s-step-prompt');
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(e,'Fix the coupon');
    e.dispatchEvent(new Event('input',{bubbles:true}))})()`);
  await startNow();
  assert.deepEqual(await evaluate(`started686`), [false]);
  // The other agent is done meanwhile: the line goes by itself, and nothing is left to pick.
  await evaluate(`document.querySelectorAll('.s-step')[2].click()`);
  await pause(400);
  await evaluate(`(()=>{user686=null;const s=sessions.getState().snapshot;
    sessions.setState({snapshot:{...s,sessions:s.sessions.map(x=>({...x,phase:'idle'}))}})})()`);
  await pause(600);
  assert.equal(await line(), null);
  assert.equal(await cards(), 0);
  await shot("options-free");
  await evaluate(`(()=>{user686='codex';const s=sessions.getState().snapshot;
    sessions.setState({snapshot:{...s,sessions:s.sessions.map(x=>({...x,phase:'generating'}))}})})()`);
  await pause(600);
  assert(await press(".s-apart button", "Setup command"));
  await pause(500);
  assert.equal(await cards(), 2);

  // As a person would: add what is offered, type a file, take one away, pick a command.
  const files = () => evaluate(`document.querySelector('.s-setup-note').textContent`);
  assert.equal(await files(), ".env, config/dev.local.json, config/ci.local.json");
  assert(await press(".s-setup-card .is-offer", ".env.local"));
  await pause();
  assert.equal(await files(), ".env, config/dev.local.json, config/ci.local.json +1");
  assert(await press(".s-setup-card .is-custom", "config/"));
  await pause();
  assert.equal(await files(), ".env, .env.local");
  const type = async (text) => {
    await press(".s-setup-card .s-safe-add", "Add a file");
    await pause(100);
    await send("Input.insertText", { text });
    for (const type of ["keyDown", "keyUp"])
      await send("Input.dispatchKeyEvent", { type, key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 });
    await pause();
  };
  await type("../outside");
  assert.equal(await files(), "Use a path or pattern inside the repository.");
  await evaluate(`document.activeElement.select()`);
  await send("Input.insertText", { text: "" });
  for (const type of ["keyDown", "keyUp"])
    await send("Input.dispatchKeyEvent", { type, key: "Escape", code: "Escape", windowsVirtualKeyCode: 27 });
  await pause();
  assert(await evaluate(`sessions.getState().composing`), "Escape closes the field, not the page");
  assert(await press(".s-setup-card .is-offer", "npm ci"));
  await pause();
  assert.equal(await evaluate(`kept639.command`), "npm ci && npm run db:migrate");
  assert.deepEqual(await evaluate(`kept639.copy`), [".env.local"]);

  // The failed row's answers.
  await evaluate(`sessions.setState({composing:false});show639(['failed'])`);
  await pause(400);
  assert.equal(await evaluate(`document.querySelector('.s-later-title').textContent`), "Setting up");
  for (const text of ["Try again", "Start anyway", "Cancel"]) {
    assert(await press(".s-setup-answers button", text), text);
    await pause(100);
  }
  assert.deepEqual(await evaluate(`asked639`), ["scheduleSetUpAgain b", "scheduleStartNow b", "scheduleCancel b"]);
  console.log("A session's own copy and its setup fit and answer in every size and language.");
}
