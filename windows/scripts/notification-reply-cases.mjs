// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";

// Reply on the Notifications page's last card brings the whole field into the
// list, with and without reduced motion (NotificationsPage.tsx, followReply).
export async function checkNotificationReply({ send, evaluate, base }) {
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  for (const motion of ["no-preference", "reduce"]) {
    await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: motion }] });
    await send("Page.navigate", { url: `${base}island.html` });
    for (let i = 0; i < 100; i++) {
      if (await evaluate(`!!document.querySelector('.n-activation')`)) break;
      await wait(100);
    }
    await evaluate(`(async()=>{
      window.island=(await import('/src/island/store.ts')).useIsland;
      window.inbox=(await import('/src/notifications/store.ts')).useNotifications;
      const {bridge}=await import('/src/shared/bridge.ts');
      bridge.setFocusable=async()=>{};
      await document.fonts.ready;
      const items=[...Array(8)].map((_,k)=>({id:k+1,app:'Discord',aumid:'com.squirrel.Discord.Discord',
        time:1793450000+k,title:'Alicja (#general, Friends) '+k,body:'A message long enough to wrap onto a second line here'}));
      inbox.getState().receive({access:'allowed',items});
      island.getState().open('notifications');
    })()`);
    for (let i = 0; i < 50; i++) {
      if ((await evaluate(`document.querySelectorAll('.nt-card').length`)) === 8) break;
      await wait(100);
    }
    await evaluate(`(()=>{const cards=document.querySelectorAll('.nt-card');const last=cards[cards.length-1];
      last.scrollIntoView({block:'end'});
      [...last.querySelectorAll('button')].find(b=>b.querySelector('svg.lucide-reply')).click()})()`);
    await wait(900);
    const hidden = await evaluate(`(()=>{const reply=document.querySelector('.nt-reply');let list=reply.parentElement;
      while(list&&!(/auto|scroll/.test(getComputedStyle(list).overflowY)&&list.scrollHeight>list.clientHeight))list=list.parentElement;
      return reply.getBoundingClientRect().bottom-list.getBoundingClientRect().bottom})()`);
    assert(hidden <= 1, `${motion}: the reply field is ${hidden}px below the list`);
    assert.equal(await evaluate(`document.activeElement?.tagName`), "TEXTAREA", `${motion}: the field has focus`);
  }
  console.log("Notification reply field: in view with and without reduced motion");
}
