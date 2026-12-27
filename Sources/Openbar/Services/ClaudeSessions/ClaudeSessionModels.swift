// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Where a running Claude Code session is in its work, as the Sessions
/// section shows it.
enum ClaudeSessionPhase: String, Equatable {
    /// Writing a reply or thinking.
    case generating
    /// A tool the model called is running, like a shell command.
    case runningTool
    /// A tool waits for the person to allow it.
    case waitingPermission
    /// A question, dialog or other prompt waits for the person.
    case waitingInput
    /// The turn ended but a command it started, like a render, or a subagent
    /// it sent off still runs in the background; Claude Code hears when it ends.
    case background
    /// The plan's usage limit stopped the turn; it goes on, by itself or
    /// with a prompt, once the limit resets.
    case limited
    /// The turn ended and the person has not looked at it yet.
    case finished
    case idle

    var isWorking: Bool { self == .generating || self == .runningTool }
    /// Work goes on, in the turn or behind it.
    var isActive: Bool { isWorking || self == .background }
    var isWaiting: Bool { self == .waitingPermission || self == .waitingInput }
}

/// A turn the plan's usage limit stopped, as the agent recorded it.
struct ClaudeLimitStop: Equatable {
    /// When the agent hit the limit.
    let at: Date
    /// When the limit lifts, when the agent said; otherwise the limits
    /// reading tells.
    var resetsAt: Date?
    /// The window that ran out, when the agent said which.
    var kind: AgentLimitWindow.Kind?

    /// How long a stop with no known reset stays shown: a session window.
    static let unknownResetHold: TimeInterval = 5 * 3600

    /// Whether the stop still holds at `now`: until the limit resets.
    func holds(at now: Date) -> Bool {
        now < (resetsAt ?? at.addingTimeInterval(Self.unknownResetHold))
    }

    /// The window kind Claude Code names in `rateLimitType`.
    static func kind(claude type: String?) -> AgentLimitWindow.Kind? {
        guard let type else { return nil }
        if type == "five_hour" { return .session }
        if type.hasPrefix("seven_day") { return .weekly }
        return .other
    }
}

/// The state a session writes to `~/.claude/sessions/<pid>.json`.
enum ClaudeRegistryStatus: String, Equatable {
    case idle, busy, waiting, shell
}

/// One running session, read from Claude Code's own registry of processes.
struct ClaudeSessionRecord: Equatable {
    let pid: Int32
    let sessionID: String
    let cwd: String
    let name: String
    let status: ClaudeRegistryStatus?
    /// Why a waiting session waits, like "permission prompt" or "input needed".
    let waitingFor: String?
    /// When `status` last changed.
    var statusUpdated: Date?
    var started: Date?
    let version: String
    var host: ClaudeSessionHost = .unknown
    /// Where `name` came from: "user" for /rename, "auto" for one Claude
    /// Code made from the conversation; otherwise it follows the folder.
    var nameSource: String?
    /// The job a background session goes by; nil for one in a terminal.
    var job: String? = nil
    /// The config folder its record was found in.
    var configHome: String? = nil
    /// What started it, as Claude Code names it: `cli` for a terminal,
    /// `claude-desktop` for the Claude app's Code tab (#246).
    var entrypoint: String? = nil

    static let permissionPrompt = "permission prompt"
    /// Any dialog in the terminal, including one the person opened, like
    /// /usage or /config.
    static let dialogOpen = "dialog open"
}

/// Why a reply did not reach its session.
enum ClaudeReplyFailure: Error, Equatable {
    /// A dialog waits in that terminal, and the keys would answer it.
    case waiting
    /// The words went in, but the session started asking something before
    /// the return: it wasn't pressed, as the dialog would take it for its
    /// first choice (#497). The words may still sit in its prompt.
    case askedFirst
    /// The words went in, but the return pressed after them didn't: they
    /// may sit in its prompt, not sent (#497).
    case notReturned
    case unreachable
    /// The terminal's tab couldn't be told apart for sure, so nothing was
    /// typed; the reason says why (Warp, #325).
    case unsure(ClaudeTabDoubt)

    /// The words went in but weren't sent: they sit in the session's prompt.
    var leftTyped: Bool { self == .askedFirst || self == .notReturned }

    /// The diagnostics line for a reply: the kind of host it went to and how
    /// it ended (nil: sent). Never its words, nor the host's device, pane or tab.
    static func logLine(host: ClaudeSessionHost, failure: ClaudeReplyFailure?) -> String {
        let route = String(describing: host).prefix { $0 != "(" }
        let outcome: String
        switch failure {
        case nil: outcome = "sent"
        case .unsure(let doubt)?: outcome = "unsure (\(doubt.reason))"
        case let failure?: outcome = "\(failure)"
        }
        return "reply via \(route): \(outcome)"
    }
}

