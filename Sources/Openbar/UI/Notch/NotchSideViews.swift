// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The closed island standing on a left or right edge ("Totem", as on Windows
/// and Linux): what it shows stacked down its middle, NotchSideLayout's room
/// from the outline across and clear of the shape's ends along it. Sessions
/// stand as one figure each, moving with their phase.
enum NotchSideContent {
    /// Figures stacked at most; the rest show as "+n".
    static let figuresShown = 3
    static let moreLength: CGFloat = 18
    static let markSize: CGFloat = 16
    static let coverSide: CGFloat = 28
    static let barsHeight: CGFloat = 14
    static let markLength: CGFloat = 16
    static let dot: CGFloat = 9

    /// The sessions the strip stands up for, most pressing first: waiting,
    /// at work, stopped by a limit, done. Idle and hidden ones stay out.
    static func sessions(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        func rank(_ session: ClaudeSession) -> Int {
            session.phase.isWaiting ? 0 : NotchClaudeSessionsSupport.asks(session) ? 1 : session.phase.isActive ? 2
                : session.phase == .limited ? 3 : 4
        }
        return sessions.enumerated()
            .filter { $0.element.phase != .idle && $0.element.quiet?.mode != .hide }
            .sorted { rank($0.element) != rank($1.element) ? rank($0.element) < rank($1.element) : $0.offset < $1.offset }
            .map(\.element)
    }

    /// What the strip stacks, as a key: a session joining, leaving or changing
    /// its place animates the strip (NotchSideClosedView.arrival).
    static func stackKey(_ all: [ClaudeSession]) -> [String] {
        let list = sessions(all)
        return list.prefix(figuresShown).map { "\($0.id)" } + markGroups(list).map(\.id) + ["\(list.count)"]
    }

    /// A figure joins the stack growing out of nothing and fading in, from
    /// its feet, and leaves the same way back.
    static let figureTransition: AnyTransition = .asymmetric(
        insertion: .scale(scale: 0.2, anchor: .bottom).combined(with: .opacity),
        removal: .scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))

    /// Each agent's sessions in one group, waiting ones, ones that ended on a
    /// question (#658) and stopped ones in their own, for figures off.
    struct MarkGroup: Identifiable {
        let id: String
        let provider: ClaudeSessionProvider
        let phase: ClaudeSessionPhase
        var count: Int
    }

    static func markGroups(_ list: [ClaudeSession]) -> [MarkGroup] {
        var groups: [MarkGroup] = []
        for session in list {
            let asks = NotchClaudeSessionsSupport.asks(session)
            let key = session.phase.isWaiting ? "waiting" : asks ? "asking" : session.phase == .limited ? "limited"
                : session.provider.rawValue
            if let index = groups.firstIndex(where: { $0.id == key }) { groups[index].count += 1 }
            else { groups.append(MarkGroup(id: key, provider: session.provider, phase: asks ? .waitingInput : session.phase, count: 1)) }
        }
        return groups
    }

    /// A session's figure box in a strip of `frame` on a display of `scale`.
    static func figure(_ session: ClaudeSession, kept: [String: String], frame: NotchSideLayout.Frame,
                       scale: CGFloat) -> (size: CGSize, pixel: CGFloat, origin: CGPoint) {
        NotchClawdSprite.sideBox(NotchClaudeSessionsSupport.costume(for: session, kept: kept),
                                 character: session.provider.character, inner: frame.inner, pixel: frame.pixel, scale: scale)
    }

    /// What the upright strip stacks for `activity`, or, with none, for what rests in it.
    static func lengths(activity: NotchCompactActivity?, idle: NotchIdleContent, geometry: NotchGeometry,
                        figures: NotchSideFigures) -> [CGFloat] {
        let frame = NotchSideLayout.frame(geometry: geometry)
        let reading = (frame.text * NotchSideLayout.line).rounded(.up)
        switch activity {
        case .sessions:
            let list = sessions(ClaudeSessionService.shared.sessions)
            if figures == .off || list.isEmpty {
                return Array(repeating: markSize + 3 + reading, count: max(1, markGroups(list).count))
            }
            let kept = ClaudeSessionService.shared.costumes
            var lengths = list.prefix(figuresShown).map { figure($0, kept: kept, frame: frame, scale: geometry.scale).size.height }
            if list.count > figuresShown { lengths.append(moreLength) }
            return lengths
        case .music: return [min(coverSide, frame.inner), barsHeight]
        case .timer:
            let timer = NotchTimerService.shared
            let text = NotchTimerSupport.compactText(for: timer.session, at: timer.now, locale: Locale(identifier: L10n.shared.language.rawValue))
            return [markLength, NotchSideLayout.readingLength(text, size: frame.text)]
        case .calendar:
            let text = NotchCalendarService.shared.countdown.map {
                NotchCalendarSupport.countdownText(until: $0.target, now: Date())
            } ?? "00:00"
            return [dot, NotchSideLayout.readingLength(text, size: frame.text)]
        case .agents: return [markLength, reading * 2]
        case .some: return [markLength, reading]
        case nil:
            switch idle {
            case .battery: return [min(18, frame.inner), reading]
            case .music: return [min(26, frame.inner), barsHeight]
            case .agents: return [14, reading]
            case .none: return []
            }
        }
    }

    /// The upright strip's size on screen.
    static func size(activity: NotchCompactActivity?, idle: NotchIdleContent, geometry: NotchGeometry,
                     figures: NotchSideFigures) -> CGSize {
        NotchSideLayout.stackSize(lengths(activity: activity, idle: idle, geometry: geometry, figures: figures),
                                  geometry: geometry)
    }
}

