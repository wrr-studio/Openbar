// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The words on the AI page's usage cards: the title and what each window
/// is called for the agent it belongs to.
struct NotchAgentUsageStrings {
    /// "Claude Usage", with the agent's name in place of %@.
    let titleFormat: String
    let currentSession: String
    let allModels: String
    let fiveHourLimit: String
    let weeklyLimit: String

    func title(_ name: String) -> String { String(format: titleFormat, name) }
}

extension FeatureStrings {
    static func notchAgentUsage(_ language: AppLanguage) -> NotchAgentUsageStrings {
        switch language {
        case .enUS: return NotchAgentUsageStrings(
            titleFormat: "%@ Usage", currentSession: "Current session", allModels: "All models",
            fiveHourLimit: "5-hour limit", weeklyLimit: "Weekly limit")
        case .ptBR: return NotchAgentUsageStrings(
            titleFormat: "Uso do %@", currentSession: "Sessão atual", allModels: "Todos os modelos",
            fiveHourLimit: "Limite de 5 horas", weeklyLimit: "Limite semanal")
        case .tr: return NotchAgentUsageStrings(
            titleFormat: "%@ Kullanımı", currentSession: "Geçerli oturum", allModels: "Tüm modeller",
            fiveHourLimit: "5 saatlik limit", weeklyLimit: "Haftalık limit")
        case .ru: return NotchAgentUsageStrings(
            titleFormat: "Использование %@", currentSession: "Текущий сеанс", allModels: "Все модели",
            fiveHourLimit: "Лимит на 5 часов", weeklyLimit: "Недельный лимит")
        case .es: return NotchAgentUsageStrings(
            titleFormat: "Uso de %@", currentSession: "Sesión actual", allModels: "Todos los modelos",
            fiveHourLimit: "Límite de 5 horas", weeklyLimit: "Límite semanal")
        case .sk: return NotchAgentUsageStrings(
            titleFormat: "Využitie %@", currentSession: "Aktuálna relácia", allModels: "Všetky modely",
            fiveHourLimit: "5-hodinový limit", weeklyLimit: "Týždenný limit")
        case .de: return NotchAgentUsageStrings(
            titleFormat: "%@-Nutzung", currentSession: "Aktuelle Sitzung", allModels: "Alle Modelle",
            fiveHourLimit: "5-Stunden-Limit", weeklyLimit: "Wochenlimit")
        case .fr: return NotchAgentUsageStrings(
            titleFormat: "Utilisation de %@", currentSession: "Session en cours", allModels: "Tous les modèles",
            fiveHourLimit: "Limite de 5 heures", weeklyLimit: "Limite hebdomadaire")
        case .it: return NotchAgentUsageStrings(
            titleFormat: "Utilizzo di %@", currentSession: "Sessione corrente", allModels: "Tutti i modelli",
            fiveHourLimit: "Limite di 5 ore", weeklyLimit: "Limite settimanale")
        case .ja: return NotchAgentUsageStrings(
            titleFormat: "%@ の使用量", currentSession: "現在のセッション", allModels: "すべてのモデル",
            fiveHourLimit: "5時間の上限", weeklyLimit: "週間の上限")
        case .ko: return NotchAgentUsageStrings(
            titleFormat: "%@ 사용량", currentSession: "현재 세션", allModels: "모든 모델",
            fiveHourLimit: "5시간 한도", weeklyLimit: "주간 한도")
        case .uk: return NotchAgentUsageStrings(
            titleFormat: "Використання %@", currentSession: "Поточний сеанс", allModels: "Усі моделі",
            fiveHourLimit: "Ліміт на 5 годин", weeklyLimit: "Тижневий ліміт")
        case .pl: return NotchAgentUsageStrings(
            titleFormat: "Użycie %@", currentSession: "Bieżąca sesja", allModels: "Wszystkie modele",
            fiveHourLimit: "Limit 5-godzinny", weeklyLimit: "Limit tygodniowy")
        case .zhHans: return NotchAgentUsageStrings(
            titleFormat: "%@ 用量", currentSession: "当前会话", allModels: "所有模型",
            fiveHourLimit: "5 小时限额", weeklyLimit: "每周限额")
        case .zhTW: return NotchAgentUsageStrings(
            titleFormat: "%@ 用量", currentSession: "目前工作階段", allModels: "所有模型",
            fiveHourLimit: "5 小時限額", weeklyLimit: "每週限額")
        case .zhHK: return NotchAgentUsageStrings(
            titleFormat: "%@ 用量", currentSession: "目前工作階段", allModels: "所有模型",
            fiveHourLimit: "5 小時限額", weeklyLimit: "每週限額")
        }
    }
}
