// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Settings › Phone, notifications away from the computer, #214.
enum PhoneApprovalStrings {
    static let title = "Notifications away from the computer"
    static let hint = "When you step away, sessions that need you reach your phone in Telegram or Discord. From there you can also answer: allow, deny, reply or start a session. Everything here is off until you set it up."
    static let privacy = "These messages leave your computer. Each one holds the agent, the project and the request (the command, file names and a short diff, a question, a plan) and goes through the servers of the channel you pick: Telegram or Discord. /diff and /screen send more when you ask, and an agent can send a PDF or a text file it links. With Don’t send code on, a message holds only the agent, the project and the kind of request, and only a PDF can still come. Voice notes you send are heard on this computer."
    static let howTo = "How to set it up"
    static let guide = "https://openbar.run/phone"
    static func guide(_ anchor: String) -> URL { URL(string: guide + "#" + anchor)! }
    static let whenTitle = "When to send"
    static let telegramTitle = "Telegram"
    static let telegramHint = "Your own bot sends you each request with the island’s buttons. With threads, each session writes to you in its own thread; write there, or reply to its messages, to answer. /new starts a session."
    static let channelsTitle = "Discord webhook"
    static let remove = "Remove"
    static let removeConfirmTitle = "Remove %@?"
    static let removeConfirm = "Openbar stops sending there right away and deletes what it kept in your keychain for it."
    static let on = "On"
    static func channelHint(_ kind: AwayChannelKind) -> String {
        switch kind {
        case .discord: return "Posts to a Discord channel through its webhook, and edits the post once you answer. It only tells; the Discord bot above can take your answers too."
        }
    }
    static let step1 = "In Telegram, open BotFather and send /newbot."
    static let step2 = "Give the bot a name. BotFather replies with a token."
    static let step3 = "Paste the token here. Openbar keeps it in your keychain."
    static let openBotFather = "Open BotFather"
    static let tokenPlaceholder = "Bot token"
    static let useToken = "Connect"
    static let codeIntro = "Send this code to @%@ in Telegram, or scan it with your phone to open the chat with the code filled in."
    static let codeExpires = "The code works for 10 minutes."
    static let openInTelegram = "Open in Telegram"
    static let copyCode = "Copy code"
    static let cancel = "Cancel"
    static let linkPhone = "Link a phone"
    static let forgetBot = "Forget bot"
    static let botReady = "Bot @%@ is ready to link."
    static let linkedFormat = "Linked to %@ through @%@."
    static let sendTest = "Send a test message"
    static let unlink = "Unlink"
    static let unlinkConfirmTitle = "Unlink your phone?"
    static let unlinkConfirm = "Openbar stops sending and reading messages right away and removes the bot’s token from your keychain. The bot stays in Telegram; delete it in BotFather if you no longer need it."
    static let enable = "Send requests to my phone"
    static let awayAfter = "Send after"
    static let awayMinutes = "%d min without input"
    static let awayHint = "Messages also go out as soon as the screen locks."
    static let sendAlways = "Send even while I’m at the computer"
    static let quietHint = "The island’s quiet hours and muted folders apply here too: nothing comes from a muted folder, and in quiet hours messages arrive without a sound."
    static let hideCode = "Don’t send code"
    static let hideCodeHint = "Messages carry only the agent, the project and the kind of request; /diff and /screen send nothing, and only a PDF an agent links can still come. Allow and Deny still work."
    static let eventsTitle = "Tell me when a session"
    static func event(_ event: AwayEvent) -> String {
        switch event {
        case .permission: return "Needs permission"
        case .question: return "Asks a question"
        case .finished: return "Finishes a turn"
        case .error: return "Stops on an error"
        case .limit: return "Hits a plan limit"
        case .continued: return "Continued after the limit"
        }
    }
    static let feed = "Keep me posted on what each session is doing (its words in its thread, or a card without threads)"
    static let threadsOn = "Each session gets its own thread in the chat with the bot."
    static let threadsOff = "Turn on Threaded Mode in BotFather’s app (your bot, then Bot Settings) to give each session its own thread."
    static let screenshots = "Screenshots on request (/screen)"
    static let screenshotsHint = "The bot sends a screenshot of this Mac’s screen when you ask for one with /screen."
    static let keychainLabel = "Openbar Telegram bot"

    // MARK: Discord's webhook (#214)

    static func channelIncomplete(_ kind: AwayChannelKind) -> String {
        switch kind {
        case .discord: return "This webhook’s address isn’t in this Mac’s keychain. Remove it and use the Discord bot above."
        }
    }
    static func channelFailed(_ kind: AwayChannelKind) -> String {
        "The last message to \(kind.title) didn’t go through. Check the address and that this computer is online."
    }

    /// The session page's list of answers from the phone.
    static let answeredTitle = "From your phone"