/// Drags the closed island up or down its side edge; the place is saved as it ends.
struct NotchSideDrag: ViewModifier {
    @ObservedObject var service: NotchService
    @State private var start: (y: CGFloat, offset: CGFloat)?

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged { _ in
                    let y = NSEvent.mouseLocation.y
                    let geometry = service.geometry
                    if start == nil { start = (y, geometry.sideOffset) }
                    guard let start else { return }
                    let room = max(1, geometry.sideArea.height - geometry.restingSize(showsContent: false).width)
                    service.sideDragMoved = true
                    service.moveAlongSide(to: start.offset + (start.y - y) / room, save: false)
                }
                .onEnded { _ in
                    start = nil
                    service.moveAlongSide(to: service.geometry.sideOffset, save: true)
                    // The release that ends a drag is not a click.
                    DispatchQueue.main.async { service.sideDragMoved = false }
                })
    }
}

/// Items stacked down the strip's middle with the frame's room around them.
struct NotchSideStack<Content: View>: View {
    let size: CGSize
    let frame: NotchSideLayout.Frame
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: frame.gap) { content() }
            .frame(maxWidth: frame.inner + NotchSideLayout.across)
            .padding(.vertical, frame.end)
            .frame(width: size.width, height: size.height)
    }
}

/// A reading standing in lines down the strip, "12:34" as 12 over 34, shrunk to fit.
struct NotchSideReading: View {
    let text: String
    let size: CGFloat
    let width: CGFloat
    var tint: Color = .white

    var body: some View {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let font = NotchSideLayout.fittedSize(text, size: size, width: width)
        VStack(spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                Text(part).font(.system(size: font, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                    .frame(height: (font * NotchSideLayout.line).rounded(.up))
            }
        }
        .foregroundStyle(tint)
        .accessibilityHidden(true)
    }
}

/// The closed island on a side edge: the strip of the activity shown, the
/// chooser beside it while the pointer is on it, or what rests there.
struct NotchSideClosedView: View {
    @ObservedObject var service: NotchService
    @ObservedObject private var music = NotchMusicService.shared
    @ObservedObject private var sessions = ClaudeSessionService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The pointer on the strip swells it a little; what it shows grows with
    /// it, on the same spring as the shape, rather than jumping to its place.
    static let pulse: CGFloat = 1.06