/// The agent behind a session: each has its own figure, color and channel.
/// Claude Code reports through its registry and hooks; Codex through the
/// app-server its TUI runs (docs/codex-sessions.md). Gemini CLI, Copilot CLI
/// and Cursor report through hooks in their own settings, OpenCode through a
/// plugin; all four reach the island's socket (docs/more-session-agents.md).
enum ClaudeSessionProvider: String, Equatable, CaseIterable {
    case claude
    case codex
    case gemini
    case copilot
    case opencode
    case cursor
    case pi
    case vibe
    case devin
    case antigravity
    /// xAI's Grok Build CLI (`grok`), heard through hooks in its own folder (#243).
    case grok
    /// Z.ai's ZCode (`zcode` and its desktop app), heard through hooks in
    /// its CLI config, whose permission hook the island answers (#245).
    case zcode
    /// Nous Research's Hermes Agent (`hermes`, its terminal UI and desktop
    /// app), heard through shell hooks in its config.yaml, which its gateway
    /// runs for every session (#244).
    case hermes
    /// Alibaba's Qwen Code (`qwen`), heard through hooks in its settings,
    /// whose permission hook the island holds and answers (#239).
    case qwen
    /// Factory's Droid (`droid`), heard through hooks in `~/.factory`; its
    /// prompts are answered with keys in its terminal (#242).
    case droid
    /// Cline (its VS Code extension and its CLI), read from its own session
    /// store; its CLI's prompts take keys, its hub answers and takes
    /// replies, and the extension asks in its own panel (#241).
    case cline
    /// Moonshot AI's Kimi Code (`kimi`, `kimi web` and its app), heard
    /// through hooks in its config.toml; its terminal UI takes keys, its
    /// local server takes answers and replies (#240).
    case kimi
    /// Amazon's Kiro CLI (`kiro-cli`), heard through a hooks file of the
    /// island's own in `~/.kiro/hooks`, whose permission hook the island
    /// holds and answers (#238).
    case kiro
    /// OpenClaw, the personal agent (`openclaw tui`, its Control UI and chat
    /// apps), heard through a plugin of the island's own in its gateway,
    /// which also answers its approvals and sends replies (#316).
    case openclaw
    /// Block's Goose (its CLI, its desktop app and `goose acp`), read from
    /// its own session store; its CLI's dialog takes keys, its app and
    /// editors ask in their own windows (#313).
    case goose
    /// Aider (`aider`), which has no hooks: read from its process, its
    /// terminal and its chat history; its yes/no questions take keys in its
    /// terminal where the island can read its screen (#314).
    case aider
    /// Sourcegraph's Amp (`amp`, its terminal UI and the runners that serve
    /// its web and app threads), heard through a plugin of the island's own
    /// in its plugins folder, which also sends replies (#312).
    case amp
    /// DeepSeek Harness (`dsh web`, its Desktop app, `dsh headless` and
    /// `dsh acp`), heard through a plugin of the island's own that every dsh
    /// profile loads; it also answers its approvals and questions, racing
    /// the Web UI's card, and sends replies (#321).
    case deepseek
    /// Tencent's CodeBuddy (`codebuddy` and the CodeBuddy IDE's agent),
    /// heard through hooks in `~/.codebuddy/settings.json`, whose permission
    /// hook the island holds and answers; its questions and plans take keys
    /// in its terminal (#319).
    case codebuddy
    /// Command Code (`cmd`, `commandcode`), heard through a mod of the
    /// island's own in `~/.commandcode/mods`, which every session loads; it
    /// holds its approvals and questions for the island before Command Code
    /// asks in its own dialog, and sends replies (#324).
    case commandcode
    /// MiniMax Code CLI (`mcode`), heard through hooks in MiniMax's
    /// `hooks.json`, whose permission hook the island holds for a few
    /// seconds and answers; its own dialogs take keys in its terminal (#320).
    case minimax
    /// Xiaomi's MiMo Code (`mimo`) and the Xiaomi MiMo app, whose engine it
    /// is, heard through a plugin of the island's own in its plugins
    /// folder, as OpenCode's (MiMo Code is a fork of it); the plugin answers
    /// its permission requests and questions, whichever of the island and
    /// MiMo answers first, and sends replies (#322).
    case mimo
    /// Oh My Pi (`omp`), a fork of Pi, heard through an extension of the
    /// island's own in `~/.omp/agent/extensions`; it hands Oh My Pi's
    /// approvals, plan reviews and questions to the island while Oh My Pi
    /// asks in its own dialog, and sends replies (#323).
    case ohmypi
    /// Alibaba's Qoder (Qoder CLI and the Qoder IDE's agent), heard through
    /// hooks in `~/.qoder/settings.json`, whose permission hook the island
    /// answers while Qoder's own dialog is up, as Claude Code's (#318).
    case qoder
    /// Kilo Code (`kilo`, Kilo Desktop, and its VS Code and JetBrains
    /// extensions, whose engine is that CLI), heard through a plugin of the
    /// island's own, as OpenCode's (Kilo is a fork of it); the plugin
    /// answers its permission requests, questions and plans, whichever of
    /// the island and Kilo answers first, and sends replies (#315).
    case kilo
    /// ByteDance's TRAE IDE, its SOLO mode and Agent window, which run one
    /// agent, heard through hooks in `~/.trae/hooks.json` once global hooks
    /// are on in Trae. It asks in its own window: the island only shows the
    /// session waiting there (#317).
    case trae
    /// TRAE CLI 2.0 (`traecli`), heard through hooks in
    /// `~/.trae/cli/hooks.json` once the person trusts them; its permission
    /// hook holds a request for the island before its own dialog shows (#317).
    case traecli
    /// A tool with Claude Code style hooks the person added on the Hooks
    /// page (#236), shown with a plain mark and its own name.
    case custom
}

extension ClaudeSessionProvider {
    /// The agent behind a session, as the AI section knows it; nil for the
    /// ones whose usage it does not read.
    var agent: AgentProvider? {
        switch self {
        case .claude: return .claude
        case .codex: return .codex
        case .opencode: return .opencode
        case .copilot: return .copilot
        case .grok: return .grok
        case .gemini, .cursor, .pi, .vibe, .devin, .antigravity, .zcode, .hermes, .qwen, .droid, .cline, .kimi, .kiro, .openclaw, .goose, .aider, .amp, .deepseek, .codebuddy, .minimax, .mimo, .commandcode, .ohmypi, .qoder, .kilo, .trae, .traecli, .custom: return nil
        }
    }

