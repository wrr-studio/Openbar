// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

// Hovering a Discord banner opens the Discord island, with opening set to
// click too, and a reply is written and sent there (DiscordIsland.tsx).
export async function checkDiscordIsland({ send, evaluate, base }) {
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  await send("Page.navigate", { url: `${base}island.html` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.n-activation')`)) break;
    await wait(100);
  }
  const mouse = (x, y) => send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y });
  const click = async ({ x, y }) => {
    await mouse(x, y);
    for (const type of ["mousePressed", "mouseReleased"])
      await send("Input.dispatchMouseEvent", { type, x, y, button: "left", clickCount: 1 });
  };
  const press = async (key, code, modifiers = 0) => {
    const text = key === "Enter" ? "\r" : undefined;
    await send("Input.dispatchKeyEvent", {
      type: "keyDown",
      key,
      code: key,
      windowsVirtualKeyCode: code,
      modifiers,
      text,
    });
    await send("Input.dispatchKeyEvent", { type: "keyUp", key, code: key, windowsVirtualKeyCode: code, modifiers });
  };
  const center = (selector) =>
    evaluate(`(()=>{const b=document.querySelector(${JSON.stringify(selector)}).getBoundingClientRect();
      return {x:b.left+b.width/2,y:b.top+b.height/2}})()`);
  const until = async (expression, message) => {
    for (let i = 0; i < 40; i++) {
      if (await evaluate(expression)) return;
      await wait(50);
    }
    assert.fail(message);
  };
  const shoot = async (name) => {
    const f = await evaluate(`(()=>{const b=document.querySelector('.island-frame').getBoundingClientRect();
      return {x:b.left,y:b.top,width:b.width,height:b.height}})()`);
    const y = Math.max(0, f.y - 24);
    const shot = await send("Page.captureScreenshot", {
      format: "png",
      clip: {
        x: Math.max(0, f.x - 24),
        y,
        width: f.width + 48,
        height: Math.min(1000, f.y + f.height + 24) - y,
        scale: 2,
      },
    });
    await mkdir(resolve("../build"), { recursive: true });
    await writeFile(resolve(`../build/${name}.png`), Buffer.from(shot.data, "base64"));
  };
  const AWAY = [720, 300];
  const thread = {
    id: 1,
    app: "Discord",
    aumid: "com.squirrel.Discord.Discord",
    time: 1793450000,
    title: '\u2068OpenBarW\u2069 (\u2068"Openbar · openbar-21"\u2069, \u2068general\u2069)',
    body: "The build is done. Do you want me to open the pull request now, or wait for the pictures?",
  };
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.inbox=(await import('/src/notifications/store.ts')).useNotifications;
    window.present=(await import('/src/notifications/presentation.ts')).notificationNotice;
    window.calls={open:[],send:[],keyboard:[]};window.refuse=null;
    const {bridge}=await import('/src/shared/bridge.ts');
    bridge.setFocusable=async(on,take)=>{calls.keyboard.push([on,take])};
    bridge.notifications.open=async a=>{calls.open.push(a);return true};
    bridge.notifications.sendDiscord=async(id,text)=>{await new Promise(r=>setTimeout(r,250));
      if(refuse)throw refuse;calls.send.push([id,text])};
    await document.fonts.ready;
    island.setState(s=>({settings:{...s.settings,opening:'click',hoverDelay:0.1,closeDelay:0.1,position:{x:0.5,y:1}}}));
  })()`);
  const state = () =>
    evaluate(`(()=>{const s=island.getState();
      return {notice:s.notice?.id??null,opened:s.noticeExpanded,page:s.expanded,hold:s.replyHold}})()`);
  const CLOSED = { notice: null, opened: false, page: false, hold: null };
  const OPENED = { notice: "notification:1", opened: true, page: false, hold: null };
  const hover = async (item) => {
    await mouse(...AWAY);
    await evaluate(`(()=>{const it=${JSON.stringify(item)};calls.keyboard=[];
      inbox.getState().receive({access:'allowed',items:[it,{...it,id:99}]});
      island.getState().showNotice(present(it))})()`);
    await until(`!!document.querySelector('.n-notice, .n-tile, .n-notice-column')`, "The banner did not show");
    await wait(300);
    const f = await center(".island-frame");
    await mouse(f.x, f.y);
    await until(`!!document.querySelector('.nt-discord')`, "Hovering did not open the Discord island");
    await wait(500);
  };
  /** Everything in the island lies inside its frame, and the frame inside the screen. */
  const checkFit = async (label) => {
    const problems = await evaluate(`(()=>{const f=document.querySelector('.island-frame').getBoundingClientRect();
      const out=[];
      if(f.left<-1||f.top<-1||f.right>innerWidth+1||f.bottom>innerHeight+1)out.push('frame off the screen');
      for(const s of ['.nt-discord-head','.nt-discord-side','.nt-discord-body','.nt-discord-field','.nt-discord-send','.nt-discord-status']){
        const e=document.querySelector(s);if(!e)continue;const b=e.getBoundingClientRect();
        if(b.left<f.left-1||b.right>f.right+1||b.top<f.top-1||b.bottom>f.bottom+1)out.push(s+' leaves the frame');}
      return out})()`);
    assert.deepEqual(problems, [], label);
  };

  // Opens on hover with opening set to click, and takes no keyboard.
  await hover(thread);
  assert.deepEqual(await state(), OPENED);
  const read = (selector) => evaluate(`document.querySelector(${JSON.stringify(selector)})?.innerText ?? null`);
  assert.equal(await read(".nt-discord-name"), "OpenBarW");
  assert.equal(await read(".nt-discord-place"), "Openbar · openbar-21 · #general");
  assert.equal(await read(".nt-discord-body"), thread.body);
  assert.equal(
    await evaluate(
      `(()=>{const b=document.querySelector('.nt-discord-body');return b.scrollHeight<=b.clientHeight+1})()`,
    ),
    true,
    "The whole message shows",
  );
  assert.deepEqual(await evaluate(`calls.keyboard.filter(([on])=>on)`), [], "Hovering must not take the keyboard");
  assert.equal(await evaluate(`document.querySelector('.nt-discord-send').disabled`), true);
  await checkFit("opened");
  await shoot("discord-island");

  // Leaving closes it and keeps the inbox.
  await mouse(...AWAY);
  await wait(500);
  assert.deepEqual(await state(), CLOSED);
  assert.equal(await evaluate(`inbox.getState().items.length`), 2);

  // A click in the field takes the keyboard, and then the pointer may leave.
  await hover(thread);
  await click(await center(".nt-discord-field textarea"));
  await until(`document.activeElement?.tagName==='TEXTAREA'`, "The field did not get the keyboard");
  assert.deepEqual((await evaluate(`calls.keyboard`)).at(-1), [true, true]);
  const height = () => evaluate(`document.querySelector('.island-frame').getBoundingClientRect().height`);
  const oneLine = await height();
  await send("Input.insertText", { text: "Yes, open it now" });
  await mouse(...AWAY);
  await wait(600);
  assert.deepEqual(await state(), { ...OPENED, hold: "writing" }, "Writing keeps the island open");
  await shoot("discord-island-writing");

  // Shift+Enter adds a line and the island grows with it.
  await press("Enter", 13, 8);
  await send("Input.insertText", { text: "and add the pictures later" });
  await wait(500);
  assert.equal(await evaluate(`document.querySelector('.nt-discord-field textarea').value.split('\\n').length`), 2);
  assert((await height()) >= oneLine + 17, "The island grows with the reply");
  await checkFit("two lines");

  // Enter sends once; the island waits for Discord, then closes.
  await press("Enter", 13);
  await wait(60);
  assert.equal((await state()).hold, "sending");
  await press("Enter", 13);
  await until(`island.getState().notice===null`, "A sent reply closes the island");
  assert.deepEqual(await evaluate(`calls.send`), [[1, "Yes, open it now\nand add the pictures later"]]);
  assert.deepEqual(await state(), CLOSED);

  // A reply Discord does not take stays, with the reason, until a click elsewhere.
  await evaluate(`refuse='draftInDiscord'`);
  await hover(thread);
  await click(await center(".nt-discord-field textarea"));
  await send("Input.insertText", { text: "Second try" });
  await wait(50);
  await click(await center(".nt-discord-send"));
  await until(`!!document.querySelector('.nt-discord-status.is-failed')`, "The reason did not show");
  await mouse(...AWAY);
  await wait(600);
  assert.deepEqual(await state(), { ...OPENED, hold: "writing" });
  assert.equal(await evaluate(`document.querySelector('.nt-discord-field textarea').value`), "Second try");
  assert.equal(
    await evaluate(
      `(()=>{const e=document.querySelector('.nt-discord-status');return e.scrollHeight<=e.clientHeight+1})()`,
    ),
    true,
    "The whole reason shows",
  );
  await checkFit("refused");
  await shoot("discord-island-refused");
  await click({ x: AWAY[0], y: AWAY[1] });
  await wait(200);
  assert.deepEqual(await state(), CLOSED, "A click elsewhere closes it");
  assert.equal(await evaluate(`inbox.getState().replyDrafts[1]`), "Second try", "The draft is kept");
  await evaluate(`(()=>{refuse=null;inbox.setState({replyDrafts:{},replyErrors:{}})})()`);

  // Escape closes, and Open brings Discord up.
  await hover(thread);
  await click(await center(".nt-discord-field textarea"));
  await press("Escape", 27);
  await wait(100);
  assert.deepEqual(await state(), CLOSED);
  await hover(thread);
  await click(await center(".nt-discord-actions .nt-mini:nth-child(2)"));
  await wait(100);
  assert.deepEqual(await evaluate(`calls.open`), ["com.squirrel.Discord.Discord"]);
  assert.deepEqual(await state(), CLOSED);

  // No field where the backend cannot answer.
  await hover({ ...thread, aumid: "com.squirrel.DiscordCanary.DiscordCanary" });
  assert.equal(await evaluate(`!!document.querySelector('.nt-discord-field')`), false);
  await checkFit("without a reply");

  // A long message scrolls inside, on every edge and in both silhouettes.
  const long = {
    ...thread,
    title: `${"Long name ".repeat(9)}(#general, Friends)`,
    body: "A long line of text. ".repeat(60),
  };
  for (const [edge, position] of Object.entries({
    bottom: { x: 0.5, y: 1 },
    top: { x: 0.5, y: 0 },
    left: { x: 0, y: 0.5 },
    right: { x: 1, y: 0.5 },
  }))
    for (const silhouette of ["notch", "capsule"]) {
      await mouse(...AWAY);
      await wait(250);
      await evaluate(`island.setState(s=>({notice:null,noticeExpanded:false,settings:{...s.settings,
        silhouette:${JSON.stringify(silhouette)},position:${JSON.stringify(position)}}}))`);
      await wait(250);
      await hover(long);
      await checkFit(`${edge} ${silhouette}`);
      assert.equal(
        await evaluate(
          `(()=>{const b=document.querySelector('.nt-discord-body');return b.scrollHeight>b.clientHeight})()`,
        ),
        true,
      );
      await shoot(`discord-island-${edge}-${silhouette}`);
    }
  console.log("Discord island passed. Screenshots: build/discord-island*.png");
}