    /// A figure joining or leaving, or the strip's length changing with it,
    /// moves on the spring the shape grows on, so what is already there
    /// slides to its new place and a new figure pops in instead of appearing.
    static let arrival = Animation.spring(duration: NotchMotion.growingWidth.duration, bounce: 0.22)

    var body: some View {
        content
            .scaleEffect(service.hoverEmphasized && !service.showsCompactActivityPicker ? Self.pulse : 1)
            .animation(reduceMotion ? nil : .spring(duration: NotchMotion.steadyWidth.duration, bounce: 0.2),
                       value: service.hoverEmphasized)
            .animation(reduceMotion ? nil : Self.arrival, value: NotchSideContent.stackKey(sessions.sessions))
    }

    @ViewBuilder private var content: some View {
        let geometry = service.geometry
        if service.showsCompactActivityPicker, let activity = service.compactActivity {
            NotchSidePicker(service: service, activity: activity)
        } else if let activity = service.compactActivity {
            strip(activity, size: NotchSideContent.size(activity: activity, idle: service.idleContent, geometry: geometry,
                                                        figures: NotchSideFigures.current()))
        } else {
            NotchSideResting(service: service,
                             size: NotchSideContent.size(activity: nil, idle: service.idleContent, geometry: geometry,
                                                         figures: NotchSideFigures.current()))
        }
    }

    @ViewBuilder func strip(_ activity: NotchCompactActivity, size: CGSize) -> some View {
        NotchSideStrip(service: service, activity: activity, size: size)
    }
}

/// One activity's upright strip, as large as its stack; the hover pulse
/// draws it a little larger, its content scaled along.
struct NotchSideStrip: View {
    @ObservedObject var service: NotchService
    let activity: NotchCompactActivity
    let size: CGSize

