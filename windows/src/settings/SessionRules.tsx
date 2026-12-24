// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

// Settings › Approvals › Rules (#513, #615): Allow, Ask or Deny for a command, a
// file edit or a tool, in every project or one folder, for every agent or
// chosen ones. The backend applies them (sessions/rules.rs); "Make a rule…"
// on a permission card opens this with the request filled in. The same as
// the Mac's SessionRulesSettings.

import { ListChecks, MinusCircle } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { useLocale } from "../i18n";
import type { SessionPrefs } from "../shared/prefs";
import {
  type ApprovalRule,
  cleanedPattern,
  DRAFT_KEY,
  newRuleId,
  RULE_ACTIONS,
  RULE_AGENTS,
  RULE_TARGETS,
  type RuleAction,
  type RuleTarget,
  takeDraft,
} from "../sessions/approvalRules";
import { PROVIDER_NAMES, type Provider } from "../sessions/types";
import { Select } from "./Select";
import { T } from "./strings";
import { Button, Expander, Segmented, SubRow, Toggle } from "./ui";
import { rulesSummary } from "./agentPages";

const blank = (): ApprovalRule => ({
  id: newRuleId(),
  action: "deny",
  target: "command",
  pattern: "",
  agents: [],
  on: true,
});

/** `~\…` for a folder in the user's home, as the other folder lists show it. */
function shortPath(path: string): string {
  const windows = /^[A-Za-z]:\\Users\\[^\\]+(\\.*)?$/.exec(path);
  if (windows) return "~" + (windows[1] ?? "");
  const unix = /^\/(?:home|Users)\/[^/]+(\/.*)?$/.exec(path);
  return unix ? "~" + (unix[1] ?? "") : path;
}

/** "Command · ~\code\app · Claude Code, Codex", what a row holds for. */
export function ruleScope(rule: ApprovalRule): string {
  const S = T.sessions;
  const what =
    rule.target === "command" && rule.outside
      ? `${S.ruleTarget(rule.target)}, ${S.ruleOutside}`
      : S.ruleTarget(rule.target);
  const where = rule.folder ? shortPath(rule.folder) : S.ruleAllProjects;
  const who = rule.agents.length ? rule.agents.map((a) => PROVIDER_NAMES[a] ?? a).join(", ") : S.ruleAllAgents;
  return [what, where, who].join(" · ");
}