    static func verdict(_ verdict: ClaudePhoneAnswer.Verdict) -> String {
        switch verdict {
        case .allowed: return "Allowed"
        case .always: return "Always allowed"
        case .denied: return "Denied"
        case .planApproved: return "Plan approved"
        case .keptPlanning: return "Kept planning"
        case .answered: return "Answered"
        case .skipped: return "Skipped"
        }
    }

    static let invalidToken = "That isn’t a working bot token. Copy the whole token BotFather sent."
    static let keychainFailed = "Openbar couldn’t save the token in your keychain."
    static let blocked = "Telegram won’t deliver to your chat: the bot was stopped or blocked there. Open the bot’s chat and press Start or Restart bot."
    static let tokenUnreadable = "Openbar couldn’t read the bot’s token from your keychain. Press Forget bot, then paste the token again."
    static let offline = "Can’t reach Telegram right now. Openbar keeps trying."
    static let conflict = "Something else is reading this bot’s messages: a webhook, or Openbar on another computer. Use a separate bot for each computer."
    static let revoked = "Telegram no longer accepts this bot’s token. Unlink and set the bot up again."
    static let codeExpired = "The code expired. Make a new one."
    static let tooManyTries = "Too many wrong codes were sent to the bot. Make a new one."
    static let pickTheRest = "Saved. Pick answers for the other questions, then tap Send."

    // MARK: Discord's bot (#497)

    static let discordTitle = "Discord"
    static let discordHint = "Your own Discord bot works like the Telegram one: each session writes to you in its own thread, with the island’s buttons. Write there to answer. /new starts a session."
    static let discordStep1 = "In Discord’s Developer Portal, make a New Application, open Bot and press Reset Token."
    static let discordStep2 = "On the same page, turn on Message Content Intent."
    static let discordStep3 = "Paste the token here. Openbar keeps it in your keychain."
    static let openDeveloperPortal = "Open the Developer Portal"
    static let developerPortal = "https://discord.com/developers/applications"
    static let addToServer = "Add to server"
    static let discordBotReady = "Bot %@ is ready to link. Add it to your server first."
    static let discordCodeIntro = "Add %@ to your server, then send this code in the channel where your sessions should go, or in a DM to the bot."
    static let discordLinkedFormat = "Linked to %@ through %@."
    static let discordThreadsOn = "Each session gets its own private thread in the linked channel."
    static let discordThreadsOff = "Linked in a DM, which has no threads: sessions share the chat. Link a server’s channel to give each session its own thread."
    static let discordShared = "Other people on this server can see the linked channel. Session threads are private, but the bot’s other messages aren’t. Use a server only you are on to keep it all to yourself."
    static let discordLink = "Link a channel"
    static let discordUnlinkTitle = "Unlink Discord?"
    static let discordUnlinkConfirm = "Openbar stops sending and reading messages right away and removes the bot’s token from your keychain. The bot stays on your server; remove it there, or delete the application in the Developer Portal, if you no longer need it."
    static let discordEnable = "Send requests to Discord"
    static let webhookReplaced = "The Discord bot above replaces this webhook: while the bot is linked, nothing is posted here."
}

/// What Settings and the phone say about one channel's bot (#497):
/// Telegram's words as before, Discord's own.
struct PhoneChannelText {
    let invalidToken: String
    let offline: String
    let revoked: String
    let blocked: String
    let conflict: String
    let keychainLabel: String

    /// A problem the channel reports, in a line Settings shows.
    func problem(_ code: String) -> String {
        switch code {
        case PhoneProblem.intentOff:
            return "Turn on Message Content Intent on your application’s Bot page in the Developer Portal. Without it the bot can’t read what you write."
        case PhoneProblem.missingAccess:
            return "The bot is missing a permission in the linked channel. Press Add to server again, or give the bot access to that channel."
        case PhoneProblem.sharedChannel:
            return "Another computer posts to this channel with the same bot. Give each computer its own channel, or its own bot."
        default:
            return "Something on the bot’s side isn’t set up right (\(code))."
        }
    }

    static let telegram = PhoneChannelText(
        invalidToken: PhoneApprovalStrings.invalidToken, offline: PhoneApprovalStrings.offline,
        revoked: PhoneApprovalStrings.revoked, blocked: PhoneApprovalStrings.blocked,
        conflict: PhoneApprovalStrings.conflict, keychainLabel: PhoneApprovalStrings.keychainLabel)

    static let discord = PhoneChannelText(
        invalidToken: "That isn’t a working bot token. Copy the token from your application’s Bot page in the Developer Portal.",
        offline: "Can’t reach Discord right now. Openbar keeps trying.",
        revoked: "Discord no longer accepts this bot’s token. Unlink and set the bot up again.",
        blocked: "Discord won’t deliver to the linked channel: the bot can’t see it any more. Add the bot to the server again, or unlink and link another channel.",
        conflict: PhoneApprovalStrings.conflict,
        keychainLabel: "Openbar Discord bot")
}

extension PhoneChannel {
    var text: PhoneChannelText {
        switch kind {
        case .telegram: return .telegram
        case .discord: return .discord
        }
    }
}