    var body: some View {
        let geometry = service.geometry
        let frame = NotchSideLayout.frame(length: size.height, depth: size.width, geometry: geometry, scale: geometry.scale)
        Button { if !service.sideDragMoved { service.openActivity(activity.module) } } label: {
            NotchSideStack(size: size, frame: frame) {
                switch activity {
                case .sessions: NotchSideSessions(geometry: geometry, frame: frame)
                case .music: NotchSideMusic(frame: frame)
                case .timer: NotchSideTimer(frame: frame)
                case .calendar: NotchSideCalendar(frame: frame)
                case .agents: NotchSideAgents(frame: frame)
                default: NotchSideGeneric(activity: activity, frame: frame)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(NotchSideDrag(service: service))
        .accessibilityLabel(activity.module.title(L10n.shared.language))
    }
}

struct NotchSideSessions: View {
    let geometry: NotchGeometry
    let frame: NotchSideLayout.Frame
    @ObservedObject private var sessions = ClaudeSessionService.shared
    @AppStorage(DefaultsKey.notchSideFigures) private var figures = NotchSideFigures.moving.rawValue

    var body: some View {
        let list = NotchSideContent.sessions(sessions.sessions)
        let mode = NotchSideFigures(rawValue: figures) ?? .moving
        let reading = (frame.text * NotchSideLayout.line).rounded(.up)
        if mode == .off || list.isEmpty {
            ForEach(NotchSideContent.markGroups(list)) { group in
                VStack(spacing: 3) {
                    if group.phase.isWaiting {
                        Image(systemName: group.id == "asking" ? NotchSentenceFit.mark : "hand.raised.fill")
                            .font(.system(size: 13, weight: .semibold))
                    } else if group.phase == .limited {
                        Image(systemName: "gauge.with.dots.needle.100percent").font(.system(size: 13, weight: .semibold))
                    } else {
                        NotchSessionAgentGlyph(provider: group.provider, size: min(frame.inner, NotchSideContent.markSize),
                                               working: group.phase.isActive)
                    }
                    Text("\(group.count)").font(.system(size: frame.text, weight: .semibold)).monospacedDigit()
                        .frame(height: reading)
                }
                .frame(height: NotchSideContent.markSize + 3 + reading)
                .foregroundStyle(group.phase.tint(for: group.provider))
                .transition(NotchSideContent.figureTransition)
            }
        } else {
            ForEach(list.prefix(NotchSideContent.figuresShown)) { session in
                let box = NotchSideContent.figure(session, kept: sessions.costumes, frame: frame, scale: geometry.scale)
                NotchClawd(costume: NotchClaudeSessionsSupport.costume(for: session, kept: sessions.costumes),
                           character: session.provider.character,
                           motion: NotchClaudeSessionsSupport.motion(session, now: Date()),
                           seed: ClawdCostume.seed(session.id), since: session.phaseSince,
                           cheer: NotchClaudeSessionsSupport.cheer(session), bubbles: false,
                           size: box.size, fit: (box.pixel, box.origin), still: mode == .still)
                    .background {
                        // A session that waits, or asks something, glows amber behind its figure.
                        if session.phase.isWaiting || NotchClaudeSessionsSupport.asks(session) {
                            NotchSideGlow(tint: ClaudeSessionPhase.waitingPermission.tint)
                                .padding(-4)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if session.phase == .finished, !NotchClaudeSessionsSupport.asks(session) {
                            // Amber when the turn left something open (#404).
                            Circle().fill((session.handoff?.openCount ?? 0) > 0
                                          ? NotchSessionHandoffBlock.amber : session.phase.tint)
                                .frame(width: 6, height: 6)
                                .overlay(Circle().strokeBorder(.black, lineWidth: 1.5).padding(-1.5))
                                .offset(x: 1)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .transition(NotchSideContent.figureTransition)
            }
            if list.count > NotchSideContent.figuresShown {
                Text("+\(list.count - NotchSideContent.figuresShown)")
                    .contentTransition(.numericText())
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 5).padding(.vertical, 3)
                    .background(Capsule().fill(.white.opacity(0.1)))
                    .frame(height: NotchSideContent.moreLength)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
    }
}

/// Amber behind a waiting figure, breathing unless Reduce Motion is on.
struct NotchSideGlow: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [tint.opacity(0.45), tint.opacity(0)], center: .center, startRadius: 0, endRadius: 22))
            .scaleEffect(bright ? 1.06 : 0.92)
            .opacity(bright ? 1 : 0.55)
            .onAppear {
                guard !reduceMotion else { bright = true; return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { bright = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct NotchSideMusic: View {
    let frame: NotchSideLayout.Frame
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        let side = min(NotchSideContent.coverSide, frame.inner)
        Group {
            if let artwork = music.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: side * 0.5, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.12))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
        NotchLiveEqualizerBars(isPlaying: music.playback?.isPlaying == true, bars: 4, barWidth: 2.5,
                               height: NotchSideContent.barsHeight, tint: music.artworkTint?.color ?? .white)
            .frame(height: NotchSideContent.barsHeight)
    }
}

struct NotchSideTimer: View {
    let frame: NotchSideLayout.Frame
    @ObservedObject private var timer = NotchTimerService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let text = NotchTimerSupport.compactText(for: timer.session, at: timer.now, locale: Locale(identifier: l10n.language.rawValue))
        Image(systemName: timer.session.completed ? "checkmark.circle"
              : timer.session.isPaused ? "pause.circle" : timer.session.countsUp ? "stopwatch" : "timer")
            .font(.system(size: 14, weight: .semibold))
            .frame(height: NotchSideContent.markLength)
        NotchSideReading(text: text, size: frame.text, width: frame.inner)
    }
}

struct NotchSideCalendar: View {
    let frame: NotchSideLayout.Frame
    @ObservedObject private var calendar = NotchCalendarService.shared

    var body: some View {
        if let countdown = calendar.countdown {
            Circle().fill(countdown.event.color.color).frame(width: NotchSideContent.dot, height: NotchSideContent.dot)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                NotchSideReading(text: NotchCalendarSupport.countdownText(until: countdown.target, now: context.date),
                                 size: frame.text, width: frame.inner,
                                 tint: countdown.ongoing ? countdown.event.color.color : .white)
            }
        }
    }
}

struct NotchSideAgents: View {
    let frame: NotchSideLayout.Frame
    @ObservedObject private var usage = AgentUsageService.shared
    @AppStorage(DefaultsKey.notchAgentsReadout) private var readout = NotchAgentReadout.elapsed.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitDisplay) private var display = NotchAgentLimitDisplay.remaining.rawValue
    @AppStorage(DefaultsKey.notchAgentsLimitFocus) private var focus = NotchAgentLimitFocus.mostUsed.rawValue

    var body: some View {
        let working = AgentProvider.allCases.filter { provider in usage.snapshot.live.contains { $0.provider == provider } }
        HStack(spacing: 1) {
            ForEach(working.prefix(2)) { NotchAgentGlyph(provider: $0, size: min(12, frame.inner / 2)) }
        }
        .frame(height: NotchSideContent.markLength)
        TimelineView(.periodic(from: .now, by: 1)) { context in
            NotchSideReading(text: NotchAgentSupport.stripReading(usage.snapshot,
                                                                  readout: NotchAgentReadout(rawValue: readout) ?? .elapsed,
                                                                  display: NotchAgentLimitDisplay(rawValue: display) ?? .remaining,
                                                                  focus: NotchAgentLimitFocus(rawValue: focus) ?? .mostUsed,
                                                                  now: context.date),
                             size: frame.text, width: frame.inner, tint: working.first?.tint ?? .white)
        }
    }
}

/// An activity without a side layout of its own: its symbol, centred.
struct NotchSideGeneric: View {
    let activity: NotchCompactActivity
    let frame: NotchSideLayout.Frame

    var body: some View {
        SymbolImage(activity.module.symbol).font(.system(size: 14, weight: .semibold))
            .frame(height: NotchSideContent.markLength)
        Color.clear.frame(height: (frame.text * NotchSideLayout.line).rounded(.up))
    }
}

/// What rests in the island on a side edge: the battery, the cover and its
/// bars, or the agents' allowance; nothing at all.
struct NotchSideResting: View {
    @ObservedObject var service: NotchService
    let size: CGSize
    @ObservedObject private var music = NotchMusicService.shared
    @AppStorage(DefaultsKey.notchLowBatteryTint) private var lowBatteryTint = false
    @AppStorage(DefaultsKey.notchLowBatteryThreshold) private var lowBatteryThreshold = NotchSupport.defaultLowBatteryThreshold
    @AppStorage(DefaultsKey.notchLowBatteryEarly) private var earlyBatteryWarning = false
    @AppStorage(DefaultsKey.notchLowBatteryEarlyThreshold) private var earlyBatteryThreshold = NotchSupport.defaultEarlyBatteryThreshold

    var body: some View {
        let geometry = service.geometry
        let frame = NotchSideLayout.frame(length: size.height, depth: size.width, geometry: geometry, scale: geometry.scale)
        let reading = (frame.text * NotchSideLayout.line).rounded(.up)
        let tint = NotchRestingBattery.tint(for: service.power, tint: lowBatteryTint, threshold: lowBatteryThreshold,
                                            early: earlyBatteryWarning, earlyThreshold: earlyBatteryThreshold)
        Button { if !service.sideDragMoved { service.toggle() } } label: {
            NotchSideStack(size: size, frame: frame) {
                switch service.idleContent {
                case .battery:
                    Image(systemName: NotchRestingBattery.symbol(for: service.power))
                        .font(.system(size: 13)).foregroundStyle(tint)
                        .frame(height: min(18, frame.inner))
                    if let percent = service.power.chargePercent {
                        Text("\(percent)")
                            .font(.system(size: NotchSideLayout.fittedSize("\(percent)", size: frame.text, width: frame.inner),
                                          weight: .medium))
                            .monospacedDigit().foregroundStyle(tint).frame(height: reading)
                    }
                case .music:
                    let side = min(26, frame.inner)
                    if let artwork = music.artwork {
                        Image(nsImage: artwork).resizable().scaledToFill().frame(width: side, height: side)
                            .clipShape(RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
                    } else { Color.clear.frame(width: side, height: side) }
                    NotchLiveEqualizerBars(isPlaying: music.playback?.isPlaying == true, bars: 4, barWidth: 2.5,
                                           height: NotchSideContent.barsHeight, tint: music.artworkTint?.color ?? .white)
                        .frame(height: NotchSideContent.barsHeight)
                case .agents:
                    NotchAgentRestingWing(leading: true).frame(height: 14)
                    NotchAgentRestingWing(leading: false).frame(height: reading)
                case .none:
                    EmptyView()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(NotchSideDrag(service: service))
        .accessibilityLabel(FeatureStrings.notch(L10n.shared.language).open)
    }
}

/// Two or more activities with the pointer on the island: the strip stays
/// against the edge where it stood and the choices stand beside it, toward
/// the screen, as wide as their longest name and clear of the outline
/// (NotchSidePickerLayout).
struct NotchSidePicker: View {
    @ObservedObject var service: NotchService
    let activity: NotchCompactActivity
    @ObservedObject private var l10n = L10n.shared

    /// The names the choices read, in their order.
    static func titles(_ activities: [NotchCompactActivity], language: AppLanguage) -> [String] {
        activities.map { $0.module.title(language) }
    }

    var body: some View {
        let geometry = service.geometry
        let strip = NotchSideContent.size(activity: activity, idle: service.idleContent, geometry: geometry,
                                          figures: NotchSideFigures.current())
        let activities = service.compactActivities
        let layout = NotchSidePickerLayout.layout(strip: strip, titles: Self.titles(activities, language: l10n.language),
                                                  geometry: geometry)
        let edge: Alignment = geometry.edge == .right ? .trailing : .leading
        ZStack(alignment: edge) {
            NotchSideStrip(service: service, activity: activity, size: strip)
            VStack(spacing: NotchSidePickerLayout.choiceGap) {
                ForEach(activities, id: \.self) { choice in
                    Button { service.selectCompactActivity(choice) } label: {
                        HStack(spacing: NotchSidePickerLayout.symbolGap) {
                            SymbolImage(choice.module.symbol)
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: NotchSidePickerLayout.symbolBox)
                            Text(choice.module.title(l10n.language))
                                .font(Font(NotchSidePickerLayout.font))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, NotchSidePickerLayout.rowInset)
                        .frame(width: layout.choiceWidth, height: NotchSidePickerLayout.choiceHeight, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.white.opacity(choice == activity ? 0.16 : 0.06)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(geometry.edge == .right ? .trailing : .leading, layout.choicesFromEdge)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
    }
}

/// A notice on a side edge (NotchSideNotice), as Settings › Dynamic Island ›
/// Position › Notices on the side has it: a slim column, its mark over a line
/// of title and two of detail (compact), or a card, its mark beside the title
/// and the detail on up to two lines each. A level's meter goes beneath.
struct NotchSideNoticeCard: View {
    let notice: NotchNotice
    let geometry: NotchGeometry
    @AppStorage(DefaultsKey.notchSessionsBuddies) private var buddies = true
    @AppStorage(DefaultsKey.notchSideNotices) private var styleValue = NotchSideNoticeStyle.compact.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var style: NotchSideNoticeStyle { NotchSideNoticeStyle(rawValue: styleValue) ?? .compact }

    /// What the notice reads: a banner's sender and message, or the notice's
    /// title and detail. The column leaves a banner's subtitle out when it
    /// has a message, for the two lines it has.
    static func text(_ notice: NotchNotice, style: NotchSideNoticeStyle = .current()) -> (title: String, detail: String) {
        if let content = notice.notification {
            guard style == .compact else { return (content.compactTitle, content.compactDetail) }
            return (content.compactTitle, content.body.isEmpty ? content.subtitle : content.body)
        }
        if notice.level != nil, notice.title.isEmpty { return (notice.detail, "") }
        return (notice.title, notice.detail)
    }

    /// The mark's box beside (card) or over (column) the text, or nil for none.
    static func mark(_ notice: NotchNotice, style: NotchSideNoticeStyle = .current()) -> CGSize? {
        let column = style == .compact
        if notice.notification != nil {
            let side = column ? NotchSideNotice.Column.mark : 26
            return CGSize(width: side, height: side)
        }
        if NotchMascotSupport.isEnabled(), notice.mascot != nil {
            return column ? CGSize(width: 22, height: 22) : CGSize(width: 26, height: 26)
        }
        if notice.event == .track {
            let side = column ? NotchSideNotice.Column.art : NotchSideNotice.art
            return CGSize(width: side, height: side)
        }
        if notice.event == .sessions, notice.sessionID != nil { return CGSize(width: 24, height: 24) }
        if let voice = notice.voice { return CGSize(width: voice.deafened ? 38 : 18, height: 18) }
        guard !notice.symbol.isEmpty else { return nil }
        return column ? CGSize(width: 16, height: 16) : CGSize(width: 18, height: 18)
    }

    static func layout(_ notice: NotchNotice, geometry: NotchGeometry,
                       style: NotchSideNoticeStyle = .current()) -> NotchSideNotice.Layout {
        let words = text(notice, style: style)
        let level = notice.level != nil && notice.notification == nil
        // The column is too slim for a sentence at a size one can read (#658):
        // its tooltip has it whole.
        switch style {
        case .compact:
            return NotchSideNotice.column(title: words.title, detail: words.detail, mark: mark(notice, style: style),
                                          level: level, geometry: geometry)
        case .card:
            return NotchSideNotice.layout(title: words.title, detail: words.detail, mark: mark(notice, style: style),
                                          level: level, geometry: geometry, sentence: notice.sentence)
        }
    }

    private var tint: Color {
        switch notice.event {
        case .agents: return notice.symbol.hasPrefix("exclamationmark") ? .orange : notice.agent?.tint ?? .white
        case .sessions: return notice.symbol == NotchClaudeSessionsSupport.symbol(.finished)
            ? ClaudeSessionPhase.finished.tint : ClaudeSessionPhase.waitingPermission.tint
        case .timer: return .orange
        case .voiceChat: return NotchVoiceMarks.tint(notice.voice)
        case .festive: return notice.tint?.color ?? .white
        default: return .white
        }
    }

    var body: some View {
        let style = style
        let layout = Self.layout(notice, geometry: geometry, style: style)
        let words = Self.text(notice, style: style)
        let floatGap = geometry.floatingGap ?? 0
        Group {
            if style == .compact {
                VStack(spacing: NotchSideNotice.Column.gap) {
                    if let mark = Self.mark(notice, style: style) {
                        markView(mark).frame(width: mark.width, height: mark.height)
                    }
                    VStack(spacing: 2) {
                        if !words.title.isEmpty {
                            Text(words.title)
                                .font(Font(NotchSideNotice.Column.titleFont))
                                .foregroundStyle(notice.event == .timer ? .orange : .white)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if !words.detail.isEmpty {
                            Text(words.detail)
                                .font(Font(NotchSideNotice.Column.detailFont))
                                .foregroundStyle(notice.voice?.muted == true ? NotchVoiceMarks.mutedTint : .white.opacity(0.62))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let level = notice.level, notice.notification == nil {
                            NotchMeter(value: level, height: 4, tint: tint)
                                .padding(.top, 3)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: level)
                        }
                    }
                    // Measured as drawn (NotchSideNotice.column): proportional digits.
                    .frame(width: layout.textWidth)
                }
                .padding(.vertical, NotchSideNotice.Column.padBlock)
                .padding(.horizontal, NotchSideNotice.Column.padInline + floatGap)
            } else {
                HStack(alignment: .center, spacing: NotchSideNotice.gap) {
                    if let mark = Self.mark(notice, style: style) {
                        markView(mark).frame(width: mark.width, height: mark.height)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(words.title)
                            .font(Font(NotchSideNotice.titleFont))
                            .foregroundStyle(notice.event == .timer ? .orange : .white)
                            .lineLimit(NotchSideNotice.lines)
                            .fixedSize(horizontal: false, vertical: true)
                        if !words.detail.isEmpty {
                            Text(words.detail)
                                .font(Font(NotchSideNotice.detailFont))
                                .foregroundStyle(notice.voice?.muted == true ? NotchVoiceMarks.mutedTint : .white.opacity(0.75))
                                .lineLimit(NotchSideNotice.lines)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        // What a finished turn did and wants (#658).
                        if let sentence = notice.sentence {
                            NotchSentenceText(words: sentence, lines: NotchSideNotice.sentenceLines,
                                              size: NotchNoticeSentence.size, width: layout.textWidth)
                                .frame(height: CGFloat(layout.sentenceLines) * NotchSideNotice.detailLine, alignment: .topLeading)
                        }
                        if let level = notice.level, notice.notification == nil {
                            NotchMeter(value: level, height: 5, tint: tint)
                                .padding(.top, 4)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: level)
                        }
                    }
                    .monospacedDigit()
                    .frame(width: layout.textWidth, alignment: .leading)
                }
                .padding(.vertical, NotchSideNotice.padBlock)
                .padding(.horizontal, NotchSideNotice.padInline + floatGap)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .id(notice.event)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(notice.accessibilityText)
    }

    /// The mark drawn in its box `box` (Self.mark), as large as the box allows.
    @ViewBuilder private func markView(_ box: CGSize) -> some View {
        if let content = notice.notification {
            NotchNotificationAppIcon(app: content.app, size: box.height)
        } else if NotchMascotSupport.isEnabled(), let reaction = notice.mascot {
            // Its whole figure and its hops inside its mark's box, clear of its edges.
            let slot = box.height
            let face = NotchMascotSupport.face(slot: slot, band: (NotchMascotPixel.outlineClear, slot - NotchMascotPixel.outlineClear),
                                               height: slot, scale: geometry.scale)
            NotchMascotView(look: NotchMascotSupport.look(), mood: NotchService.shared.mascotRestingMood,
                            size: face.size, reaction: NotchMascotSupport.reacts() ? reaction : nil,
                            headroom: face.headroom)
                .frame(width: slot, height: slot)
                .offset(y: face.offset)
        } else if notice.event == .track {
            NotchArtwork(image: NotchMusicService.shared.artwork, size: box.height,
                         source: NotchMusicService.shared.playback?.track)
        } else if notice.event == .sessions, let id = notice.sessionID, buddies {
            NotchClaudeNoticeClawd(sessionID: id, agent: notice.agent, symbol: notice.symbol, size: CGSize(width: 24, height: 24))
        } else if let voice = notice.voice {
            NotchVoiceMarks(reading: voice, size: 14, spacing: 2, slot: 18)
        } else if notice.event == .agents, let agent = notice.agent, notice.symbol == agent.symbol {
            NotchAgentMark(provider: agent, size: 16)
        } else {
            Image(systemName: notice.symbol).font(.system(size: box.height - 3, weight: .medium)).foregroundStyle(tint)
        }
    }
}