    /// What the island calls the agent.
    var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .gemini: return "Gemini CLI"
        case .copilot: return "Copilot CLI"
        case .opencode: return "OpenCode"
        case .cursor: return "Cursor"
        case .pi: return "Pi"
        case .vibe: return "Mistral Vibe"
        case .devin: return "Devin CLI"
        case .antigravity: return "Google Antigravity"
        case .grok: return "Grok CLI"
        case .zcode: return "ZCode"
        case .hermes: return "Hermes"
        case .qwen: return "Qwen Code"
        case .droid: return "Factory Droid"
        case .cline: return "Cline"
        case .kimi: return "Kimi Code"
        case .kiro: return "Kiro CLI"
        case .openclaw: return "OpenClaw"
        case .goose: return "Goose"
        case .aider: return "Aider"
        case .amp: return "Amp"
        case .deepseek: return "DeepSeek Harness"
        case .codebuddy: return "CodeBuddy"
        case .commandcode: return "Command Code"
        case .minimax: return "MiniMax Code CLI"
        case .mimo: return "MiMo Code"
        case .ohmypi: return "Oh My Pi"
        case .qoder: return "Qoder"
        case .kilo: return "Kilo Code"
        case .trae: return "Trae"
        case .traecli: return "Trae CLI"
        case .custom: return "Other tool"
        }
    }

    /// The agent's name where room is short, as New session's picker.
    var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .gemini: return "Gemini"
        case .copilot: return "Copilot"
        case .vibe: return "Vibe"
        case .devin: return "Devin"
        case .antigravity: return "Antigravity"
        case .grok: return "Grok"
        case .qwen: return "Qwen"
        case .droid: return "Droid"
        case .kimi: return "Kimi"
        case .kiro: return "Kiro"
        case .deepseek: return "DeepSeek"
        case .minimax: return "MiniMax"
        case .mimo: return "MiMo"
        case .kilo: return "Kilo"
        default: return displayName
        }
    }

    /// Every agent the island knows by name: a tool added by hand is not one.
    static let agents: [ClaudeSessionProvider] = allCases.filter { $0 != .custom }

    /// The agents that report through the island's hooks or plugin.
    static let hookAgents: [ClaudeSessionProvider] = [.gemini, .copilot, .opencode, .cursor, .pi, .vibe, .devin, .antigravity, .grok,
                                                      .zcode, .hermes, .qwen, .droid, .cline, .kimi, .kiro, .openclaw, .goose, .aider, .amp,
                                                      .deepseek, .codebuddy, .commandcode, .minimax, .mimo, .ohmypi, .qoder, .kilo,
                                                      .trae, .traecli]

    /// The hook agents the island puts hooks or a plugin into. Cline and
    /// Goose are read from their own session stores instead, and Aider from
    /// its process, terminal and chat history: they get nothing (#241, #313,
    /// #314).
    static let installedAgents: [ClaudeSessionProvider] = hookAgents.filter(\.installsHooks)

    /// Whether the island puts hooks or a plugin into the agent.
    var installsHooks: Bool { self != .cline && self != .goose && self != .aider }

    var reportsThroughHooks: Bool { Self.hookAgents.contains(self) }

    /// Whether the island can answer the agent's permission requests. Gemini
    /// CLI's hook can't approve a call past its own prompt (its `allow` still
    /// goes on to its own check), and Copilot CLI's runs before its own rules,
    /// so holding it would ask about calls Copilot runs by itself; the island
    /// answers the dialog they open with its keys instead, where the terminal
    /// takes them, from releases whose dialog was checked
    /// (AgentTerminalApprovals, #417); older ones are answered in the agent. Mistral Vibe's hooks only hear of a prompt,
    /// Cursor keeps its approvals, Pi asks for none of its own (an extension's
    /// dialog is answered in Pi), Devin CLI's are left to Devin until its
    /// permission hook is seen holding a request live, and Google
    /// Antigravity's hook can approve only by holding every tool call,
    /// since it isn't told which ones Antigravity would ask about;
    /// the person answers those in the agent. Grok CLI's hooks can't approve
    /// either, but its prompt takes Return for yes and Ctrl-C for no, which
    /// the island types into its terminal where the terminal lets it.
    /// ZCode's permission hook answers like Claude Code's, racing its own
    /// prompt: whichever answers first wins. Hermes's hooks only hear of a
    /// dangerous command; its classic terminal UI takes Return for the
    /// Allow once it has picked and arrow keys down to Deny. Qwen Code's
    /// permission hook holds its request until the island answers; its
    /// questions and plans take keys in its terminal. Factory Droid's hooks
    /// can't approve a call it asks about either, but its prompt takes Return
    /// for yes and Escape for no, and digits for its questions and specs.
    /// Kimi Code's hooks only tell of a request too: its terminal UI takes
    /// a choice's number, and its local server the answer itself. Kiro CLI's
    /// permission hook holds its request until the island answers, as Qwen
    /// Code's does; once let go, its dialog takes Return and Down. OpenClaw's
    /// plugin answers its gateway's approvals as an approval client of it.
    /// Goose's CLI dialog takes Return and arrow keys. Aider's questions take
    /// their letter and Return, where the island reads its terminal's screen.
    /// Amp asks nothing by default; what its own rules or plugins ask is
    /// shown as a wait and answered in Amp, which plugins can't answer.
    /// DeepSeek Harness's plugin answers its approvals and questions inside
    /// it, whichever of the island and the Web UI answers first. CodeBuddy
    /// Code's permission hook holds its request until the island answers;
    /// its questions and plans take keys in its terminal (#319). Command
    /// Code's mod holds its approvals and questions until the island answers;
    /// a plan and its safety questions are answered in its dialog (#324).
    /// MiniMax Code CLI's holds its request for a few seconds; after that,
    /// and for its questions and plans, its dialog takes keys (#320).
    /// MiMo Code's plugin answers its permissions and questions inside it,
    /// whichever of the island and MiMo answers first (#322). Oh My Pi's
    /// extension hands its approvals, plan reviews and questions to the
    /// island while its own dialog asks too; the first answer wins (#323).
    /// Kilo Code's plugin answers its permissions, questions and plans
    /// inside it, whichever of the island and Kilo answers first (#315).
    /// TRAE CLI's permission hook holds its request until the island answers;
    /// its questions and plans are answered in its terminal. The TRAE IDE asks
    /// only in its own window (#317).
    var answersPermissions: Bool {
        switch self {
        case .claude, .codex, .opencode, .grok, .zcode, .hermes, .qwen, .droid, .cline, .kimi, .kiro, .openclaw, .goose, .aider,
             .deepseek, .codebuddy, .commandcode, .minimax, .mimo, .ohmypi, .qoder, .kilo, .traecli, .gemini, .copilot: return true
        case .cursor, .pi, .vibe, .devin, .antigravity, .amp, .trae, .custom: return false
        }
    }

    /// Whether replies go to the agent itself rather than being typed into
    /// its terminal: Codex through its server, OpenCode, Pi, OpenClaw, Amp,
    /// DeepSeek Harness, Command Code, MiMo Code, Oh My Pi and Kilo Code through the island's plugin inside them.
    var takesRepliesDirectly: Bool { self == .codex || reportsThroughPlugin }

    /// Whether the agent's own plugin or extension, running inside it, tells
    /// the island of its sessions and takes replies back, rather than hooks.
    var reportsThroughPlugin: Bool {
        self == .opencode || self == .pi || self == .openclaw || self == .amp || self == .deepseek || self == .commandcode || self == .mimo
            || self == .ohmypi || self == .kilo
    }

    /// Whether the plugin holds a permission request open until the island
    /// answers it: OpenCode's, OpenClaw's for its gateway's approvals, and
    /// DeepSeek Harness's, Command Code's, MiMo Code's, Oh My Pi's and Kilo Code's for their approvals and questions.
    var pluginWaitsForAnswers: Bool {
        self == .opencode || self == .openclaw || self == .deepseek || self == .commandcode || self == .mimo
            || self == .ohmypi || self == .kilo
    }

    /// Whether the plugin holds the agent's questions open too, until the
    /// island or the agent answers: DeepSeek Harness's, Command Code's, MiMo Code's, Oh My Pi's and Kilo Code's.
    var pluginAsksQuestions: Bool {
        self == .deepseek || self == .commandcode || self == .mimo || self == .ohmypi || self == .kilo
    }
}

/// What Open came to: the session's terminal in front, nothing found, or a
/// tmux, zellij or Herdr with no terminal attached, which `attach` (a command
/// line) shows in a new window (#235, #328).
enum ClaudeHostOpen: Equatable {
    case opened
    case missing
    case detached(attach: String)
}

