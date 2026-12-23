import { initializeLocalization } from "../i18n/start";
import "@fontsource-variable/inter";
import React from "react";
import ReactDOM from "react-dom/client";
import { DevDesktop } from "./DevDesktop";
import { Island } from "./Island";
import "./pages";
import { inTauri } from "../shared/bridge";
import { ClawdPreview } from "../sessions/clawd/ClawdPreview";
import "./island.css";
import "./scroll-fade.css";
import "../shared/controls.css";
import "../shared/ui/ui.css";

const dev = inTauri ? null : new URLSearchParams(location.search);
if (dev?.has("screenshot-preview")) {
  void import("./store").then(({ useIsland }) => useIsland.getState().showCapturePreview("demo"));
}

// ?sessions&team[=work|ask|pane|fail|notasks|done|shutdown|play] shows a sample agent team (#311).
const teamDemo = inTauri ? null : new URLSearchParams(location.search).get("team");
if (teamDemo !== null) {
  void Promise.all([import("../sessions/team/demo"), import("../sessions/store")]).then(([demo, store]) => {
    if (teamDemo === "play") {
      let i = 0;
      const step = () => store.useSessions.getState().receive(demo.demoTeamSnapshot(demo.PLAY[i++ % demo.PLAY.length]));
      step();
      setInterval(step, 2400);
    } else {
      store.useSessions.getState().receive(demo.demoTeamSnapshot((teamDemo || "work") as never));
    }
  });
}

// Designing in a plain browser: ?sessions fills the Sessions section with samples.
if (!inTauri && teamDemo === null && new URLSearchParams(location.search).has("sessions")) {
  void Promise.all([import("../sessions/demo"), import("../sessions/store")]).then(([demo, store]) => {
    const snapshot = demo.demoSnapshot();
    // Recent's samples sit beside two calm running sessions, so the designs compare on their own.
    if (new URLSearchParams(location.search).has("recent")) {
      snapshot.sessions = snapshot.sessions
        .filter((s) => s.phase === "generating" || s.phase === "runningTool" || s.phase === "idle")
        .slice(0, 2);
      snapshot.canStart = true;
    }
    // ?sessions&only[=gemini] opens a request only its own agent answers, or Gemini CLI's (#417).
    const only = new URLSearchParams(location.search).get("only");
    if (only !== null) snapshot.sessions = [...demo.demoOnly(), ...snapshot.sessions];
    store.useSessions.getState().receive(snapshot);
    if (only !== null) {
      void import("./store").then(({ useIsland }) =>
        setTimeout(() => {
          useIsland.getState().open("sessions");
          store.useSessions.getState().focus(only === "gemini" ? "o2" : "o1");
        }, 500),
      );
    }
  });
}

// ?sessions&external shows notices and questions from scripts (#410).
if (!inTauri && new URLSearchParams(location.search).has("external")) {
  void Promise.all([import("../sessions/demo"), import("../sessions/external"), import("./store")]).then(
    ([demo, external, island]) => {
      external.useExternal.getState().receive(demo.demoExternal());
      setTimeout(
        () => island.useIsland.setState({ expanded: true, selected: "sessions", showingSections: false, notice: null }),
        400,
      );
    },
  );
}

// ?sessions&recent[=a|b|c] fills Recent with ended samples (#332).
if (!inTauri && new URLSearchParams(location.search).has("recent")) {
  void Promise.all([import("../sessions/recentDemo"), import("../sessions/recentStore")]).then(([demo, store]) => {
    store.useRecent.getState().receive(demo.demoRecent());
  });
  void import("./store").then(({ useIsland }) => setTimeout(() => useIsland.getState().open("sessions"), 500));
}

// ?sessions&handoff opens on the finished sample's page, where the handoff shows (#404).
if (!inTauri && new URLSearchParams(location.search).has("handoff")) {
  void Promise.all([import("../sessions/store"), import("./store")]).then(([store, island]) => {
    setTimeout(() => {
      island.useIsland.getState().open("sessions");
      store.useSessions.getState().focus("d4");
      // &tree leaves the page where it opens, as the app does.
      if (!new URLSearchParams(location.search).has("tree"))
        setTimeout(() => document.querySelector(".s-handoff")?.scrollIntoView({ block: "start" }), 700);
    }, 500);
  });
}

// &finish puts a sample checkout behind the strip under it (#618).
if (!inTauri && new URLSearchParams(location.search).has("finish")) {
  const query = new URLSearchParams(location.search);
  void Promise.all([import("../sessions/finishDemo"), import("../sessions/demo")]).then(([finish, demo]) => {
    const sample = demo.demoSnapshot().sessions.find((session) => session.id === "d4");
    finish.startFinishDemo(query.get("finish") ?? "", Number(query.get("slow") ?? 900), sample?.handoff?.diffs ?? []);
  });
}

// ?sessions&away opens the "while you were away" card on the samples (#215).
if (!inTauri && new URLSearchParams(location.search).has("away")) {
  void Promise.all([import("../sessions/demo"), import("../sessions/progress/AwayCard")]).then(([demo, card]) => {
    setTimeout(() => card.presentAway(demo.demoAwayLines(), Date.now() / 1000 - 47 * 60), 600);
  });
}

