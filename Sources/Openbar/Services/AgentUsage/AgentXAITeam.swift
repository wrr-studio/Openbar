// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// An xAI API team's money (#602, xai_team.rs on Windows and Linux): the
/// prepaid credit it has left and what it was invoiced of its monthly
/// spending limit, asked of xAI's Management API with a management key the
/// person made and pasted. The bill of `api.x.ai`, apart from a SuperGrok
/// plan, which Grok CLI answers for itself (`AgentGrokServer`).
///
/// The key names its team (`/auth/management-keys/validation`), so nobody
/// has to look an id up. The balance is a ledger that xAI settles when a
/// month closes (`prepaid/balance`): what this month has taken from it is in
/// the preview of its invoice, along with the limit. Both keep what the team
/// has as a negative number of cents. See
/// https://docs.x.ai/developers/rest-api-reference/management/billing.
///
/// The key is kept in the keychain, never in the preferences, and is sent
/// to `management-api.x.ai` alone.
enum AgentXAITeam {
    static let api = "https://management-api.x.ai"
    /// The window of what the team is invoiced, of its spending limit.
    static let spending = "grok.spending"
    /// Longer than any key xAI makes; what is longer was not a key.
    static let keyMaximum = 512
    static let timeout: TimeInterval = 20

    enum Failure: Error, Equatable {
        /// Added once, and not in the keychain any more.
        case noKey
        /// xAI does not know the key: mistyped, deleted, or one for the models.
        case invalidKey
        /// The key may not read the team's billing.
        case notAllowed
        /// The key is for a whole organization, which names no team.
        case organization
        case refused
        case unreachable
        /// The keychain is locked, or did not let the app in: the key is there.
        case locked
        /// The keychain would not keep the key.
        case notStored
        /// The keychain would not let go of the key, so it is still there.
        case notRemoved

        /// One that a later check may not meet again, so the last reading stands.
        var passing: Bool { self == .refused || self == .unreachable || self == .locked }
    }

    struct Reading: Equatable {
        /// Prepaid credit left, in US dollars.
        let credit: Double
        /// The balance without what this month took from it: xAI did not tell.
        let creditIsPosted: Bool
        /// What the team was invoiced this month, of its spending limit.
        let spending: AgentLimitWindow?
        let observedAt: Date
    }

    /// What a GET brought back: its status and JSON, or nil when nothing came.
    typealias Get = (String) -> (status: Int, body: Any?)?

    /// Money moves slowly and nobody says how often xAI may be asked: every
    /// five minutes while the page shows, every half hour otherwise, and less
    /// often after failures. One that only the person can fix waits for them,
    /// looking again twice a day in case they fixed it at xAI.
    static func interval(after failure: Failure?, repeated: Int = 1, pageVisible: Bool) -> TimeInterval {
        guard let failure else { return pageVisible ? 300 : 1800 }
        // The person may unlock it any moment, and looking asks xAI nothing.
        if failure == .locked { return 300 }
        return failure.passing ? min(1800, 300 * Double(1 << min(3, max(0, repeated - 1)))) : 43_200
    }

    /// The key in what was pasted, or nil when it can't be one: it goes in a
    /// header, so nothing but visible ASCII.
    static func cleanKey(_ pasted: String) -> String? {
        let key = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= keyMaximum, key.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { return nil }
        return key
    }

