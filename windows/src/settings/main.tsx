// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import { useLocale, t } from "../i18n";

import { initializeLocalization } from "../i18n/start";

// The settings window: Windows 11's Settings layout, with the agents' pages
// (Sessions, Approvals, Phone, Hooks; #615) and the Mac's island tabs
// (Layout, Content, Activity, Behavior) as groups beside General.

import "@fontsource-variable/inter";
import {
  Activity,
  Info,
  Link2,
  LayoutTemplate,
  type LucideIcon,
  Settings2,
  ShieldCheck,
  SlidersHorizontal,
  Smartphone,
  Smile,
  Snowflake,
  SquareTerminal,
  Wand2,
} from "lucide-react";
import React, { useEffect, useRef, useState } from "react";
import ReactDOM from "react-dom/client";
import { PageEnter, SlidingHighlight, SPRING_TAB } from "../shared/ui/motionKit";
import { AboutSettings } from "./AboutSettings";
import { ActivitySettings } from "./ActivitySettings";
import { ApprovalsSettings } from "./ApprovalsSettings";
import { BehaviorSettings } from "./BehaviorSettings";
import { ContentSettings } from "./ContentSettings";
import { FestiveSettings } from "./FestiveSettings";
import { GeneralSettings } from "./GeneralSettings";
import { HooksSettings } from "./HooksSettings";
import { LayoutSettings } from "./LayoutSettings";
import { MascotSettings } from "./MascotSettings";
import { OPEN_PAGE_EVENT, revealSearchResult } from "./navigation";
import { PhoneSettings } from "./PhoneSettings";
import { SessionsSettings } from "./SessionsSettings";
import { SettingsSearch } from "./SettingsSearch";
import type { SettingsPageId, SettingsResult } from "./search";
import { startSettings, useSettings } from "./state";
import { SantaHat } from "../festive/SantaHat";
import { followFestivePrefs } from "../festive/store";
import { festiveStrings } from "../festive/strings";
import { inTauri } from "../shared/bridge";
import { loadDoNotTrack } from "../shared/doNotTrack";
import { T } from "./strings";
import "./settings.css";
import "../shared/controls.css";

type PageId = SettingsPageId;

/** The sidebar's headings: pages of one group sit together under it. */
const GROUPS = {
  agents: () => t("windows.settings.agentPages.agents"),
  island: () => T.nav.island,
};

const PAGES: {
  id: PageId;
  icon: LucideIcon;
  label: string;
  Page: () => React.JSX.Element;
  group?: keyof typeof GROUPS;
}[] = [
  {
    id: "general",
    icon: Settings2,
    get label() {
      return T.nav.general;
    },
    Page: GeneralSettings,
  },
  {
    id: "about",
    icon: Info,
    get label() {
      return t("s.tabAbout");
    },
    Page: AboutSettings,
  },
  {
    id: "sessions",
    icon: SquareTerminal,
    get label() {
      return t("module.sessions");
    },
    Page: SessionsSettings,
    group: "agents",
  },
  {
    id: "approvals",
    icon: ShieldCheck,
    get label() {
      return t("windows.settings.agentPages.approvals");
    },
    Page: ApprovalsSettings,
    group: "agents",
  },
  {
    id: "phone",
    icon: Smartphone,
    get label() {
      return t("windows.settings.agentPages.phone");
    },
    Page: PhoneSettings,
    group: "agents",
  },
  {
    id: "hooks",
    icon: Link2,
    get label() {
      return t("windows.hooks.title");
    },
    Page: HooksSettings,
    group: "agents",
  },
  {
    id: "layout",
    icon: LayoutTemplate,
    get label() {
      return T.nav.layout;
    },
    Page: LayoutSettings,
    group: "island",
  },
  {
    id: "content",
    icon: SlidersHorizontal,
    get label() {
      return T.nav.content;
    },
    Page: ContentSettings,
    group: "island",
  },
  {
    id: "activity",
    icon: Activity,
    get label() {
      return T.nav.activity;
    },
    Page: ActivitySettings,
    group: "island",
  },
  {
    id: "behavior",
    icon: Wand2,
    get label() {
      return T.nav.behavior;
    },
    Page: BehaviorSettings,
    group: "island",
  },
  {
    id: "mascot",
    icon: Smile,
    get label() {
      return T.nav.mascot;
    },
    Page: MascotSettings,
    group: "island",
  },
  {
    id: "festive",
    icon: Snowflake,
    get label() {
      return festiveStrings.title;
    },
    Page: FestiveSettings,
    group: "island",
  },
];

