// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// What Grok CLI's hooks tell of its own tools (#602, grok.rs on Windows and
/// Linux): the questions it asks, answered with the keys of its question
/// card, its to-do list and whether it runs without asking. Checked against
/// grok 1.0.116.
enum AgentGrok {
    static let questionTool = "ask_user_question"
    static let todoTool = "todo_write"

    /// Whether a hook's `permissionMode` is Grok's always-approve. Its auto
    /// mode is not: that one asks when its reviewer holds back.
    static func isAuto(mode: String?) -> Bool { mode == "bypassPermissions" }

    /// The whole list after a `todo_write`, from the result its `PostToolUse`
    /// carries: the call itself may name only what changed.
    static func tasks(_ result: Any?, previews: Bool) -> ClaudeTaskProgress? {
        guard let updated = (result as? [String: Any])?["TodosUpdated"] as? [String: Any] else { return nil }
        return ClaudeTranscriptReader.todoList(updated, previews: previews)
    }

    /// The card for a question its `PreToolUse` names; nil when one can't be
    /// read, so it is answered in Grok.
    static func question(call: String, input: [String: Any], at date: Date) -> ClaudePermission? {
        AgentKimi.question(call: call, input: input, at: date)
    }

    /// Whether a command ended badly: Grok says a tool failed only when it
    /// could not run it, so a command's own exit code tells the rest.
    static func commandFailed(_ result: Any?) -> Bool {
        guard let result = result as? [String: Any] else { return false }
        if let code = result["exit_code"] as? Int, code != 0 { return true }
        if result["timed_out"] as? Bool == true { return true }
        return result["signal"].map { !($0 is NSNull) } ?? false
    }

    // MARK: Keys

    /// The keys that answer Grok's prompt, nil for an answer it can't be
    /// given by keys. A permission takes Return for the yes it has picked and
    /// Ctrl-C for no. Of a question, a choice's number picks it: alone it
    /// moves on to the next question, or sends the answers after the last
    /// one; of a multiple choice it ticks it, and Return moves on. `z` starts
    /// a typed answer, alone or beside the ticks, which Return sends. `X` skips the card, and Grok goes
    /// on without an answer.
    static func keys(_ decision: ClaudeHookMessage.Decision, _ asked: ClaudePermission,
                     oneBurst: Bool = false) -> [ClaudeTypingStep]? {
        guard asked.asksQuestions else { return AgentHookKeys.grok(decision) }
        switch decision {
        case .deny: return [.keys([.letter("X")])]
        case .answer(let answers):
            return keyable(asked, oneBurst: oneBurst) ? questionKeys(answers, asked.questions, typed: !oneBurst) : nil
        default: return nil
        }
    }

    /// Whether the island can answer the request with keys at all in a
    /// terminal that adds a return to what it sends (Terminal): that return
    /// would answer the next question, so there a single question with one
    /// choice to pick.
    static func keyable(_ asked: ClaudePermission, oneBurst: Bool) -> Bool {
        guard asked.asksQuestions, oneBurst else { return true }
        guard asked.questions.count == 1, let question = asked.questions.first else { return false }
        return !question.multiSelect && (1...9).contains(question.options.count)
    }

    /// Each key in turn, as a person presses them.
    static let keyGap = 0.04

    private static func questionKeys(_ answers: [String: [String]], _ questions: [ClaudeQuestion],
                                     typed: Bool) -> [ClaudeTypingStep]? {
        guard !questions.isEmpty else { return nil }
        var steps: [ClaudeTypingStep] = []
        for (index, question) in questions.enumerated() {
            // The card opens the next question.
            if index > 0 { steps.append(.wait(0.3)) }
            let picked = (answers[question.question] ?? (questions.count == 1 && answers.count == 1 ? answers.values.first : nil))?
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
            let labels = question.options.map(\.label)
            let choices = Set(picked.compactMap { labels.firstIndex(of: $0) }).sorted()
            let own = picked.filter { !labels.contains($0) }
            // A tenth choice has no number, and Grok takes one typed answer.
            guard choices.allSatisfy({ $0 < 9 }), own.count <= 1, own.isEmpty || typed, !(choices.isEmpty && own.isEmpty),
                  question.multiSelect || choices.count + own.count == 1 else { return nil }
            for choice in choices {
                steps.append(.keys([.digit(choice + 1)]))
                if question.multiSelect { steps.append(.wait(keyGap)) }
            }
            if let own = own.first {
                // Of a multiple choice, it goes beside the ticks.
                steps += [.keys([.letter("z")]), .wait(0.2), .paste(own), .wait(0.1), .enter]
            } else if question.multiSelect {
                steps.append(.enter)
            }
        }
        return steps
    }
}