/// The app showing a session's terminal, which Open brings forward and a
/// reply is typed into. Every terminal is reached by the device, pane or
/// window the session runs in, never by the window in front.
enum ClaudeSessionHost: Equatable {
    /// A tab of Terminal, found by its device.
    case terminal(tty: String)
    /// A session of iTerm2, found by its device.
    case iterm(tty: String)
    /// A terminal of Ghostty 1.4 or later, found by its device.
    case ghostty(tty: String)
    /// A tmux pane, in whatever terminal shows that tmux.
    case tmux(ClaudeTmuxPane)
    /// A zellij pane, in whatever terminal shows that zellij (#235).
    case zellij(ClaudeZellijPane)
    /// A Herdr pane, in whatever terminal shows that Herdr (#328).
    case herdr(ClaudeHerdrPane)
    /// A terminal of cmux, by the surface id cmux gives it (#327).
    case cmux(ClaudeCmuxSurface)
    /// A terminal of Orca, by the handle Orca gives it (#570).
    case orca(ClaudeOrcaTerminal)
    /// An agent chat or a bot's session of Orca, which has no terminal, by
    /// Orca's id for it (#630).
    case orcaChat(ClaudeOrcaChat)
    /// A pane of WezTerm, by the id WezTerm gives it, and the socket of the
    /// WezTerm that runs it when the pane names one.
    case wezterm(pane: Int, socket: String?)
    /// A window of kitty, and the remote control socket when kitty has one.
    case kitty(window: Int, socket: String?)
    /// A window of Alacritty, found by the terminal device its shell runs
    /// on, which names the window for a moment (#326).
    case alacritty(tty: String)
    /// A pane of Warp, by the focus link Warp put in the session's
    /// environment and the device its title mark goes to (#325).
    case warp(ClaudeWarpPane)
    /// The integrated terminal of an editor built on VS Code (Antigravity,
    /// VS Code, Cursor, Windsurf), with the port of the IDE connection when
    /// the session has one.
    case ide(bundle: String, port: Int?)
    /// The terminal of a JetBrains IDE (#329), by the IDE's identifier and,
    /// once found, its process, which the JetBrains bridge plugin listens in.
    case jetbrains(bundle: String, ide: Int32?)
    /// Any other app, by bundle identifier.
    case app(String)
    /// No terminal at all: a background session, known by its job.
    case background(job: String)
    /// A session on a host Openbar reaches over SSH, by the host's alias.
    /// Replies reach it only inside tmux there, through the same connection.
    case remote(alias: String, tmux: Bool)
    case unknown

    /// The SSH alias of a session on another machine.
    var remoteAlias: String? { if case .remote(let alias, _) = self { return alias } else { return nil } }

    var acceptsReplies: Bool {
        switch self {
        case .terminal, .iterm, .ghostty, .tmux, .zellij, .herdr, .cmux, .orca, .wezterm, .alacritty, .warp, .ide, .background: return true
        case .orcaChat(let chat): return chat.takesMessages
        // kitty only takes keys from outside with remote control on.
        case .kitty(_, let socket): return socket != nil
        case .remote(_, let tmux): return tmux
        // Only through the bridge plugin, once the IDE has loaded it.
        case .jetbrains(_, let ide): return ide.map { ClaudeJetBrains.listening(ide: $0) } ?? false
        case .app, .unknown: return false
        }
    }

    /// The app that shows it, when one does.
    var bundle: String? {
        switch self {
        case .terminal: return ClaudeSessionHosts.terminal
        case .iterm: return ClaudeTerminalApps.iterm
        case .ghostty: return ClaudeTerminalApps.ghostty
        case .wezterm: return ClaudeTerminalApps.wezterm
        case .kitty: return ClaudeTerminalApps.kitty
        case .alacritty: return ClaudeTerminalApps.alacritty
        case .warp(let pane): return pane.bundle
        case .cmux(let target): return target.bundle
        case .orca, .orcaChat: return ClaudeOrca.bundle
        case .ide(let bundle, _), .jetbrains(let bundle, _), .app(let bundle): return bundle
        case .tmux, .zellij, .herdr, .background, .remote, .unknown: return nil
        }
    }

    /// The multiplexer on this Mac the session's pane belongs to, named on
    /// its row (#235). A remote host's row names the host instead.
    var multiplexer: String? {
        switch self {
        case .tmux: return "tmux"
        case .zellij: return "zellij"
        case .herdr: return "Herdr"
        // A terminal, though one with workspaces and panes like these (#327).
        case .cmux: return "cmux"
        // Its tabs split into panes too (#570).
        case .orca: return "Orca"
        default: return nil
        }
    }

    /// The app whose own chat runs the session, with no terminal, named on
    /// its row (#630).
    var chatApp: String? { if case .orcaChat = self { return "Orca" } else { return nil } }
}

struct ClaudeToolUse: Equatable, Identifiable {
    let id: String
    let name: String
    /// A short reading of what the tool works on, like a command or a file
    /// name; nil unless content previews are on.
    var summary: String?
    let started: Date
    var finished: Date?
    var failed = false
    /// Tells this call apart from another of the same tool by what it was
    /// given, without keeping what it was given.
    var inputKey: Int? = nil
    /// The check a shell command runs, or the file an edit writes, for the
    /// turn's handoff (#404); never the command itself.
    var handoff: SessionHandoffMark? = nil

    var isRunning: Bool { finished == nil }

    /// The same call under another id, its marks kept.
    func with(id: String, started: Date? = nil) -> ClaudeToolUse {
        var tool = ClaudeToolUse(id: id, name: name, summary: summary, started: started ?? self.started,
                                 finished: finished, failed: failed, inputKey: inputKey)
        tool.handoff = handoff
        return tool
    }
}

/// A tool waiting for the person's permission, asked of the island by the hook.
struct ClaudePermission: Equatable {
    let requestID: String
    let tool: String
    /// One line on what the tool would do, for the list and notices.
    let summary: String?
    /// Everything the tool would do: the whole command, path or arguments.
    /// Shown even with previews off, since nobody should allow what they
    /// cannot read, and dropped once answered.
    var detail: String = ""
    var content: PermissionContent? = nil
    /// Claude Code offered rules that would stop it asking again.
    let offersAlways: Bool
    let since: Date
    /// The tool call the request is for; its result answers it. Empty for a
    /// subagent's, whose tools are not followed.
    var toolID: String? = nil
    /// Matches the tool call whose input this is.
    var inputKey: Int? = nil
    /// What Claude asks the person to choose, when the request is for a
    /// question rather than a tool; it is answered, not allowed.
    var questions: [ClaudeQuestion] = []
    /// What a file change would do to each file it touches, shown like the
    /// detail even with previews off.
    var diffs: [ClaudeFileDiff] = []
    /// For a plan, the modes it can be approved into, the one a plain
    /// approval picks first.
    var planModes: [ClaudePlanMode] = []
    /// What it looks like it does, for the queue's Allow all (#269). Set
    /// when the island publishes it; until then it is never allowed in bulk.
    var risk: PermissionRisk = .unassessed
    /// The agent shows its own dialog for it now, which the island answers
    /// with keys (Qwen Code's, once its hook was let go, #239).
    var inAgentDialog = false