const PAGE_KEY = "openbar.settings.page";

function initialPage(): PageId {
  const hash = location.hash.slice(1) as PageId;
  if (PAGES.some((p) => p.id === hash)) return hash;
  try {
    const saved = localStorage.getItem(PAGE_KEY) as PageId | null;
    if (saved && PAGES.some((p) => p.id === saved)) return saved;
  } catch {
    // No storage: start on General.
  }
  return "general";
}

function App() {
  useLocale();
  const [page, setPage] = useState<PageId>(initialPage);
  const [searchResult, setSearchResult] = useState<SettingsResult | null>(null);
  const error = useSettings((s) => s.error);
  const island = useSettings((s) => s.prefs.island);
  useEffect(() => followFestivePrefs(island), [island]);
  const main = useRef<HTMLElement>(null);
  useEffect(() => {
    try {
      localStorage.setItem(PAGE_KEY, page);
    } catch {
      // Remembering the page is only a convenience.
    }
    history.replaceState(null, "", `#${page}`);
    main.current?.scrollTo({ top: 0 });
  }, [page]);
  useEffect(() => {
    if (searchResult?.page === page && main.current) return revealSearchResult(main.current, searchResult);
  }, [page, searchResult]);

  const current = PAGES.find((p) => p.id === page)!;
  // The new page settles in from the side of the nav it was picked on.
  const [direction, setDirection] = useState<1 | -1>(1);
  const pick = (id: PageId) => {
    setSearchResult(null);
    if (id === page) return;
    const from = PAGES.findIndex((p) => p.id === page);
    const to = PAGES.findIndex((p) => p.id === id);
    setDirection(to >= from ? 1 : -1);
    setPage(id);
  };
  // A page asked for from inside another, as Sessions' "Open Hooks" (#236).
  const pickRef = React.useRef(pick);
  pickRef.current = pick;
  useEffect(() => {
    const onOpen = (event: Event) => {
      const id = (event as CustomEvent<string>).detail as PageId;
      if (PAGES.some((p) => p.id === id)) pickRef.current(id);
    };
    window.addEventListener(OPEN_PAGE_EVENT, onOpen);
    return () => window.removeEventListener(OPEN_PAGE_EVENT, onOpen);
  }, []);

  return (
    <div className="st-app">
      <nav className="st-nav" aria-label={t("s.panelSettings")}>
        <div className="st-brand">
          <span className="st-brand-mark" aria-hidden>
            <SantaHat cell={1.5} className="on-mark" />
          </span>
          <span className="st-brand-text">
            <div className="st-brand-name">{t("s.keepAwakeActiveIconOpenbar")}</div>
            <div className="st-brand-sub">{T.brand}</div>
          </span>
        </div>
        <SettingsSearch
          pages={PAGES}
          onPick={(result) => {
            pick(result.page);
            setSearchResult(result);
          }}
        />
        {PAGES.map((p, i) => (
          <React.Fragment key={p.id}>
            {p.group && PAGES[i - 1]?.group !== p.group ? (
              <div className="st-nav-heading">{GROUPS[p.group]()}</div>
            ) : null}
            <button
              type="button"
              className="st-nav-item"
              aria-current={p.id === page ? "page" : undefined}
              aria-label={p.label}
              title={p.label}
              onClick={() => pick(p.id)}
            >
              {p.id === page ? (
                <SlidingHighlight layoutId="st-nav-selection" className="st-nav-indicator" transition={SPRING_TAB} />
              ) : null}
              <p.icon size={18} strokeWidth={1.75} aria-hidden />
              <span className="st-nav-label">{p.label}</span>
            </button>
          </React.Fragment>
        ))}
      </nav>
      <main ref={main} className="st-main">
        <div className="st-main-content">
          {error ? (
            <div className="st-banner" role="alert">
              {T.saveFailed} {error}
            </div>
          ) : null}
          <PageEnter key={current.id} direction={direction} axis="y">
            <current.Page />
          </PageEnter>
        </div>
      </main>
    </div>
  );
}

// settings.html?rss#content shows sample feeds in Content › RSS, one failing.
if (!inTauri && new URLSearchParams(location.search).has("rss")) {
  window.__openbarSection = "rss";
  void import("../rss/demo").then((demo) => demo.seedRSSDemo(null));
}

startSettings();

void Promise.all([initializeLocalization(), loadDoNotTrack()]).then(() => {
  ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(
    <React.StrictMode>
      <App />
    </React.StrictMode>,
  );
});
