// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

export async function checkSettingsSelect({ send, evaluate, base }) {
  // The names below are the English ones, whatever language this computer speaks.
  const userAgent = await evaluate("navigator.userAgent");
  await send("Emulation.setUserAgentOverride", { userAgent, acceptLanguage: "en-US" });
  await send("Emulation.setDeviceMetricsOverride", { width: 1050, height: 760, deviceScaleFactor: 1, mobile: false });
  await send("Page.navigate", { url: `${base}settings.html#content` });
  for (let attempt = 0; attempt < 100; attempt++) {
    if (await evaluate(`document.querySelectorAll('.st-quick-action [role="combobox"]').length === 5`)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  assert.equal(await evaluate(`document.querySelectorAll('select').length`), 0, "A native popup remains in settings.");
  await evaluate(
    `(() => {const preview=[...document.querySelectorAll('.is-editable [role="combobox"]')], rows=[...document.querySelectorAll('.st-quick-action [role="combobox"]')]; window.menuTriggers=[preview[0],preview[2],rows[0],rows[2]];})()`,
  );
  const frames = () => evaluate(`(async () => {for(let i=0;i<4;i++) await new Promise(requestAnimationFrame)})()`);
  // Every section, then All sections, Settings and Pin.
  const choices = 3 + (await evaluate(`import('/src/island/modules.ts').then((m) => m.MODULES.length)`));
  const open = async (index) => {
    await evaluate(`(() => {const b=menuTriggers[${index}]; b.scrollIntoView({block:'center'}); b.focus();})()`);
    await frames();
    await evaluate(`menuTriggers[${index}].click()`);
    await frames();
    const result = await evaluate(
      `(() => {const m=document.querySelector('[role="listbox"]'), r=m?.getBoundingClientRect(); return {count: document.querySelectorAll('[role="listbox"]').length, options: m?.querySelectorAll('[role="option"]').length, fits: r && r.left>=0 && r.right<=innerWidth && r.top>=0 && r.bottom<=innerHeight, selected: m?.querySelectorAll('[aria-selected="true"]').length};})()`,
    );
    assert.equal(result.count, 1);
    assert.equal(result.options, choices);
    assert.equal(result.selected, 1);
    assert(result.fits, `Menu escapes viewport for trigger ${index}`);
  };
  const key = async (key, code = key) => {
    await send("Input.dispatchKeyEvent", { type: "keyDown", key, code });
    await send("Input.dispatchKeyEvent", { type: "keyUp", key, code });
    await frames();
  };

  // Both preview circles and both settings rows use the same popup.
  for (let index = 0; index < 4; index++) {
    await open(index);
    // Two letters: Weather starts with a W too.
    await key("w", "KeyW");
    await key("a", "KeyA");
    assert.equal(await evaluate(`document.querySelector('.st-select-option.is-active')?.textContent.trim()`), "Watch");
    await key("Enter");
    assert.equal(await evaluate(`document.querySelectorAll('[role="listbox"]').length`), 0);
    assert(
      await evaluate(
        `(async () => {const {useSettings}=await import('/src/settings/state.ts'); const slot=${index % 2}; return useSettings.getState().prefs.island.quickAccess.filter(b=>b.side === (slot===0?'left':'right') && b.action.kind==='module').some(b=>b.action.module==='watch');})()`,
      ),
      "Selection was not saved.",
    );
  }

  await open(2);
  await key("Home");
  await key("ArrowDown");
  assert.equal(await evaluate(`document.querySelector('.st-select-option.is-active')?.textContent.trim()`), "Mixer");
  await key("Escape");
  assert.equal(await evaluate(`document.querySelectorAll('[role="listbox"]').length`), 0);
  assert(await evaluate(`document.activeElement?.getAttribute('role') === 'combobox'`));
  await open(2);
  await key("m", "KeyM");
  assert.equal(await evaluate(`document.querySelector('.st-select-option.is-active')?.textContent.trim()`), "Mixer");
  await key("Tab");
  assert.equal(await evaluate(`document.querySelectorAll('[role="listbox"]').length`), 0);
  await open(2);
  await evaluate(
    `document.querySelector('.st-page-title').dispatchEvent(new PointerEvent('pointerdown',{bubbles:true}))`,
  );
  await frames();
  assert.equal(await evaluate(`document.querySelectorAll('[role="listbox"]').length`), 0);

  // Light theme, smaller viewport, a menu opening upwards, and motion enabled.
  await send("Emulation.setDeviceMetricsOverride", { width: 780, height: 520, deviceScaleFactor: 1.25, mobile: false });
  await send("Emulation.setEmulatedMedia", {
    features: [
      { name: "prefers-color-scheme", value: "light" },
      { name: "prefers-reduced-motion", value: "reduce" },
    ],
  });
  await open(3);
  await key("Escape");
  await send("Emulation.setDeviceMetricsOverride", { width: 1050, height: 760, deviceScaleFactor: 1, mobile: false });
  await send("Emulation.setEmulatedMedia", {
    features: [
      { name: "prefers-color-scheme", value: "dark" },
      { name: "prefers-reduced-motion", value: "no-preference" },
    ],
  });
  await open(2);
  await new Promise((r) => setTimeout(r, 300));
  assert(await evaluate(`!!document.querySelector('[role="listbox"]')`));
  const screenshot = await send("Page.captureScreenshot", { format: "png" });
  await mkdir(resolve("../build"), { recursive: true });
  await writeFile(resolve("../build/settings-select.png"), Buffer.from(screenshot.data, "base64"));
  await key("Escape");
  await new Promise((r) => setTimeout(r, 300));
  assert.equal(
    await evaluate(`document.querySelectorAll('[role="listbox"]').length`),
    0,
    "Exit animation did not remove the menu.",
  );

  await evaluate(`document.querySelector('[title="Behavior"]').click()`);
  await frames();
  await evaluate(`document.querySelector('[role="combobox"]').focus()`);
  await key("ArrowDown");
  await key("End");
  await key("Enter");
  assert.equal(
    await evaluate(
      `(async () => (await import('/src/settings/state.ts')).useSettings.getState().prefs.island.opening)()`,
    ),
    "hiddenUntilHover",
  );
  await checkAgentPagesSelects({ send, evaluate, base, key, frames });
  await checkLinksIntoSettings({ send, evaluate, base });
  console.log(
    "Settings menus passed: preview and row choices, persistence, keyboard, typeahead, outside click, viewport fit, light theme, animated exit, Behavior selector, the Agents pages and the links to them. Screenshot: build/settings-select.png",
  );
}

/** The pages of the sidebar's Agents group with their groups all opened (#615). */
const AGENT_PAGES = ["sessions", "approvals", "phone"];

async function openAgentPage({ send, evaluate, base }, page) {
  await send("Page.navigate", { url: "about:blank" });
  await send("Page.navigate", { url: `${base}settings.html#${page}` });
  for (let attempt = 0; attempt < 100; attempt++) {
    if (await evaluate(`document.querySelectorAll('.st-expander').length > 3`).catch(() => false)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`document.fonts.ready.then(() => true)`);
  // Two rounds: a group's switch may bring rows that weren't there.
  for (let round = 0; round < 2; round++) {
    await evaluate(
      `document.querySelectorAll('.st-expander-toggle[aria-expanded="false"]').forEach((toggle) => toggle.click())`,
    );
    await new Promise((r) => setTimeout(r, 450));
  }
}

/** Each menu of the Agents pages opens inside the window, on the choice that is set, and Escape closes it. */
async function checkAgentPagesSelects({ send, evaluate, base, key, frames }) {
  for (const [width, height] of [
    [860, 620],
    [720, 480],
  ]) {
    await send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });
    for (const page of AGENT_PAGES) {
      await openAgentPage({ send, evaluate, base }, page);
      assert.equal(await evaluate(`document.querySelectorAll('select').length`), 0, `A native popup is on ${page}.`);
      assert(
        await evaluate(
          `(() => {const nav=document.querySelector('.st-nav'); return nav.scrollHeight <= nav.clientHeight;})()`,
        ),
        `Every page shows in the sidebar at ${width}x${height}.`,
      );
      const count = await evaluate(`document.querySelectorAll('[role="combobox"]:not(:disabled)').length`);
      assert(count > 0, `No menu to open on ${page}.`);
      for (let index = 0; index < count; index++) {
        await evaluate(`(() => {
          const trigger = document.querySelectorAll('[role="combobox"]:not(:disabled)')[${index}];
          trigger.scrollIntoView({ block: 'center' });
          trigger.focus();
          trigger.click();
        })()`);
        await frames();
        const menu = await evaluate(`(() => {
          const list = document.querySelector('[role="listbox"]');
          const rect = list?.getBoundingClientRect();
          return {
            name: document.activeElement?.getAttribute('aria-label'),
            open: document.querySelectorAll('[role="listbox"]').length,
            selected: list?.querySelectorAll('[aria-selected="true"]').length,
            fits: !!rect && rect.left >= 0 && rect.right <= innerWidth && rect.top >= 0 && rect.bottom <= innerHeight,
          };
        })()`);
        const where = `${page}, menu ${index + 1} (${menu.name}) at ${width}x${height}`;
        assert.equal(menu.open, 1, `One menu opens: ${where}`);
        assert.equal(menu.selected, 1, `One choice is set: ${where}`);
        assert(menu.fits, `The menu leaves the window: ${where}`);
        await key("Escape");
        for (let i = 0; i < 40 && (await evaluate(`!!document.querySelector('[role="listbox"]')`)); i++)
          await new Promise((r) => setTimeout(r, 25));
        assert.equal(await evaluate(`document.querySelectorAll('[role="listbox"]').length`), 0, `Escape: ${where}`);
      }
    }
  }
}

/** A link from the app opens its group, whole and near the top, on a page just opened and on one already shown (#615). */
async function checkLinksIntoSettings({ send, evaluate, base }) {
  await send("Emulation.setDeviceMetricsOverride", { width: 860, height: 620, deviceScaleFactor: 1, mobile: false });
  await send("Page.navigate", { url: "about:blank" });
  await send("Page.navigate", { url: `${base}settings.html#general` });
  for (let attempt = 0; attempt < 100; attempt++) {
    if (await evaluate(`!!document.querySelector('.st-page-title')`).catch(() => false)) break;
    await new Promise((r) => setTimeout(r, 100));
  }
  await evaluate(`document.fonts.ready.then(() => true)`);
  for (const [page, section] of [
    ["approvals", "rules"],
    ["sessions", "voice"],
    ["sessions", "jetbrains"],
    ["sessions", "placement"],
    ["phone", "discord"],
  ]) {
    // As settings.rs asks for it.
    await evaluate(`(() => {
      window.dispatchEvent(new CustomEvent('openbar:settings-page', { detail: '${page}' }));
      window.__openbarSection = '${section}';
      window.dispatchEvent(new CustomEvent('openbar:settings-section', { detail: '${section}' }));
    })()`);
    const look = () =>
      evaluate(`(() => {
        const main = document.querySelector('.st-main'), view = main.getBoundingClientRect();
        const card = document.querySelector('[data-section="${section}"]'), rect = card?.getBoundingClientRect();
        return {
          page: location.hash,
          open: !!card?.classList.contains('is-open'),
          top: rect ? Math.round(rect.top - view.top) : null,
          whole: !!rect && rect.bottom <= view.bottom,
          end: main.scrollTop + main.clientHeight >= main.scrollHeight - 1,
        };
      })()`);
    // It scrolls there smoothly, once the page has settled.
    let landed, before;
    for (let i = 0; i < 40; i++) {
      await new Promise((r) => setTimeout(r, 120));
      before = landed;
      landed = await look();
      const there = landed.top >= 0 && (landed.top <= 24 || (landed.end && landed.whole));
      if (there && before?.top === landed.top) break;
    }
    const where = `${page}, ${section}: ${JSON.stringify(landed)}`;
    assert.equal(landed.page, `#${page}`, `The link opens its page: ${where}`);
    assert(landed.open, `The link opens its group: ${where}`);
    assert(landed.top >= 0 && (landed.top <= 24 || (landed.end && landed.whole)), `The group is in view: ${where}`);
    assert.equal(before.top, landed.top, `The group stays there: ${where}`);
  }
}

/** Nothing on the Agents pages touches a card's edge, and text outside the rows starts where their titles do. */
export async function checkSessionSettingsSpacing({ send, evaluate, base }) {
  const frames = () => evaluate(`(async () => {for(let i=0;i<4;i++) await new Promise(requestAnimationFrame)})()`);
  // Words are measured where they are drawn, buttons and fields by their frame.
  const measure = `(() => {
    const loose = '.st-subheading, .st-note, .st-row-actions, .st-batch-log-head, .st-session-sounds > .st-card-caption, ' +
      '.st-session-sounds > .st-error, .st-phone-link';
    const frame = (item) => {
      if (item.matches('button, input')) return item.getBoundingClientRect();
      const text = [...item.childNodes].filter((node) => node.nodeType === 3 && node.textContent.trim());
      if (!text.length) return null;
      const range = document.createRange();
      range.setStartBefore(text[0]);
      range.setEndAfter(text[text.length - 1]);
      return range.getBoundingClientRect();
    };
    const shown = (rect) => rect && rect.width > 0 && rect.height > 0;
    const wrong = [], bodies = document.querySelectorAll('.st-expander-body');
    let aligned = 0;
    for (const body of bodies) {
      const card = body.closest('.st-expander'), panel = card.getBoundingClientRect();
      const title = card.querySelector('.st-expander-toggle .st-card-title');
      // Rows start under the title, or nearer the edge where the page is narrow.
      const start = panel.left + 1 + parseFloat(getComputedStyle(body).getPropertyValue('--st-subrow-inset'));
      const label = (item) => title.textContent + ' › ' + (item.textContent.trim() || item.getAttribute('aria-label') || '').slice(0, 40);
      for (const item of body.querySelectorAll('*')) {
        if (item.closest('[aria-hidden="true"], .st-batch-log-list') || item.matches('[type="checkbox"]')) continue;
        const rect = frame(item);
        if (shown(rect) && (rect.left < start - 1 || rect.right > panel.right - 12)) wrong.push('at the edge: ' + label(item));
      }
      for (const group of body.querySelectorAll(loose)) {
        const first = [group, ...group.querySelectorAll('*')].map(frame).find(shown);
        if (!first) continue;
        aligned++;
        if (Math.abs(first.left - start) >= 1.5) wrong.push('starts elsewhere: ' + label(group));
      }
    }
    return { groups: bodies.length, aligned, wrong };
  })()`;
  await mkdir(resolve("../build"), { recursive: true });
  for (const page of AGENT_PAGES) {
    await send("Emulation.setDeviceMetricsOverride", { width: 860, height: 760, deviceScaleFactor: 1, mobile: false });
    await openAgentPage({ send, evaluate, base }, page);
    const languages = await evaluate(`import('/src/i18n/index.ts').then((i18n) => i18n.LANGUAGES)`);
    assert.equal(languages.length, 16);
    // The bot's card as it is set up: its steps, then the code to send.
    for (const step of page === "phone" ? ["setup", "code"] : ["all"]) {
      if (step === "code") {
        await evaluate(`(() => {
          const input = document.querySelector('.st-bot-telegram .st-phone-token');
          Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, '1:stand-in');
          input.dispatchEvent(new Event('input', { bubbles: true }));
        })()`);
        await frames();
        await evaluate(`document.querySelector('.st-bot-telegram .st-button.is-accent').click()`);
        await frames();
        assert(await evaluate(`!!document.querySelector('.st-bot-telegram .st-phone-link')`), "The code doesn't show.");
      }
      for (const width of [720, 780, 860]) {
        await send("Emulation.setDeviceMetricsOverride", { width, height: 760, deviceScaleFactor: 1, mobile: false });
        await frames();
        const layout = await evaluate(measure);
        assert(layout.groups > 2 && layout.aligned > 0, `Nothing was measured on ${page}.`);
        assert.deepEqual(layout.wrong, [], `Out of line on ${page} (${step}) at ${width}px`);
      }
      // The longest words, in the narrowest window. Switching doesn't fold what is open.
      await send("Emulation.setDeviceMetricsOverride", {
        width: 720,
        height: 760,
        deviceScaleFactor: 1,
        mobile: false,
      });
      for (const { value } of languages) {
        await evaluate(`import('/src/i18n/index.ts').then((i18n) => i18n.applyLanguage('${value}'))`);
        await frames();
        const layout = await evaluate(measure);
        assert(layout.groups > 2, `Nothing was measured on ${page} in ${value}.`);
        assert.deepEqual(layout.wrong, [], `Out of line on ${page} (${step}) in ${value}`);
        assert(
          await evaluate(
            `(() => {const main=document.querySelector('.st-main'); return main.scrollWidth <= main.clientWidth;})()`,
          ),
          `${page} (${step}) is wider than its window in ${value}.`,
        );
      }
      await evaluate(`import('/src/i18n/index.ts').then((i18n) => i18n.applyLanguage('en-US'))`);
      await send("Emulation.setDeviceMetricsOverride", {
        width: 860,
        height: 760,
        deviceScaleFactor: 1,
        mobile: false,
      });
      await frames();
    }
    const screenshot = await send("Page.captureScreenshot", { format: "png" });
    await writeFile(resolve(`../build/settings-${page}-spacing.png`), Buffer.from(screenshot.data, "base64"));
  }
  console.log("Agents pages spacing passed. Screenshots: build/settings-{sessions,approvals,phone}-spacing.png");
}