    var asksQuestions: Bool { !questions.isEmpty }

    /// A request short enough to read whole on one line of the list. A file
    /// change never is: its path alone does not say what changes.
    var fitsOnALine: Bool {
        content?.requiresInspection != true && !asksQuestions && diffs.isEmpty && !detail.contains("\n") && detail.count <= ClaudeToolSummary.quickDecisionLimit
    }
}

extension ClaudePermission {
    /// The same request under another id and time, as a prompt asked after
    /// the tool it is for was named (Grok CLI).
    func renewed(requestID: String, since: Date) -> ClaudePermission {
        var copy = ClaudePermission(requestID: requestID, tool: tool, summary: summary, detail: detail, content: content,
                                    offersAlways: offersAlways, since: since)
        copy.toolID = toolID
        copy.inputKey = inputKey
        copy.questions = questions
        copy.diffs = diffs
        copy.planModes = planModes
        copy.inAgentDialog = inAgentDialog
        return copy
    }
}

/// One question Claude asks through AskUserQuestion, with the answers it
/// wrote for it. Shown even with previews off, like a permission's detail:
/// nobody can answer what they cannot read.
struct ClaudeQuestion: Equatable {
    struct Option: Equatable {
        let label: String
        var description: String? = nil
        /// A mockup or snippet the option stands for, shown once it is picked.
        var preview: String? = nil
    }

    static let tool = "AskUserQuestion"
    /// Claude Code takes at most four questions of four options each, and
    /// refuses answers longer than 32,768 UTF-16 units in all; each answer
    /// written by hand keeps to a share of that, leaving room for the choices.
    static let ownAnswerLimit = 7_500

    let question: String
    var header: String? = nil
    var options: [Option] = []
    var multiSelect = false

