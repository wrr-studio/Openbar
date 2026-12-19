// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

// The Timer's seconds, clicked and dragged on the real island: the clock's
// seconds turn the ruler to 0…59, its minutes turn it back, and Start counts
// down from both. Screenshots land in build/timer-seconds-*.png.
export async function checkTimerSeconds({ send, evaluate, base }) {
  await send("Page.navigate", { url: `${base}island.html` });
  for (let i = 0; i < 100; i++) {
    if (await evaluate(`!!document.querySelector('.n-activation')`)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`(async()=>{
    window.island=(await import('/src/island/store.ts')).useIsland;
    window.timerStore=await import('/src/timer/store.ts');
    window.prefs=await import('/src/shared/prefs.ts');
    await prefs.setPrefs({island:{opening:'click',timerMode:'timer',timerMinutes:3,timerSeconds:0}});
    await document.fonts.ready;
    island.getState().open('timer');
  })()`);
  const settle = () => evaluate(`new Promise(r=>setTimeout(r,700))`);
  await settle();

  const rect = (selector) =>
    evaluate(`(()=>{const r=document.querySelector(${JSON.stringify(selector)})?.getBoundingClientRect();
      return r&&{x:r.left,y:r.top,width:r.width,height:r.height}})()`);
  const click = async (selector) => {
    const r = await rect(selector);
    assert(r, `${selector} is on the page`);
    const at = { x: r.x + r.width / 2, y: r.y + r.height / 2, button: "left", clickCount: 1 };
    await send("Input.dispatchMouseEvent", { type: "mousePressed", ...at });
    await send("Input.dispatchMouseEvent", { type: "mouseReleased", ...at });
  };
  const drag = async (selector, dx) => {
    const r = await rect(selector);
    const y = r.y + r.height / 2;
    const x = r.x + r.width / 2;
    await send("Input.dispatchMouseEvent", { type: "mousePressed", x, y, button: "left", clickCount: 1 });
    for (let i = 1; i <= 10; i++)
      await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: x + (dx * i) / 10, y, button: "left" });
    await send("Input.dispatchMouseEvent", { type: "mouseReleased", x: x + dx, y, button: "left", clickCount: 1 });
  };
  const shoot = async (name) => {
    const frame = await rect(".island-frame");
    const pad = 16;
    const shot = await send("Page.captureScreenshot", {
      format: "png",
      clip: {
        x: frame.x - pad,
        y: Math.max(0, frame.y - pad),
        width: frame.width + pad * 2,
        height: frame.height + pad * 2,
        scale: 2,
      },
    });
    await mkdir(resolve("../build"), { recursive: true });
    await writeFile(resolve(`../build/timer-seconds-${name}.png`), Buffer.from(shot.data, "base64"));
  };
  const clock = () => evaluate(`document.querySelector('.tm-clock-split')?.getAttribute('aria-label')`);
  const ruler = () =>
    evaluate(
      `(()=>{const r=document.querySelector('.tm-ruler');return [r.ariaValueMin,r.ariaValueMax,r.ariaValueNow].join(' ')})()`,
    );
  const lit = () =>
    evaluate(`[...document.querySelectorAll('.tm-clock-part')].map(b=>b.getAttribute('aria-pressed')).join(' ')`);

  assert.equal(await clock(), "03:00");
  assert.equal(await ruler(), "1 180 3", "The ruler starts on the minutes");
  assert.equal(await lit(), "true false");
  await shoot("1-minutes");

  // The seconds turn the same ruler to 0…59.
  await click(".tm-clock-part:last-child");
  await settle();
  assert.equal(await lit(), "false true");
  assert.equal(await ruler(), "0 59 0", "Choosing the seconds turns the ruler to 0…59");
  // Dragging left raises the value, 14 px a second.
  await drag(".tm-ruler", -14 * 15);
  await settle();
  assert.equal(await ruler(), "0 59 15");
  assert.equal(await clock(), "03:15", "The ruler sets the clock's seconds");
  await shoot("2-seconds");

  // The minutes turn it back, and keep the seconds.
  await click(".tm-clock-part:first-child");
  await settle();
  assert.equal(await ruler(), "1 180 3");
  await drag(".tm-ruler", -14 * 2);
  await settle();
  assert.equal(await clock(), "05:15", "Minutes change, the seconds stay");
  await shoot("3-back-to-minutes");

  // Start counts down from minutes and seconds.
  await click(".tm-start");
  await settle();
  const duration = await evaluate(`timerStore.useTimer.getState().session.duration`);
  assert.equal(duration, 5 * 60 + 15, "Start counts down from 5:15");
  await shoot("4-running");

  // At 180:00 there are no seconds to add: the seconds can't be chosen, and lit ones give the ruler back.
  await evaluate(`timerStore.timer.cancel()`);
  await settle();
  await click(".tm-clock-part:last-child");
  await settle();
  assert.equal(await ruler(), "0 59 15");
  await evaluate(`document.querySelector('.tm-clock-part:last-child').focus()`);
  await evaluate(`prefs.setPrefs({island:{timerMinutes:180}})`);
  await settle();
  assert.equal(await clock(), "3:00:00", "The limit drops the seconds");
  assert.equal(await ruler(), "1 180 180", "The minutes' ruler comes back at the limit");
  assert.equal(await lit(), "true false");
  assert.equal(await evaluate(`document.querySelector('.tm-clock-part:last-child').ariaDisabled`), "true");
  assert.equal(
    await evaluate(`document.activeElement === document.querySelector('.tm-clock-part:last-child')`),
    true,
    "The seconds keep the keyboard focus at the limit",
  );
  await click(".tm-clock-part:last-child");
  await settle();
  assert.equal(await ruler(), "1 180 180", "The seconds can't be chosen at the limit");
  await evaluate(`document.querySelector('.tm-ruler').focus()`);
  await send("Input.dispatchKeyEvent", {
    type: "keyDown",
    key: "ArrowLeft",
    code: "ArrowLeft",
    windowsVirtualKeyCode: 37,
  });
  await send("Input.dispatchKeyEvent", {
    type: "keyUp",
    key: "ArrowLeft",
    code: "ArrowLeft",
    windowsVirtualKeyCode: 37,
  });
  await settle();
  assert.equal(await ruler(), "1 180 179", "Below the limit the ruler stays on the minutes");
  assert.equal(await clock(), "2:59:15", "and the kept seconds count again");
  console.log("Timer seconds: ruler scales, clock parts, start and the limit passed.");
}
