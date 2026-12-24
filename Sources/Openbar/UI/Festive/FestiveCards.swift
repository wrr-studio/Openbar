// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

import SwiftUI

/// Something on the open page the snow has to know the place of.
struct FestivePlace {
    enum Role: Equatable {
        /// A card snow settles on.
        case card(cornerRadius: CGFloat)
        /// What each side of the top row holds; the snowman stands between.
        case leading, trailing
    }

    var role: Role
    var key: AnyHashable
    var bounds: Anchor<CGRect>
    /// What it scrolls in, if it does.
    var clip: Anchor<CGRect>?
}

struct FestivePlacesKey: PreferenceKey {
    static let defaultValue: [FestivePlace] = []
    static func reduce(value: inout [FestivePlace], nextValue: () -> [FestivePlace]) { value += nextValue() }
}

private struct FestiveSnowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// It snows behind this page, so its cards tell where they are.
    var festiveSnow: Bool {
        get { self[FestiveSnowKey.self] }
        set { self[FestiveSnowKey.self] = newValue }
    }
}

/// Tells where a view is. What is inside it tells nothing then, so only the
/// outermost card gathers snow.
private struct FestivePlacing: ViewModifier {
    let role: FestivePlace.Role
    @Environment(\.festiveSnow) private var snow
    @Namespace private var key

    func body(content: Content) -> some View {
        content.anchorPreference(key: FestivePlacesKey.self, value: .bounds) {
            snow ? [FestivePlace(role: role, key: key, bounds: $0)] : []
        }
    }
}

extension View {
    /// In the holidays snow settles on this card.
    func festiveCard(cornerRadius: CGFloat) -> some View {
        modifier(FestivePlacing(role: .card(cornerRadius: cornerRadius)))
    }

    /// One side of the open island's top row.
    func festiveRow(_ side: FestivePlace.Role) -> some View { modifier(FestivePlacing(role: side)) }

    /// The cards inside scroll within these bounds.
    func festiveClip() -> some View {
        transformAnchorPreference(key: FestivePlacesKey.self, value: .bounds) { places, bounds in
            for index in places.indices where places[index].clip == nil { places[index].clip = bounds }
        }
    }
}