    /// The questions of the tool's input, or nil when it holds none that
    /// can be shown.
    static func questions(in input: [String: Any]) -> [ClaudeQuestion]? {
        guard let list = input["questions"] as? [[String: Any]] else { return nil }
        let questions = list.compactMap { item -> ClaudeQuestion? in
            guard let text = item["question"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            let options = (item["options"] as? [[String: Any]] ?? []).compactMap { option -> Option? in
                guard let label = option["label"] as? String, !label.isEmpty else { return nil }
                return Option(label: label, description: (option["description"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                              preview: (option["preview"] as? String).flatMap { $0.isEmpty ? nil : $0 })
            }
            return ClaudeQuestion(question: text, header: (item["header"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                  options: options, multiSelect: item["multiSelect"] as? Bool ?? item["multi_select"] as? Bool ?? false)
        }
        // Every question needs an answer Claude Code can match to it.
        return questions.isEmpty || questions.count != list.count ? nil : questions
    }
}

struct ClaudeSubagent: Equatable, Identifiable {
    /// The type of a subagent whose own description was not read yet.
    static let untyped = "Agent"

    let id: String
    var type: String
    /// The task it was given; nil unless content previews are on.
    var description: String?
    var started: Date
    var finished: Date?
    /// The color its definition gives it in Claude Code, as written there.
    var color: String? = nil
    /// Its last turn stopped on an API error (#311: a teammate that failed).
    var failed = false

    var isRunning: Bool { finished == nil }
}

struct ClaudeTaskProgress: Equatable {
    var done = 0
    var total = 0
    /// The task under way; nil unless content previews are on.
    var current: String?
    /// The list itself, in the agent's order; empty unless content previews
    /// are on (#215).
    var items: [ClaudeTaskItem] = []

    var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
    /// Every task done: the list has run its course.
    var finished: Bool { total > 0 && done >= total }

    /// A list from its items as the agent states them: (title, the words
    /// for it under way, state). `current` comes from the first under way.
    static func from(_ items: [(String, String, ClaudeTaskItem.State)], previews: Bool) -> ClaudeTaskProgress? {
        from(owned: items.map { ($0.0, $0.1, $0.2, nil) }, previews: previews)
    }

    /// The same, each task with the teammate that took it (#311).
    static func from(owned items: [(String, String, ClaudeTaskItem.State, String?)], previews: Bool) -> ClaudeTaskProgress? {
        guard !items.isEmpty else { return nil }
        var progress = ClaudeTaskProgress(done: items.filter { $0.2 == .done }.count, total: items.count)
        guard previews else { return progress }
        if let under = items.first(where: { $0.2 == .current }) {
            progress.current = under.1.isEmpty ? under.0 : under.1
        }
        progress.items = items.map { ClaudeTaskItem(title: $0.0, state: $0.2, owner: $0.3) }
        return progress
    }

    /// Without previews only the counts stay.
    func stripped() -> ClaudeTaskProgress {
        ClaudeTaskProgress(done: done, total: total)
    }
}

/// One task of an agent's list.
struct ClaudeTaskItem: Equatable {
    enum State: Equatable { case done, current, pending }
    var title: String
    var state: State
    /// The teammate that took it, in an agent team (#311).
    var owner: String? = nil

    /// A status as Claude Code and Codex write it.
    static func state(_ status: String) -> State {
        switch status {
        case "completed", "done": return .done
        case "in_progress", "inProgress": return .current
        default: return .pending
        }
    }
}

/// What a session changed in files: lines in all, and when each file it
/// touched was last touched, which is all the away card needs (#215).
struct ClaudeEditStats: Equatable {
    var added = 0
    var removed = 0
    /// The last edit of each file, one entry a file, oldest first.
    var touched: [Date] = []
}

/// How much of its context a session has used (#308). Nothing is drawn where
/// the agent tells no figure, and no limit is guessed.
struct ClaudeContextUse: Equatable {
    /// Where the row turns amber, and where it turns red and the page warns.
    static let warnShare = 0.75
    static let dangerShare = 0.9

    enum Level: Equatable { case ok, warn, danger }

    /// Tokens the next request carries: what the last main-chain reply read.
    var used = 0
    /// The model's context window, from Claude Code's model catalog.
    var window: Int? = nil
    /// Where this session's auto-compaction fired last, in tokens: the real
    /// point, whatever the settings say.
    var compactAt: Int? = nil
    /// When the conversation was last compacted.
    var compactedAt: Date? = nil

    /// What the figure is measured against: where it compacts (never beyond
    /// the window), else the window.
    var limit: Int? {
        if let compactAt, compactAt > 0 { return window.map { min(compactAt, $0) } ?? compactAt }
        return window
    }

    /// How much of the limit is used, 0 to 1, or nil with no limit to measure against.
    var share: Double? {
        guard used > 0, let limit, limit > 0 else { return nil }
        return min(1, Double(used) / Double(limit))
    }

    static func level(_ share: Double) -> Level {
        share >= dangerShare ? .danger : share >= warnShare ? .warn : .ok
    }

    /// "142K / 200K · 71%".
    var figures: String? {
        guard let share, let limit else { return nil }
        return "\(Self.compact(used)) / \(Self.compact(limit)) · \(Int((share * 100).rounded()))%"
    }

    /// 16 800 → "16K", 1 000 000 → "1M", as the Windows page writes them.
    static func compact(_ n: Int) -> String {
        if n >= 1_000_000 {
            let m = Double(n) / 1_000_000
            return m == m.rounded() ? "\(Int(m))M" : String(format: "%.1fM", locale: .current, floor(m * 10) / 10)
        }
        if n >= 1000 { return "\(n / 1000)K" }
        return "\(n)"
    }

    /// The figure with the window the model has.
    func with(window: Int?) -> ClaudeContextUse {
        var copy = self
        copy.window = window.flatMap { $0 > 0 ? $0 : nil }
        return copy
    }
}

/// Everything the island shows about one session.
struct ClaudeSession: Equatable, Identifiable {
    let id: String
    /// The process showing it; for Codex, its terminal UI once found.
    var pid: Int32
    let cwd: String
    let project: String
    /// Claude Code's name for the session.
    var name: String
    /// Where that name came from, as the registry says.
    var nameSource: String? = nil
    var branch: String?
    var model: String?
    /// The reasoning level the agent reports: low, medium, high, xhigh, max.
    var effort: String? = nil
    var host: ClaudeSessionHost
    var phase: ClaudeSessionPhase
    var phaseSince: Date
    /// When the island first saw a wait that was already under way, as after
    /// it restarts or an SSH host comes back; `phaseSince` says when the wait
    /// began. Reminders count from here, so old waits are not all brought up
    /// the moment they are seen. Nil otherwise.
    var waitSeen: Date? = nil
    /// When the turn under way, or the last one, began.
    var turnStarted: Date?
    /// When the session last did anything, for a steady order among quiet ones.
    var lastActive: Date? = nil
    /// When the person last opened its page.
    var lookedAt: Date? = nil
    var waitingFor: String?
    var currentTool: ClaudeToolUse?
    var permission: ClaudePermission?
    /// Asks waiting behind `permission`, oldest first: a session can ask
    /// several things at once, as subagents do (#269).
    var laterAsks: [ClaudePermission] = []
    /// What a file change only the agent can answer would do: shown above
    /// "answer it there", since the request itself is not the island's.
    var waitingDiffs: [ClaudeFileDiff] = []
    /// The latest tools of the main agent, oldest first.
    var timeline: [ClaudeToolUse]
    var subagents: [ClaudeSubagent]
    var tasks: ClaudeTaskProgress?
    /// Lines and files it changed so far (#215).
    var edits: ClaudeEditStats? = nil
    /// When its last turn stopped on an error rather than ending.
    var failedAt: Date? = nil
    /// Agent-reported lifecycle facts; acknowledgement never changes them.
    var startedAt: Date? = nil
    var turnEndedAt: Date? = nil
    var turnCompleted = false
    /// The last turn ended by itself, also once the person looked at it (#658).
    var turnDone = false
    /// Claude Code's own recap of that turn; gated by content previews.
    var recap: String? = nil
    /// What that turn did and wants, in one sentence (SessionSentence).
    var sentence: SessionSentence? = nil
    /// That turn ended on a question to the person.
    var endsAsking = false
    /// One the agent marked: it can't go on without the answer.
    var needsAnswer = false
    var tokens: AgentTokens
    var cost: Double
    /// How full the conversation's context is, where the agent says (#308).
    var context: ClaudeContextUse? = nil
    /// The island can stop its turn, or compact its conversation (#309).
    var canStop = false
    var canCompact = false
    /// When the person stopped its turn from the island, until its next turn.
    var stoppedAt: Date? = nil
    /// Gated by content previews.
    var title: String?
    var lastText: String?
    /// When `lastText` was said, where the agent's reader tells (Claude Code).
    var lastTextAt: Date? = nil
    /// The words its last turn said last: `lastText`, unless they were said
    /// before the turn began, as when the turn only ran tools and the Stop
    /// hook named no words (#309). Agents that don't tell when keep `lastText`.
    var turnText: String? {
        guard let said = lastTextAt, let started = turnStarted, said < started else { return lastText }
        return nil
    }
    /// The hooks report this session, so permissions can be answered here.
    var hooked: Bool
    /// What was typed and answered, oldest first; gated by content previews.
    var chat: [ClaudeChatMessage] = []
    /// What a session in the background waits on; gated by content previews.
    var backgroundLabel: String? = nil
    /// Services it left running, like a dev server, which never end alone.
    var services = 0
    /// Commands it left running, with their ports, read from its processes (#440).
    var running: [ClaudeRunningTask] = []
    /// When its agent exited, for a session kept listed while something it
    /// left still runs (#440).
    var ended: Date? = nil
    var provider: ClaudeSessionProvider = .claude
    /// Set for a whole session running in the background, with no terminal.
    /// (`phase == .background` is something else: work a turn left running.)
    var background: ClaudeBackgroundDetails? = nil
    /// Why the session stopped, while `phase == .limited`.
    var limitStop: ClaudeLimitStop? = nil
    /// Continue after the limit resets (#511), while one is planned or just went.
    var autoContinue: SessionAutoContinue? = nil
    /// The config folder of the Claude Code account it runs under, for a
    /// session on this Mac (issue #216).
    var account: String? = nil
    /// For a session heard through the hooks of a config folder or tool the
    /// person added on the Hooks page, that folder's tag or the tool's id
    /// (#236): a Codex session from a second Codex home, not Codex's server.
    var via: String? = nil
    /// It runs in its agent's no-ask mode: bypass permissions, Codex with
    /// approvals off (#234).
    var autoMode = false
    /// The Claude app runs it, in its Code tab or Cowork, not a terminal (#246).
    var origin: ClaudeSessionOrigin? = nil
    /// The agent team it leads, with its teammates (#311).
    var team: ClaudeTeam? = nil
    /// The editor whose own panel runs it, by its short name ("VS Code"):
    /// Cline's extension, which asks and takes replies there (#241).
    var editor: String? = nil
    /// Its agent's own local server holds it and takes the island's answers
    /// and replies, wherever its window is: `kimi web` and the Kimi Code app (#240).
    var served = false
    /// The agent's own page in the browser, where Open takes the person:
    /// `dsh web`'s, whatever terminal runs it (#321).
    var page: URL? = nil
    /// Permissions the island allowed without asking, newest last (#234).
    var letThrough: [ClaudeLetThrough] = []
    /// Muted or hidden by the person, one session or its folder (#310).
    var quiet: SessionQuiet.State? = nil
    /// What its last turn changed, checked and left open, once it ended (#404).
    var handoff: SessionHandoff? = nil
    /// The same across the whole session, for the enlarged page.
    var sessionHandoff: SessionHandoff? = nil

    /// The last turn ended on a question and the person has not looked at it
    /// yet: it looks like a session that waits for an answer (#658).
    var asksYou: Bool { phase == .finished && endsAsking }

    /// The phase it looks like.
    var look: ClaudeSessionPhase { asksYou ? .waitingInput : phase }

    var isMuted: Bool { quiet?.mode == .mute }
    var isHidden: Bool { quiet?.mode == .hide }
    /// Requests answered from the phone, newest last (#214).
    var phoneAnswers: [ClaudePhoneAnswer] = []

    /// Codex heard through its app-server, which the island answers and
    /// replies through; a Codex session heard through hooks is not (#236).
    var codexServer: Bool { provider == .codex && via == nil }

    /// It reports through hooks: a hook agent, or Codex or a tool through
    /// hooks the Hooks page wrote (#236).
    var heardThroughHooks: Bool { provider.reportsThroughHooks || via != nil }

    /// Claude Code and Codex get a reply's pictures themselves; the agents
    /// that take only words get their files' paths (#655).
    var takesPictures: Bool {
        !heardThroughHooks && !provider.reportsThroughPlugin && provider != .kimi && provider != .cline
    }

    /// Every ask the island can answer for it, oldest first (#269).
    var asks: [ClaudePermission] { permission.map { [$0] + laterAsks } ?? [] }

    /// The ask with this id, the shown one or one waiting behind it.
    func ask(_ requestID: String) -> ClaudePermission? { asks.first { $0.requestID == requestID } }
}

/// Tells a background command that is meant to keep running, like a dev
/// server, a watcher or an emulator, from one whose end Claude waits for,
/// like a render, a build or a pause.
enum ClaudeBackgroundKind {
    static let servicePatterns = [
        #"\b(serve|server|servers|serving)\b"#, #"\bbackend\b"#, #"\b(dev|devserver)\s*server\b"#,
        #"\b(npm|yarn|pnpm|bun)\s+(run\s+)?(dev|start|serve|watch|preview)\b"#,
        #"\bexpo\s+start\b"#, #"\bmetro\b"#, #"\bvite\b"#, #"\bnext\s+dev\b"#, #"\bconvex\s+dev\b"#,
        #"\bwebpack(-dev-server|\s+serve)\b"#, #"\bstorybook\b"#, #"http\.server"#, #"--watch\b"#, #"\bwatch(ing|er)?\b"#,
        #"\btail\s+-[a-z]*f"#, #"\blogcat\b"#, #"\bemulator\b"#, #"\bsimulator\b"#, #"simctl\s+boot"#,
        #"\bngrok\b"#, #"\btunnel\b"#, #"\bnodemon\b"#, #"\buvicorn\b"#, #"\bflask\s+run\b"#, #"\brails\s+s(erver)?\b"#,
        #"\bdocker\s+compose\s+up\b(?!.*\s-d\b)"#, #"\blisten(s|ing)?\b"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static func isService(command: String, description: String?) -> Bool {
        let text = [description ?? "", command].joined(separator: "\n")
        let range = NSRange(text.startIndex..., in: text)
        return servicePatterns.contains { $0.firstMatch(in: text, range: range) != nil }
    }
}

/// One message of a session's conversation.
struct ClaudeChatMessage: Equatable, Identifiable {
    enum Role: Equatable { case user, assistant }
    let id: Int
    let role: Role
    let text: String
    let at: Date
    /// The reply the turn ended on, which answers what was asked; the
    /// replies before it tell of the work on the way.
    var endsTurn = false
    /// Images the person sent with a prompt.
    var images: [ClaudeChatImage] = []
}

struct ClaudeSessionCounts: Equatable {
    var working = 0
    /// Of `working`, the ones of each agent but Claude: each agent shows its
    /// own mark and color.
    var workingOthers: [ClaudeSessionProvider: Int] = [:]
    var waiting = 0
    /// Stopped by the plan's usage limit.
    var limited = 0
    var finished = 0
    /// Finished on a question to the person (#658); not among `finished`.
    var asking = 0
    /// What the finished sessions' last turns left open, together (#404).
    var open = 0
    /// Sessions to start later (#512): the closed island shows a clock.
    var scheduled = 0

    var isEmpty: Bool { working + waiting + limited + finished + asking + scheduled == 0 }

    /// Of `working`, the Codex ones.
    var workingCodex: Int {
        get { workingOthers[.codex] ?? 0 }
        set { workingOthers[.codex] = newValue > 0 ? newValue : nil }
    }

    /// How many of one agent's sessions work: Claude's are the ones no other
    /// agent claims.
    func working(_ provider: ClaudeSessionProvider) -> Int {
        let total = max(0, working)
        guard provider != .claude else {
            return max(0, total - workingOthers.values.reduce(0) { $0 + max(0, $1) })
        }
        return min(max(0, workingOthers[provider] ?? 0), total)
    }

    init(working: Int = 0, workingCodex: Int = 0, workingOthers: [ClaudeSessionProvider: Int] = [:], waiting: Int = 0,
         limited: Int = 0, finished: Int = 0, asking: Int = 0) {
        self.working = working
        self.workingOthers = workingOthers.filter { $0.key != .claude && $0.value > 0 }
        if workingCodex > 0 { self.workingOthers[.codex] = workingCodex }
        self.waiting = waiting
        self.limited = limited
        self.finished = finished
        self.asking = asking
    }

    /// `external`: questions from scripts waiting in the list, which wait as
    /// a session would (#410).
    init(_ sessions: [ClaudeSession], external: Int = 0, scheduled: Int = 0) {
        waiting = max(0, external)
        self.scheduled = max(0, scheduled)
        // A hidden session is not listed, and a muted one never counts as waiting (#310).
        for session in sessions where !session.isHidden {
            if session.phase.isActive {
                working += 1
                if session.provider != .claude { workingOthers[session.provider, default: 0] += 1 }
            }
            if session.phase.isWaiting, session.quiet == nil { waiting += 1 }
            if session.phase == .limited { limited += 1 }
            if session.phase == .finished {
                // A muted one never counts as waiting for an answer either.
                if session.asksYou, session.quiet == nil { asking += 1 } else { finished += 1 }
                open += session.handoff?.openCount ?? 0
            }
        }
    }
}

/// A change worth a notice in the island.
enum ClaudeSessionEvent: Equatable {
    case needsPermission(id: String, tool: String)
    case needsInput(id: String)
    case finished(id: String, duration: TimeInterval?)
}

/// Whether what sessions say and do may be decoded for the island.
struct ClaudeContentPolicy: Equatable {
    var previews = false
}

// MARK: Facts

/// What one transcript line tells about its session. Text, titles and tool
/// arguments appear only when the content policy allows them.
enum ClaudeTranscriptFact: Equatable {
    case turnBegan(Date)
    case turnEnded(Date, completed: Bool)
    case toolStarted(ClaudeToolUse)
    /// `unknown`: the person turned the call down or cut it short, so how
    /// a check it ran would have gone is not known (#404).
    case toolFinished(id: String, at: Date, failed: Bool, unknown: Bool = false)
    /// What the model wrote; the text a turn ends on ends that turn.
    case text(String, at: Date, endsTurn: Bool = false)
    /// A prompt the person typed, with the images sent along, read only
    /// when previews are allowed. A prompt of images alone has no text.
    case prompt(String, at: Date, images: [ClaudeChatImage] = [])
    case title(String)
    /// Claude Code's own recap of the session, minutes after a turn (#658).
    case recap(String, at: Date)
    case branch(String)
    case model(String)
    /// The reasoning level the line was made at.
    case effort(String)
    /// A file the agent wrote, with the lines it added and took out.
    /// `tool` is the call that wrote it, which counts it once (#404).
    case edited(path: String, added: Int, removed: Int, at: Date, tool: String? = nil)
    /// What that write changed, line by line; read only with previews (#404).
    case editDiff([ClaudeFileDiff], at: Date, tool: String? = nil)
    /// The turn stopped on an API error.
    case turnFailed(Date)
    /// Streamed replies repeat their usage per block; the key merges them.
    case usage(key: String, tokens: AgentTokens, cost: Double)
    case subagentActivity(id: String, at: Date)
    case subagentEnded(id: String, at: Date)
    /// A subagent's transcript ended on an API error: a teammate that failed (#311).
    case subagentFailed(id: String, at: Date)
    /// A command the model left running in the background, or a subagent it
    /// sent there; a service, like a dev server or an emulator, is meant to
    /// keep running.
    case backgroundStarted(toolID: String, service: Bool, label: String?, at: Date)
    /// The id Claude Code gave that command or subagent, which its end notice names.
    case backgroundTask(toolID: String, task: String)
    case subagentInfo(id: String, type: String, description: String?)
    case tasks(ClaudeTaskProgress)
    /// What the last main-chain reply read: the context in use (#308).
    case context(used: Int)
    /// Claude Code compacted the conversation; `after` is what it kept and
    /// `before` what it held, which for an automatic compaction is the point
    /// it fired at (#308).
    case compacted(at: Date, before: Int, after: Int, auto: Bool)
    /// The permission mode a prompt was typed in (#234).
    case permissionMode(String, at: Date)
    /// The plan's usage limit stopped the turn.
    case limitReached(ClaudeLimitStop)
}

/// One hook event Claude Code sent while the session ran.
struct ClaudeHookFact: Equatable {
    enum Event: Equatable {
        case sessionStarted
        case sessionEnded
        case promptSubmitted
        case toolStarted(ClaudeToolUse)
        /// `unknown`: turned down or cut short, so how it went is not known (#404).
        case toolFinished(id: String, failed: Bool, unknown: Bool = false)
        case permissionRequested(ClaudePermission)
        case notification(type: String)
        case stopped(lastText: String?)
        case subagentStarted(id: String, type: String)
        case subagentStopped(id: String)
        /// A pane teammate's ask waits in the lead's terminal: the lead's
        /// notice names it ("researcher needs permission for Bash", #311).
        case workerAsk(name: String, tool: String)
        /// An agent team's teammate went to rest (#311).
        case teammateIdle(name: String)
        /// A task of an agent team's list was made or done (#311).
        case teamTasks
        case other(String)
    }

    let sessionID: String
    let date: Date
    let event: Event
    /// The subagent the event comes from; nil for the main agent.
    var agentID: String? = nil
    /// The permission mode the session was in, as the hook says (#234).
    var mode: String? = nil
}

// MARK: Tool summaries

enum ClaudeToolSummary {
    static let limit = 80
    /// The tool Claude Code calls to have its plan approved.
    static let planTool = "ExitPlanMode"

    /// A one-line reading of a tool call, built only from the fields that say
    /// what it touches.
    static func summary(name: String, input: [String: Any]) -> String? {
        func line(_ key: String) -> String? {
            guard let value = input[key] as? String else { return nil }
            let line = value.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : trimmed
        }
        func text(_ key: String) -> String? { line(key).map(clip) }
        switch name {
        case "Bash": return text("command")
        case "Read", "Edit", "Write", "MultiEdit", "NotebookEdit":
            // The file's name, taken before a long path is shortened.
            return (line("file_path") ?? line("notebook_path")).map { clip(($0 as NSString).lastPathComponent) }
        case "Grep", "Glob": return text("pattern")
        case "WebFetch":
            return (input["url"] as? String).flatMap { URL(string: $0)?.host } ?? text("url")
        case "WebSearch": return text("query")
        case "Task", "Agent": return text("description")
        case "Skill": return text("skill")
        case planTool:
            // The plan's first line, its title without the heading marks.
            return text("plan").map { $0.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        default: return text("description")
        }
    }

    static let quickDecisionLimit = 60

    /// The same for the same tool and input within one run of the app.
    static func inputKey(name: String, input: [String: Any]) -> Int {
        var hasher = Hasher()
        hasher.combine(name)
        hasher.combine(arguments(input))
        return hasher.finalize()
    }
    static let detailLimit = PermissionContent.previewLimit

    /// All of what a tool asks to do, for the person to read before allowing
    /// it: every line of a command, a whole path or address, or each
    /// argument. This authoritative value is never shortened or trimmed;
    /// PermissionContent produces a separate bounded preview.
    static func permissionDetail(name: String, input: [String: Any]) -> String {
        let text: String
        switch name {
        case "Bash": text = input["command"] as? String ?? arguments(input)
        case "Read", "Edit", "Write", "MultiEdit", "NotebookEdit":
            text = (input["file_path"] as? String) ?? (input["notebook_path"] as? String) ?? arguments(input)
        case "WebFetch": text = input["url"] as? String ?? arguments(input)
        case planTool: text = input["plan"] as? String ?? arguments(input)
        default: text = arguments(input)
        }
        return text
    }

    /// Each argument on its own line, in a steady order.
    static func arguments(_ input: [String: Any]) -> String {
        input.keys.sorted().map { key in
            let value = input[key]
            let shown: String
            if let text = value as? String {
                shown = text
            } else if let value, JSONSerialization.isValidJSONObject(value),
                      let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
                shown = String(decoding: data, as: UTF8.self)
            } else {
                shown = value.map { "\($0)" } ?? ""
            }
            return "\(key): \(shown)"
        }.joined(separator: "\n")
    }

    static func clip(_ text: String) -> String {
        text.count > limit ? String(text.prefix(limit - 1)) + "…" : text
    }
}