    /// Whole cents, as text or a number; nil for anything else, so an answer
    /// that can't be read is never told as $0.00.
    private static func cents(_ value: Any?) -> Double? {
        guard let value else { return nil }
        let inner: Any? = (value as? [String: Any]).map { $0["val"] } ?? value
        let number: Double?
        if let text = inner as? String {
            number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines))
        } else if let raw = inner as? NSNumber, CFGetTypeID(raw) != CFBooleanGetTypeID() {
            number = raw.doubleValue
        } else {
            number = nil
        }
        return number.flatMap { $0.isFinite ? $0 : nil }
    }

    static func failure(status: Int) -> Failure? {
        switch status {
        case 200..<300: return nil
        case 401: return .invalidKey
        case 403, 404: return .notAllowed
        default: return .refused
        }
    }

    private static func ask(_ get: Get, _ path: String) -> Result<Any?, Failure> {
        guard let answer = get(path) else { return .failure(.unreachable) }
        if let failure = failure(status: answer.status) { return .failure(failure) }
        return .success(answer.body)
    }

    /// The team a key is for. Its id goes into a path, so it is made of
    /// nothing that would change one.
    static func team(_ answer: Any?) -> Result<String, Failure> {
        let answer = answer as? [String: Any] ?? [:]
        func text(_ key: String) -> String? {
            let text = (answer[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return text?.isEmpty == false ? text : nil
        }
        if text("scope") == "SCOPE_ORGANIZATION" { return .failure(.organization) }
        guard let id = text("scopeId") ?? text("teamId"), id.utf8.allSatisfy({ byte in
            (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
                || byte == 0x2D || byte == 0x5F
        }) else { return .failure(.refused) }
        return .success(id)
    }

    /// The first moment of the month after the invoice's, in UTC.
    private static func monthEnd(_ cycle: Any?) -> Date? {
        guard let cycle = cycle as? [String: Any],
              let year = (cycle["year"] as? NSNumber)?.intValue, (1...9999).contains(year),
              let month = (cycle["month"] as? NSNumber)?.intValue, (1...12).contains(month) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: DateComponents(year: month == 12 ? year + 1 : year, month: month == 12 ? 1 : month + 1, day: 1))
    }

    /// The balance, less what this month took from it, and what the month was
    /// invoiced of the limit. The limit counts use, so tax stays out of it.
    static func reading(balance: Any?, invoice: Any?, now: Date) -> Result<Reading, Failure> {
        guard let total = cents((balance as? [String: Any])?["total"]) else { return .failure(.refused) }
        let posted = -total
        let invoice = invoice as? [String: Any]
        let core = invoice?["coreInvoice"] as? [String: Any]
        let used: Double? = core.flatMap { core in
            // Left out while the month took none.
            guard let value = core["prepaidCreditsUsed"], !(value is NSNull) else { return 0 }
            return cents(value).map { abs($0) }
        }
        let invoiced = core.flatMap { cents($0["amountBeforeVat"]) ?? cents($0["amountAfterVat"]) }
        let limit = cents(invoice?["effectiveSpendingLimit"])
        var spending: AgentLimitWindow?
        if let invoiced, let limit {
            spending = .spending(id: Self.spending, used: invoiced / 100, limit: limit / 100, resetsAt: nil)
            // xAI names the month, not the hour it turns: an estimate.
            if let end = monthEnd(invoice?["billingCycle"]), end > now { spending?.estimatedResetsAt = end }
        }
        return .success(Reading(credit: max(0, posted - (used ?? 0)) / 100, creditIsPosted: used == nil,
                                spending: spending, observedAt: now))
    }

    /// The key's team, its balance, and this month's invoice so far. Without
    /// the right to see the invoice the balance still counts, as it was
    /// posted; an invoice that did not come at all would overstate it, so
    /// that check failed.
    static func check(_ get: Get, now: () -> Date) -> Result<Reading, Failure> {
        let team: String
        switch ask(get, "/auth/management-keys/validation").flatMap(Self.team) {
        case .success(let id): team = id
        case .failure(let failure): return .failure(failure)
        }
        let billing = "/v1/billing/teams/\(team)"
        let balance: Any?
        switch ask(get, "\(billing)/prepaid/balance") {
        case .success(let body): balance = body
        case .failure(let failure): return .failure(failure)
        }
        let invoice: Any?
        switch ask(get, "\(billing)/postpaid/invoice/preview") {
        case .success(let body): invoice = body
        case .failure(let failure) where failure.passing: return .failure(failure)
        case .failure: invoice = nil
        }
        return reading(balance: balance, invoice: invoice, now: now())
    }

    /// Asks xAI with `key`. Blocks its caller: run it on a work queue.
    static func check(key: String, now: @escaping () -> Date = Date.init) -> Result<Reading, Failure> {
        let base = address
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        // The key goes nowhere but where it was sent: a redirect is an answer.
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return check({ path in
            guard let url = URL(string: base + path) else { return nil }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let answered = DispatchSemaphore(value: 0)
            let box = Answer()
            let task = session.dataTask(with: request) { data, response, _ in
                if let status = (response as? HTTPURLResponse)?.statusCode {
                    box.value = (status, data.flatMap { try? JSONSerialization.jsonObject(with: $0, options: .fragmentsAllowed) })
                }
                answered.signal()
            }
            task.resume()
            guard answered.wait(timeout: .now() + timeout + 5) == .success else {
                task.cancel()
                return nil
            }
            return box.value
        }, now: now)
    }

    /// Written before the wait's signal and read after it.
    private final class Answer: @unchecked Sendable {
        var value: (status: Int, body: Any?)?
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    /// Development builds only: a stand-in Management API for tests
    /// (`OPENBAR_XAI_TEST_API`), on this Mac alone.
    private static var address: String {
        #if OPENBAR_DEVELOPMENT
        if let test = ProcessInfo.processInfo.environment["OPENBAR_XAI_TEST_API"], test.hasPrefix("http://127.0.0.1:") { return test }
        #endif
        return api
    }

    // MARK: The key

    /// How the key is named in the keychain, as Windows and Linux name it.
    static let secretName = "xai-management"
    static let secretLabel = "Openbar xAI management key"

    /// Whether a key was added; the key itself is in the keychain.
    static func isAdded(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.notchAgentsGrokTeam)
    }

    /// The key, from the keychain. Its own window comes up only when the
    /// person is `asking`, and then waits for them: never on the main thread.
    static func storedKey(asking: Bool) -> Result<String, Failure> {
        #if OPENBAR_DEVELOPMENT
        // Development builds only: a stand-in key, which never reaches the keychain.
        if let test = ProcessInfo.processInfo.environment["OPENBAR_XAI_TEST_KEY"].flatMap(cleanKey) { return .success(test) }
        #endif
        return key(KeychainSecret.look(secretName, asking: asking))
    }

    static func key(_ answer: KeychainSecret.Answer) -> Result<String, Failure> {
        switch answer {
        case .found(let secret): return cleanKey(secret).map { .success($0) } ?? .failure(.noKey)
        case .missing: return .failure(.noKey)
        case .locked: return .failure(.locked)
        }
    }

    static func store(_ key: String) -> Bool { KeychainSecret.write(key, secretName, label: secretLabel) }

    static func forgetKey() -> Bool { KeychainSecret.delete(secretName) }
}

/// Why Grok's limits and money show or don't, for Settings and the card (#602).
struct AgentGrokStatus: Equatable {
    struct Team: Equatable {
        /// A key was added and not removed.
        var added = false
        var checking = false
        var checkedAt: Date?
        var failure: AgentXAITeam.Failure?
    }

    /// Grok CLI is being asked for the plan.
    var checking = false
    /// When it last answered.
    var checkedAt: Date?
    /// The last plan check's failure, until one succeeds.
    var failure: AgentGrokServer.Failure?
    /// The xAI API team whose management key the person added.
    var team = Team()

    /// Someone who only has an xAI API team, and no Grok CLI to ask for a
    /// plan, gets Grok's limits card once the team has a limit.
    var teamAlone: Bool { team.added && failure == .missing }
}
