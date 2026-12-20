// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

// Open on a Notifications page card opens the sender's app, and says so when
// Windows cannot open it instead of doing nothing (NotificationsPage.tsx).
export async function checkNotificationOpen({ send, evaluate, base }) {
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  await send("Page.navigate", { url: `${base}island.html` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.n-activation')`)) break;
    await wait(100);
  }
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.inbox=(await import('/src/notifications/store.ts')).useNotifications;
    window.opens=[];window.opened=true;
    const {bridge}=await import('/src/shared/bridge.ts');
    bridge.notifications.open=async a=>{opens.push(a);return opened};
    await document.fonts.ready;
    inbox.getState().receive({access:'allowed',items:[
      {id:1,app:'Slack',aumid:'com.squirrel.slack.slack',time:1793450000,title:'Bartek',body:'Lunch?'}]});
    island.getState().open('notifications');
  })()`);
  for (let i = 0; i < 50; i++) {
    if (await evaluate(`!!document.querySelector('.nt-card')`)) break;
    await wait(100);
  }
  const clickOpen = () =>
    evaluate(`(()=>{const b=[...document.querySelectorAll('.nt-card .nt-mini')]
      .find(b=>b.querySelector('svg.lucide-app-window'));b.click();return !!b})()`);
  const message = () => evaluate(`document.querySelector('.nt-open-failed')?.textContent ?? null`);

  assert(await clickOpen(), "the card has Open");
  await wait(200);
  assert.deepEqual(await evaluate("opens"), ["com.squirrel.slack.slack"]);
  assert.equal(await message(), null, "an opened app shows no message");

  await evaluate("opened=false");
  await clickOpen();
  await wait(200);
  assert.match(await message(), /no longer accept/, "a failed Open says so");
  const frame = await evaluate(`(()=>{const b=document.querySelector('.island-frame').getBoundingClientRect();
    return {left:b.left,width:b.width,bottom:b.bottom}})()`);
  const shot = await send("Page.captureScreenshot", {
    format: "png",
    clip: { x: frame.left - 20, y: 0, width: frame.width + 40, height: frame.bottom + 20, scale: 2 },
  });
  await mkdir(resolve("../build"), { recursive: true });
  await writeFile(resolve("../build/notification-open-failed.png"), Buffer.from(shot.data, "base64"));

  await evaluate("opened=true");
  await clickOpen();
  await wait(200);
  assert.equal(await message(), null, "a later Open that works clears the message");
  console.log("Notification Open: opens the app and says when it cannot");
}
