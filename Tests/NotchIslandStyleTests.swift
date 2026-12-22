// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The section gallery's tile style (Classic or Edge Light) and its names,
/// as Windows and Linux store them: Edge Light and no names unless chosen,
/// and a value this version does not know reads as Edge Light.
enum NotchIslandStyleTests {
    static func run(_ suite: TestSuite) {
        suite.run("Section tiles start in Edge Light without names, and unknown styles read as Edge Light") {
            let defaults = UserDefaults(suiteName: "com.openbar.tests.island-style-\(UUID().uuidString)")!
            suite.expect(NotchIslandStyle.current(in: defaults) == .glass, "a new install draws Edge Light tiles")
            suite.expect(!NotchIslandStyle.showsSectionLabels(in: defaults), "section names are opt-in")
            defaults.set("classic", forKey: DefaultsKey.notchIslandStyle)
            suite.expect(NotchIslandStyle.current(in: defaults) == .classic, "Classic is kept once chosen")
            for unknown in ["", "Glass", "glass-icons", "frosted", "CLASSIC"] {
                defaults.set(unknown, forKey: DefaultsKey.notchIslandStyle)
                suite.expect(NotchIslandStyle.current(in: defaults) == .glass, "\(unknown.debugDescription) reads as Glass")
            }
            defaults.set(7, forKey: DefaultsKey.notchIslandStyle)
            suite.expect(NotchIslandStyle.current(in: defaults) == .glass, "a stored number reads as Glass")
            suite.expect(NotchIslandStyle(stored: nil) == .glass && NotchIslandStyle(stored: "glass") == .glass,
                         "no stored value and the Glass value both read as Glass")
            defaults.set(true, forKey: DefaultsKey.notchShowSectionTileLabels)
            suite.expect(NotchIslandStyle.showsSectionLabels(in: defaults), "section names show once turned on")

            suite.expect(Defaults.registeredDefaults[DefaultsKey.notchIslandStyle] as? String == "glass",
                         "the style is registered as Glass")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.notchShowSectionTileLabels] as? Bool == false,
                         "section names are registered off")
            let exported = SettingsBackupSupport.exportKeys()
            suite.expect(exported.contains(DefaultsKey.notchIslandStyle)
                         && exported.contains(DefaultsKey.notchShowSectionTileLabels),
                         "both choices travel in a settings backup")
            let restored = SettingsBackupSupport.sanitizedSettings(from: [
                SettingsBackupSupport.formatVersionKey: SettingsBackupSupport.formatVersion,
                SettingsBackupSupport.settingsKey: [DefaultsKey.notchIslandStyle: "classic",
                                                    DefaultsKey.notchShowSectionTileLabels: true],
            ])
            suite.expect(restored?[DefaultsKey.notchIslandStyle] as? String == "classic"
                         && restored?[DefaultsKey.notchShowSectionTileLabels] as? Bool == true,
                         "a backup restores the style and the names")
        }

        suite.run("Section tile style is worded in every language the Mac speaks") {
            let english = FeatureStrings.notchIslandStyle(.enUS)
            suite.expect(english.sectionTileStyle == "Section tile style" && english.classic == "Classic"
                         && english.edgeLight == "Edge Light"
                         && english.showSectionLabels == "Show section names and shortcuts",
                         "English matches the Windows island's wording")
            for language in AppLanguage.allCases {
                let words = FeatureStrings.notchIslandStyle(language)
                let all = [words.sectionTileStyle, words.classic, words.edgeLight, words.hint, words.showSectionLabels]
                suite.expect(all.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                             "\(language.rawValue) has every section tile style string")
                guard language != .enUS else { continue }
                suite.expect(words.sectionTileStyle != english.sectionTileStyle && words.classic != english.classic
                             && words.edgeLight != english.edgeLight && words.hint != english.hint
                             && words.showSectionLabels != english.showSectionLabels,
                             "\(language.rawValue) translates the section tile style strings")
            }
        }
    }
}
