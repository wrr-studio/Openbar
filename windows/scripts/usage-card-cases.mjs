// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

/** The usage cards' ring, number and marked row follow the limit the closed island shows (#619). */
export async function checkUsageCards({ send, evaluate, base }) {
  const pause = (ms) => new Promise((r) => setTimeout(r, ms));
  const motion = (value) =>
    send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value }] });
  const load = async (query) => {
    await send("Page.navigate", { url: `${base}island.html?${query}` });
    for (let i = 0; ; i++) {
      if (await evaluate(`!!document.querySelector('.ag-usage')`).catch(() => false)) break;
      assert(i < 100, "The AI page did not open");
      await pause(100);
    }
    await evaluate(`(async()=>{
      window.island=(await import('/src/island/store.ts')).useIsland;
      window.agents=(await import('/src/agents/store.ts')).useAgents;
      window.prefs=await import('/src/shared/prefs.ts');
      window.model=await import('/src/agents/model.ts');
      island.setState({pinned:true});
      window.spend=(provider,session,week)=>{
        const s=structuredClone(agents.getState().snapshot);
        const w=s.limits[provider].windows; w[0].usedPercent=session; if(w[1]) w[1].usedPercent=week;
        agents.getState().receive(s);
      };
      window.card=(n)=>{
        const c=document.querySelectorAll('.ag-usage')[n];
        const rows=[...c.querySelectorAll('.ag-u-row')];
        return {number:c.querySelector('.ag-u-share').textContent, spoken:c.querySelector('.ag-u-gauge').getAttribute('aria-label'),
          stroke:c.querySelector('.ag-u-arc')?.getAttribute('stroke'),
          offset:+(getComputedStyle(c.querySelector('.ag-u-arc')??c).strokeDashoffset.replace('px','')),
          marked:rows.findIndex(r=>r.querySelector('.ag-u-key')), rows:rows.length,
          shares:rows.map(r=>r.querySelector('.ag-u-used').textContent),
          cut:rows.flatMap(r=>[...r.querySelectorAll('.ag-u-label')]).concat(c.querySelector('.ag-u-title')).filter(e=>e.scrollWidth>e.clientWidth+1).map(e=>e.textContent)};
      };
      await document.fonts.ready;
    })()`);
  };
  const capture = async (name) => {
    const r = await evaluate(
      `(()=>{const r=document.querySelector('.island-frame').getBoundingClientRect();return {x:r.left,width:r.width,height:r.height}})()`,
    );
    const clip = { x: r.x - 8, y: 0, width: r.width + 16, height: Math.min(r.height, 330) + 8, scale: 1.6 };
    const shot = await send("Page.captureScreenshot", { format: "png", clip });
    await mkdir(resolve("../build"), { recursive: true });
    await writeFile(resolve(`../build/usage-card-${name}.png`), Buffer.from(shot.data, "base64"));
  };
  const set = (settings) => evaluate(`prefs.setPrefs({island:${JSON.stringify(settings)}})`);
  const codex = 1;

  await load("agents&open");
  for (const [name, session, week, settings, number, marked] of [
    ["week-low", 9, 96, {}, "4%", 1],
    ["week-spent", 9, 100, {}, "0%", 1],
    ["session-low", 95, 20, {}, "5%", 0],
    ["used", 9, 96, { agentsLimitDisplay: "used" }, "96%", 1],
    ["chosen-session", 9, 96, { agentsLimitFocus: "session" }, "91%", 0],
    ["chosen-week", 95, 20, { agentsLimitFocus: "weekly" }, "80%", 1],
  ]) {
    await set({ agentsLimitDisplay: "remaining", agentsLimitFocus: "mostUsed", ...settings });
    await evaluate(`spend('codex',${session},${week})`);
    await pause(350);
    const card = await evaluate(`card(${codex})`);
    assert.equal(card.number, number, name);
    assert.equal(card.marked, marked, name);
    assert(card.spoken.includes(number), `${name}: a screen reader hears ${card.spoken}`);
    assert.equal(card.shares.length, 2, name);
    assert(card.shares[marked].includes(number), `${name}: the marked row says ${card.shares[marked]}`);
    const closed = await evaluate(`(()=>{
      const s=island.getState().settings, snap=structuredClone(agents.getState().snapshot);
      delete snap.limits.claude;
      const w=model.restingLimit(snap,s.agentsLimitFocus,Date.now()).window.usedPercent;
      return Math.round(s.agentsLimitDisplay==='used'?w:100-w)+'%';
    })()`);
    assert.equal(closed, number, `${name}: the closed island disagrees`);
    await capture(name);
  }

  // Long names stay whole: the time a limit renews gives up its clock and weekday, a title all but the agent.
  await set({ agentsLimitDisplay: "remaining", agentsLimitFocus: "mostUsed" });
  await evaluate(`spend('codex',9,96)`);
  for (const [language, name] of [
    ["de", "german"],
    ["pl", "polish"],
  ]) {
    await set({ language });
    await pause(500);
    for (const n of [0, 1]) assert.deepEqual((await evaluate(`card(${n})`)).cut, [], `a ${name} name is cut`);
    await capture(name);
  }
  await set({ language: "en-US" });

  // A model's own week, and an agent with a limit in money beside its week.
  await evaluate(`(()=>{const s=structuredClone(agents.getState().snapshot), week=s.limits.claude.windows[1];
    week.usedPercent=30; s.limits.claude.windows[2]={...week,id:'claude.opus',scope:'Opus',usedPercent:90};
    s.limits.grok={...s.limits.codex,provider:'grok',windows:[
      {...week,id:'grok.weekly',usedPercent:40},
      {...week,id:'grok.payg',kind:'other',minutes:null,usedPercent:92,spend:{used:46,limit:50}}]};
    s.seen=['claude','codex','grok']; agents.getState().receive(s);})()`);
  await pause(350);
  const [opus, grok] = [await evaluate(`card(0)`), await evaluate(`card(2)`)];
  assert.deepEqual([opus.number, opus.marked, opus.rows], ["10%", 1, 2], "a model's own week");
  assert(opus.spoken.includes("Opus"), `a screen reader hears ${opus.spoken}`);
  assert.deepEqual([grok.number, grok.marked, grok.rows], ["60%", 0, 2], "Grok's week, not its money");
  await capture("opus");

  // A limit that renews while the page is open hands the ring over without a new reading.
  await evaluate(`(()=>{const s=structuredClone(agents.getState().snapshot);
    s.limits.codex.windows[1].resetsAt=Date.now()+2000; agents.getState().receive(s);})()`);
  await pause(350);
  assert.equal((await evaluate(`card(${codex})`)).number, "4%", "before the week renews");
  for (let i = 0; (await evaluate(`card(${codex})`)).number !== "91%"; i++) {
    assert(i < 180, "the ring keeps a limit that renewed");
    await pause(100);
  }
  assert.equal((await evaluate(`card(${codex})`)).marked, 0, "after the week renewed");
  await evaluate(`(()=>{const s=structuredClone(agents.getState().snapshot);
    s.limits.codex.windows[1].resetsAt=Date.now()+4*864e5; agents.getState().receive(s);})()`);

  // One limit is not marked; without a reading the card keeps its dash.
  await evaluate(`(()=>{const s=structuredClone(agents.getState().snapshot);
    s.limits.codex.windows.splice(0,1); delete s.limits.claude; agents.getState().receive(s);})()`);
  await pause(350);
  const [none, single] = [await evaluate(`card(0)`), await evaluate(`card(1)`)];
  assert.deepEqual([none.number, none.spoken, single.number, single.marked], ["—", null, "4%", -1]);
  await capture("single-and-none");

  await load("agents=accounts&open");
  const work = await evaluate(
    `card([...document.querySelectorAll('.ag-usage')].findIndex(c=>c.querySelector('.ag-u-title').innerText.includes('Work')))`,
  );
  assert.deepEqual([work.number, work.marked], ["18%", 1], "an added account's card");
  await capture("accounts");

  // A plan that arrives after the card opened takes its room from a long title, not from the card's edge.
  const plan = (name) =>
    evaluate(`(()=>{const s=structuredClone(agents.getState().snapshot);
      const a=s.codexAccounts.find(a=>a.name.startsWith('Work')); a.name='Work for the northern region'; a.plan=${JSON.stringify(name)};
      s.codexAccounts=[a]; agents.getState().receive(s);})()`);
  const room = () =>
    evaluate(`(()=>{const c=[...document.querySelectorAll('.ag-usage')].find(c=>c.querySelector('.ag-u-title').innerText.includes('Work'));
      c.style.width='350px'; const h=c.querySelector('.ag-u-header'), a=h.lastElementChild.getBoundingClientRect();
      return {over:a.right-h.getBoundingClientRect().right, chip:!!h.querySelector('.ag-u-plan')?.offsetWidth, fit:h.dataset.fit, title:h.querySelector('.ag-u-title').innerText};})()`);
  await plan(null);
  await room();
  await pause(200);
  await plan("Business");
  await pause(200);
  const late = await room();
  assert(late.chip, "the plan shows on a wide card");
  assert(late.over <= 0.5, `a plan that arrives late is pushed off the card: ${JSON.stringify(late)}`);

  // From one limit to the other: gradual with motion, at once without.
  const travel = async () => {
    await evaluate(`spend('codex',9,20)`);
    await pause(1500);
    return evaluate(`(async()=>{
      const seen=[card(${codex})]; spend('codex',9,96);
      const until=performance.now()+1500;
      while(performance.now()<until){await new Promise(requestAnimationFrame);seen.push(card(${codex}));}
      return seen.map(c=>[parseInt(c.number),c.offset]);
    })()`);
  };
  const largest = (values) => Math.max(...values.slice(1).map((v, i) => Math.abs(v - values[i])));
  await motion("no-preference");
  await load("agents&open");
  const moving = await travel();
  const numbers = moving.map((f) => f[0]);
  assert.deepEqual([numbers[0], numbers.at(-1)], [80, 4]);
  const back = numbers.findIndex((n, i) => i > 0 && n > numbers[i - 1]);
  assert.equal(back, -1, `the number turned back on its way down: ${numbers}`);
  assert(new Set(numbers).size > 8, `the number jumped: ${[...new Set(numbers)]}`);
  assert(new Set(moving.map((f) => Math.round(f[1]))).size > 8, "the ring jumped");
  await motion("reduce");
  await load("agents&open");
  const still = (await travel()).map((f) => f[0]);
  assert.deepEqual([...new Set(still)], [80, 4], "reduced motion still counts");
  console.log(
    `Usage cards: limits, settings, long names, a renewal, accounts and motion passed (largest step ${largest(numbers)}).`,
  );
}