export function SessionRules({
  prefs,
  set,
}: {
  prefs: SessionPrefs;
  set: <K extends keyof SessionPrefs>(key: K, value: SessionPrefs[K]) => void;
}) {
  useLocale();
  const S = T.sessions;
  const rules = prefs.approvalRules;
  const [draft, setDraft] = useState<ApprovalRule>(blank);
  const [refused, setRefused] = useState(false);
  const section = useRef<HTMLElement>(null);
  const field = useRef<HTMLInputElement>(null);

  // A rule made from a card on the island (#513) waits here, taken once.
  useEffect(() => {
    const take = () => {
      const made = takeDraft();
      if (!made) return;
      setDraft(made);
      setRefused(false);
      requestAnimationFrame(() => {
        const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
        // The card itself, where the link that brought the person here lands too.
        section.current
          ?.closest(".st-expander")
          ?.scrollIntoView({ block: "start", behavior: still ? "auto" : "smooth" });
        field.current?.focus({ preventScroll: true });
      });
    };
    take();
    const onStorage = (event: StorageEvent) => event.key === DRAFT_KEY && event.newValue && take();
    window.addEventListener("storage", onStorage);
    window.addEventListener("focus", take);
    return () => {
      window.removeEventListener("storage", onStorage);
      window.removeEventListener("focus", take);
    };
  }, []);

  const change = (rule: ApprovalRule, patch: Partial<ApprovalRule> | null) =>
    set(
      "approvalRules",
      patch ? rules.map((r) => (r.id === rule.id ? { ...r, ...patch } : r)) : rules.filter((r) => r.id !== rule.id),
    );
  const edit = (patch: Partial<ApprovalRule>) => {
    setDraft((d) => ({ ...d, ...patch }));
    setRefused(false);
  };
  const add = () => {
    const pattern = cleanedPattern(draft.target, draft.pattern);
    if (!pattern) {
      setRefused(true);
      return;
    }
    const folder = draft.folder?.trim();
    const rule: ApprovalRule = {
      id: draft.id,
      action: draft.action,
      target: draft.target,
      pattern,
      ...(draft.target === "command" && draft.action !== "allow" && draft.outside ? { outside: true } : {}),
      ...(folder ? { folder } : {}),
      agents: draft.agents,
      on: true,
    };
    set("approvalRules", [...rules.filter((r) => r.id !== rule.id), rule]);
    setDraft(blank());
  };
  const toggleAgent = (agent: Provider) =>
    edit({
      agents: draft.agents.includes(agent) ? draft.agents.filter((a) => a !== agent) : [...draft.agents, agent],
    });
  const actions = RULE_ACTIONS.map((value) => ({ value, label: S.ruleAction(value) }));
  const targets = RULE_TARGETS.map((value) => ({ value, label: S.ruleTarget(value) }));

  return (
    <Expander icon={ListChecks} title={S.rules} state={rulesSummary(rules)} section="rules" defaultOpen>
      <section
        ref={section}
        className="st-session-sounds st-rules"
        // The longest of Allow, Ask and Deny, so every rule's choice is as wide.
        style={{ "--rule-word": `${Math.max(...actions.map((a) => a.label.length))}ch` } as React.CSSProperties}
        aria-label={S.rules}
      >
        <p className="st-note">{S.rulesCaption}</p>
        {rules.length === 0 ? <p className="st-card-caption">{S.rulesEmpty}</p> : null}
        {rules.map((rule) => (
          <SubRow key={rule.id} title={rule.pattern} caption={<span className="st-rule-scope">{ruleScope(rule)}</span>}>
            <Select<RuleAction>
              label={`${S.ruleActionLabel}: ${rule.pattern}`}
              value={rule.action}
              options={actions}
              onChange={(action) => change(rule, { action, ...(action === "allow" ? { outside: undefined } : {}) })}
            />
            <Toggle label={`${S.rules}: ${rule.pattern}`} checked={rule.on} onChange={(on) => change(rule, { on })} />
            <button
              type="button"
              className="st-account-icon"
              title={S.ruleRemove}
              aria-label={`${S.ruleRemove}: ${rule.pattern}`}
              onClick={() => change(rule, null)}
            >
              <MinusCircle size={14} />
            </button>
          </SubRow>
        ))}
        <h3 className="st-subheading">{S.ruleNew}</h3>
        <SubRow title={S.ruleWhat}>
          <Segmented<RuleTarget>
            label={S.ruleWhat}
            value={draft.target}
            options={targets}
            onChange={(target) => edit({ target })}
          />
        </SubRow>
        <SubRow title={S.ruleActionLabel}>
          <Segmented<RuleAction>
            label={S.ruleActionLabel}
            value={draft.action}
            options={actions}
            onChange={(action) => edit({ action })}
          />
        </SubRow>
        <SubRow title={S.ruleFolder}>
          <input
            className="ag-st-input st-folder-input"
            type="text"
            value={draft.folder ?? ""}
            placeholder={S.ruleAllProjects}
            aria-label={S.ruleFolder}
            spellCheck={false}
            onChange={(e) => edit({ folder: e.target.value })}
            onKeyDown={(e) => e.key === "Enter" && add()}
          />
        </SubRow>
        <SubRow title={S.ruleAgents} caption={draft.agents.length === 0 ? S.ruleAllAgents : undefined}>
          <div className="st-quiet-days" role="group" aria-label={S.ruleAgents}>
            {RULE_AGENTS.map((agent) => (
              <button
                key={agent}
                type="button"
                aria-pressed={draft.agents.includes(agent)}
                onClick={() => toggleAgent(agent)}
              >
                {PROVIDER_NAMES[agent]}
              </button>
            ))}
          </div>
        </SubRow>
        {draft.target === "command" && draft.action !== "allow" ? (
          <SubRow title={S.ruleOutside}>
            <Toggle label={S.ruleOutside} checked={!!draft.outside} onChange={(outside) => edit({ outside })} />
          </SubRow>
        ) : null}
        <SubRow
          title={S.rulePattern(draft.target)}
          caption={
            refused ? (
              <span className="st-warning" role="alert">
                {S.ruleRefused}
              </span>
            ) : undefined
          }
        >
          <input
            ref={field}
            className="ag-st-input st-folder-input"
            type="text"
            value={draft.pattern}
            placeholder={S.rulePattern(draft.target)}
            aria-label={S.rulePattern(draft.target)}
            aria-invalid={refused}
            spellCheck={false}
            onChange={(e) => edit({ pattern: e.target.value })}
            onKeyDown={(e) => e.key === "Enter" && add()}
          />
          <Button accent onClick={add} disabled={!draft.pattern.trim()}>
            {S.ruleAdd}
          </Button>
        </SubRow>
      </section>
    </Expander>
  );
}