if (!inTauri && new URLSearchParams(location.search).has("music")) {
  void Promise.all([import("../music/demo"), import("../music/store")]).then(([demo, store]) => {
    store.useMusic.getState().receive(demo.demoNowPlaying());
  });
}

// ?timer=running|paused|done|pomodoro|stopwatch starts a sample session.
if (!inTauri && new URLSearchParams(location.search).has("timer")) {
  void import("../timer/demo").then((demo) => demo.startDemo(new URLSearchParams(location.search).get("timer") ?? ""));
}

// ?system streams sample readings into the System section, one every 2 s,
// and plays a speed test through its phases (?system=fail ends it failed).
if (!inTauri && new URLSearchParams(location.search).has("system")) {
  void Promise.all([import("../system/demo"), import("../system/store")]).then(([demo, store]) => {
    let seq = 0;
    for (; seq < 60; seq++) store.useSystem.getState().receive(demo.demoSnapshot(seq + 1));
    setInterval(() => store.useSystem.getState().receive(demo.demoSnapshot(++seq)), 2000);
    const fail = new URLSearchParams(location.search).get("system") === "fail";
    store.useSystem.setState({
      startSpeedTest: () => demo.playSpeedTest((s) => store.useSystem.getState().receiveSpeedTest(s), fail),
    });
  });
}

if (!inTauri && new URLSearchParams(location.search).has("calendar")) {
  const access = new URLSearchParams(location.search).get("calendar") || "allowed";
  void Promise.all([import("../calendar/demo"), import("../calendar/store"), import("../shared/prefs")]).then(
    ([demo, store, prefs]) => {
      store.receive(demo.demoCalendar(access as "allowed"));
      void prefs.setPrefs({ island: { calendarCountdown: true } });
    },
  );
}

// ?controls fills Controls and the Mixer with sample audio.
if (!inTauri && new URLSearchParams(location.search).has("controls")) {
  void import("../controls/demo").then((demo) => demo.fillDemo());
}

if (!inTauri && new URLSearchParams(location.search).has("tools")) {
  void import("../tools/demo").then((demo) => demo.startToolsDemo(new URLSearchParams(location.search).get("tools")));
}

if (!inTauri && new URLSearchParams(location.search).has("clipboard")) {
  void Promise.all([import("../clipboard/demo"), import("../clipboard/store")]).then(([demo, store]) => {
    store.useClipboard.getState().receive(demo.demoHistory());
  });
}

if (!inTauri && new URLSearchParams(location.search).has("files")) {
  void Promise.all([import("../files/demo"), import("../files/store")]).then(([demo, store]) => {
    store.useFiles.getState().receive(demo.demoShelf());
  });
}

// ?agents shows sample usage; ?agents=accounts adds cards for added Codex homes; &open starts on the page.
if (!inTauri && new URLSearchParams(location.search).has("agents")) {
  const accounts = new URLSearchParams(location.search).get("agents") === "accounts";
  void Promise.all([import("../agents/demo"), import("../agents/store"), import("./store")]).then(
    ([demo, store, island]) => {
      store.useAgents.getState().receive(demo.demoSnapshot(Date.now(), accounts));
      if (new URLSearchParams(location.search).has("open")) island.useIsland.getState().open("agents");
      // Recordings open and close the page again from the console.
      Object.assign(window, { openbarIsland: island.useIsland });
    },
  );
}

// ?watch=image|reading|hidden|denied|done|setup shows a sample watched area.
if (!inTauri && new URLSearchParams(location.search).has("watch")) {
  void import("../watch/demo").then((demo) => demo.startWatchDemo(new URLSearchParams(location.search).get("watch")));
}

// ?rss shows sample feeds; ?rss=empty or ?rss=loading; &open starts on the page.
if (!inTauri && new URLSearchParams(location.search).has("rss")) {
  void import("../rss/demo").then((demo) => demo.startRSSDemo(new URLSearchParams(location.search).get("rss")));
}

// ?mascot switches the companion on, out of the island; ?mascot=knit (or gummy, clay) in another material.
if (!inTauri && new URLSearchParams(location.search).has("mascot")) {
  const asked = new URLSearchParams(location.search).get("mascot");
  void import("../mascot/model").then(({ MASCOT_TEXTURES }) =>
    import("../shared/prefs").then((prefs) =>
      prefs.setPrefs({
        island: {
          mascotEnabled: true,
          mascotHidesWhenIdle: false,
          mascotTexture: MASCOT_TEXTURES.find((texture) => texture === asked) ?? "plush",
          idleContent: "none",
        },
      }),
    ),
  );
}

void initializeLocalization().then(() => {
  ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(
    <React.StrictMode>
      {dev?.has("clawd") ? (
        <ClawdPreview />
      ) : (
        <>
          {dev?.has("desktop") ? <DevDesktop /> : null}
          <Island />
        </>
      )}
    </React.StrictMode>,
  );
});
