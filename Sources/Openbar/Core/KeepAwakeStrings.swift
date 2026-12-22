// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct KeepAwakeAutomationStrings {
    let automationSection: String
    let automationCaption: String
    let automationOff: String
    let externalDisplayToggle: String
    let externalDisplayActive: String
    let powerToggle: String
    let powerActive: String
    let runningAppsToggle: String
    let agentWorkToggle: String
    let agentWorkCaption: String
    let agentWorkCaptionMac: String
    let runningAppsActive: String
    let runningAppsListTitle: String
    let runningAppsAddButton: String
    let runningAppsRemoveButton: String
    let runningAppsListCaption: String
    let automationActive: String
    let pauseWhenLockedToggle: String
    let pauseWhenLockedCaption: String
    let matchAny: String
    let matchAll: String
    let automationCaptionAll: String

    /// The caption under the condition tiles. The Any wording predates the
    /// match mode and would lie about an All setup, so it is chosen here
    /// rather than read straight out of the struct (issue #1587).
    func caption(requireAll: Bool) -> String {
        requireAll ? automationCaptionAll : automationCaption
    }

    func activeStatus(for conditions: Set<KeepAwakeAutomationCondition>) -> String {
        if conditions == [.externalDisplay] { return externalDisplayActive }
        if conditions == [.power] { return powerActive }
        if conditions == [.runningApps] { return runningAppsActive }
        if conditions == [.agentWork] { return agentWorkToggle }
        return automationActive
    }
}

struct KeepAwakeDisplaySleepStrings {
    let allowDisplaySleep: String
    let allowDisplaySleepCaption: String
}

extension FeatureStrings {
    static func keepAwakeAutomation(_ language: AppLanguage) -> KeepAwakeAutomationStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        case .pl: return .pl
        }
    }

    static func keepAwakeDisplaySleep(_ language: AppLanguage) -> KeepAwakeDisplaySleepStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        case .pl: return .pl
        }
    }
}

extension KeepAwakeDisplaySleepStrings {
    static let enUS = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Allow the display to sleep",
        allowDisplaySleepCaption: "Keeps the Mac awake while the display follows its normal sleep timer."
    )

    static let ptBR = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Permitir que a tela apague",
        allowDisplaySleepCaption: "Mantém o Mac acordado enquanto a tela segue o tempo de repouso normal."
    )

    static let tr = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Ekranın uyumasına izin ver",
        allowDisplaySleepCaption: "Mac uyanık kalırken ekran normal uyku süresini izler."
    )

    static let ru = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Разрешить дисплею выключаться",
        allowDisplaySleepCaption: "Mac остаётся активным, а дисплей выключается по обычному таймеру."
    )

    static let es = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Permitir que la pantalla se apague",
        allowDisplaySleepCaption: "Mantiene el Mac activo mientras la pantalla sigue su temporizador de reposo habitual."
    )

    static let sk = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Povoliť uspatie displeja",
        allowDisplaySleepCaption: "Udržiava Mac v bdelom stave, zatiaľ čo displej sa riadi bežným časovačom uspávania."
    )

    static let de = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Display-Ruhezustand erlauben",
        allowDisplaySleepCaption: "Hält den Mac wach, während sich das Display nach der üblichen Zeit ausschaltet."
    )

    static let fr = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Autoriser l’écran à s’éteindre",
        allowDisplaySleepCaption: "Garde le Mac éveillé pendant que l’écran suit son délai d’extinction habituel."
    )

    static let it = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Consenti lo spegnimento dello schermo",
        allowDisplaySleepCaption: "Mantiene attivo il Mac mentre lo schermo segue il normale timer di stop."
    )

    static let ja = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "ディスプレイのスリープを許可",
        allowDisplaySleepCaption: "Macをスリープさせず、ディスプレイは通常の時間で消灯します。"
    )

    static let ko = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "디스플레이 잠자기 허용",
        allowDisplaySleepCaption: "Mac은 깨어 있는 상태를 유지하고 디스플레이는 평소 시간에 꺼집니다."
    )

    static let zhHans = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "允许显示器休眠",
        allowDisplaySleepCaption: "Mac 保持唤醒，显示器仍按正常时间关闭。"
    )

    static let zhTW = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "允許顯示器進入睡眠",
        allowDisplaySleepCaption: "Mac 保持喚醒，顯示器仍會依正常時間關閉。"
    )

    static let zhHK = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "允許顯示器進入睡眠",
        allowDisplaySleepCaption: "Mac 保持喚醒，顯示器仍會按正常時間關閉。"
    )
    static let uk = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Дозволити дисплею засинати",
        allowDisplaySleepCaption: "Не дає Mac заснути, поки дисплей слідує своєму звичайному таймеру сну."
    )
    static let pl = KeepAwakeDisplaySleepStrings(
        allowDisplaySleep: "Pozwól ekranowi zgasnąć",
        allowDisplaySleepCaption: "Mac nie zasypia, a ekran gaśnie zgodnie ze swoim zwykłym ustawieniem."
    )
}

extension KeepAwakeAutomationStrings {
    static let enUS = KeepAwakeAutomationStrings(
        automationSection: "Automation",
        automationCaption: "Starts when any selected condition is active.",
        automationOff: "Off",
        externalDisplayToggle: "External display",
        externalDisplayActive: "Active while an external display is connected",
        powerToggle: "Power",
        powerActive: "Active while connected to power",
        runningAppsToggle: "Applications",
        agentWorkToggle: "While an agent works",
        agentWorkCaption: "Keeps the computer awake while a session is working or waiting for you, and lets it sleep a minute after all sessions finish. The display can still sleep. This also applies on battery power.",
        agentWorkCaptionMac: "Keeps the Mac awake while any session is working or waiting for you, and lets it sleep a minute after they finish. The display can still sleep. Closing the lid still puts a MacBook to sleep, except in supported closed-display mode. This also applies on battery power.",
        runningAppsActive: "Active while a selected app is running",
        runningAppsListTitle: "Selected apps",
        runningAppsAddButton: "Add an app…",
        runningAppsRemoveButton: "Remove",
        runningAppsListCaption: "Keep Awake starts while any of these apps is open, even in the background.",
        automationActive: "Active because an automatic condition is met",
        pauseWhenLockedToggle: "Pause while the Mac is locked",
        pauseWhenLockedCaption: "Follows normal sleep rules while locked and resumes the remaining session after you unlock.",
        matchAny: "Any",
        matchAll: "All",
        automationCaptionAll: "Starts only when every selected condition is active."
    )

    static let ptBR = KeepAwakeAutomationStrings(
        automationSection: "Automação",
        automationCaption: "Inicia quando qualquer condição selecionada estiver ativa.",
        automationOff: "Desligado",
        externalDisplayToggle: "Monitor externo",
        externalDisplayActive: "Ativo enquanto há um monitor externo conectado",
        powerToggle: "Energia",
        powerActive: "Ativo enquanto está conectado à energia",
        runningAppsToggle: "Aplicativos",
        agentWorkToggle: "Enquanto um agente trabalha",
        agentWorkCaption: "Mantém o computador ativo enquanto uma sessão trabalha ou espera por você. Ele pode entrar em repouso um minuto depois que todas terminarem. A tela ainda pode apagar. Também funciona na bateria.",
        agentWorkCaptionMac: "Mantém o Mac ativo enquanto uma sessão trabalha ou espera por você. Ele pode entrar em repouso um minuto depois que todas terminarem. A tela ainda pode apagar. Fechar a tampa coloca o MacBook em repouso, exceto no modo de tela fechada compatível. Também funciona na bateria.",
        runningAppsActive: "Ativo enquanto um app selecionado estiver aberto",
        runningAppsListTitle: "Apps selecionados",
        runningAppsAddButton: "Adicionar app…",
        runningAppsRemoveButton: "Remover",
        runningAppsListCaption: "O Keep Awake inicia enquanto qualquer um destes apps estiver aberto, mesmo em segundo plano.",
        automationActive: "Ativo porque uma condição automática foi atendida",
        pauseWhenLockedToggle: "Pausar enquanto o Mac estiver bloqueado",
        pauseWhenLockedCaption: "Segue as regras normais de repouso enquanto estiver bloqueado e retoma o tempo restante após o desbloqueio.",
        matchAny: "Qualquer",
        matchAll: "Todas",
        automationCaptionAll: "Inicia somente quando todas as condições selecionadas estiverem ativas."
    )

    static let tr = KeepAwakeAutomationStrings(
        automationSection: "Otomasyon",
        automationCaption: "Seçilen koşullardan biri etkinken başlar.",
        automationOff: "Kapalı",
        externalDisplayToggle: "Harici ekran",
        externalDisplayActive: "Harici ekran bağlı olduğu sürece etkin",
        powerToggle: "Güç",
        powerActive: "Güce bağlı olduğu sürece etkin",
        runningAppsToggle: "Uygulamalar",
        agentWorkToggle: "Bir aracı çalışırken",
        agentWorkCaption: "Bir oturum çalışırken veya sizi beklerken bilgisayarı uyanık tutar. Tüm oturumlar bittikten bir dakika sonra uykuya izin verir. Ekran uyuyabilir. Pil gücüyle de çalışır.",
        agentWorkCaptionMac: "Bir oturum çalışırken veya sizi beklerken Mac’i uyanık tutar. Tüm oturumlar bittikten bir dakika sonra uykuya izin verir. Ekran uyuyabilir. Desteklenen kapalı ekran modu dışında kapağı kapatmak MacBook’u uykuya alır. Pil gücüyle de çalışır.",
        runningAppsActive: "Seçili bir uygulama çalışırken etkin",
        runningAppsListTitle: "Seçili uygulamalar",
        runningAppsAddButton: "Uygulama ekle…",
        runningAppsRemoveButton: "Kaldır",
        runningAppsListCaption: "Bu uygulamalardan herhangi biri açıkken (arka planda bile) Uyanık Tut başlar.",
        automationActive: "Otomatik bir koşul sağlandığı için etkin",
        pauseWhenLockedToggle: "Mac kilitliyken duraklat",
        pauseWhenLockedCaption: "Kilitliyken normal uyku kurallarını izler ve kilidi açtığınızda kalan oturumu sürdürür.",
        matchAny: "Herhangi",
        matchAll: "Tümü",
        automationCaptionAll: "Yalnızca seçili tüm koşullar etkinken başlar."
    )

    static let ru = KeepAwakeAutomationStrings(
        automationSection: "Автоматизация",
        automationCaption: "Запускается при выполнении любого выбранного условия.",
        automationOff: "Выкл.",
        externalDisplayToggle: "Внешний дисплей",
        externalDisplayActive: "Активно, пока подключён внешний дисплей",
        powerToggle: "Питание",
        powerActive: "Активно, пока подключено питание",
        runningAppsToggle: "Приложения",
        agentWorkToggle: "Пока агент работает",
        agentWorkCaption: "Компьютер не переходит в спящий режим, пока сеанс выполняет задачу или ждёт вашего ответа. Сон снова доступен через минуту после завершения всех сеансов. Экран может погаснуть. Работает и от батареи.",
        agentWorkCaptionMac: "Mac не переходит в спящий режим, пока сеанс выполняет задачу или ждёт вашего ответа. Сон снова доступен через минуту после завершения всех сеансов. Экран может погаснуть. Закрытие крышки усыпляет MacBook, кроме поддерживаемого режима с закрытым дисплеем. Работает и от батареи.",
        runningAppsActive: "Активно, пока запущено выбранное приложение",
        runningAppsListTitle: "Выбранные приложения",
        runningAppsAddButton: "Добавить приложение…",
        runningAppsRemoveButton: "Удалить",
        runningAppsListCaption: "Не давать Mac уснуть, пока открыто любое из этих приложений, даже в фоне.",
        automationActive: "Активно по автоматическому условию",
        pauseWhenLockedToggle: "Приостанавливать, пока Mac заблокирован",
        pauseWhenLockedCaption: "Пока Mac заблокирован, действуют обычные правила сна, а после разблокировки продолжается оставшееся время сеанса.",
        matchAny: "Любое",
        matchAll: "Все",
        automationCaptionAll: "Запускается только когда активны все выбранные условия."
    )

    static let es = KeepAwakeAutomationStrings(
        automationSection: "Automatización",
        automationCaption: "Se inicia cuando se cumple cualquier condición seleccionada.",
        automationOff: "Desactivado",
        externalDisplayToggle: "Pantalla externa",
        externalDisplayActive: "Activo mientras haya una pantalla externa conectada",
        powerToggle: "Corriente",
        powerActive: "Activo mientras está conectado a la corriente",
        runningAppsToggle: "Aplicaciones",
        agentWorkToggle: "Mientras trabaja un agente",
        agentWorkCaption: "Mantiene el ordenador activo mientras haya una sesión trabajando o esperando tu respuesta. Puede entrar en reposo un minuto después de que terminen todas. La pantalla puede apagarse. También funciona con batería.",
        agentWorkCaptionMac: "Mantiene el Mac activo mientras haya una sesión trabajando o esperando tu respuesta. Puede entrar en reposo un minuto después de que terminen todas. La pantalla puede apagarse. Cerrar la tapa pone el MacBook en reposo, salvo en el modo de pantalla cerrada compatible. También funciona con batería.",
        runningAppsActive: "Activo mientras se ejecuta una app seleccionada",
        runningAppsListTitle: "Apps seleccionadas",
        runningAppsAddButton: "Añadir app…",
        runningAppsRemoveButton: "Quitar",
        runningAppsListCaption: "Keep Awake se activa mientras cualquiera de estas apps esté abierta, incluso en segundo plano.",
        automationActive: "Activo porque se cumple una condición automática",
        pauseWhenLockedToggle: "Pausar mientras el Mac esté bloqueado",
        pauseWhenLockedCaption: "Sigue las reglas de reposo habituales mientras está bloqueado y reanuda el tiempo restante al desbloquearlo.",
        matchAny: "Cualquiera",
        matchAll: "Todas",
        automationCaptionAll: "Se activa solo cuando todas las condiciones seleccionadas están activas."
    )

    static let sk = KeepAwakeAutomationStrings(
        automationSection: "Automatizácia",
        automationCaption: "Spustí sa, keď je aktívna ktorákoľvek vybraná podmienka.",
        automationOff: "Vypnuté",
        externalDisplayToggle: "Externý displej",
        externalDisplayActive: "Aktívne, kým je pripojený externý displej",
        powerToggle: "Napájanie",
        powerActive: "Aktívne, kým je pripojené napájanie",
        runningAppsToggle: "Aplikácie",
        agentWorkToggle: "Kým agent pracuje",
        agentWorkCaption: "Udržiava počítač v chode, kým relácia pracuje alebo čaká na vás. Po minúte od skončenia všetkých relácií môže počítač zaspať. Obrazovka môže zhasnúť. Platí aj pri napájaní z batérie.",
        agentWorkCaptionMac: "Udržiava Mac v chode, kým relácia pracuje alebo čaká na vás. Po minúte od skončenia všetkých relácií môže Mac zaspať. Obrazovka môže zhasnúť. Zatvorením veka MacBook zaspí, okrem podporovaného režimu so zatvoreným displejom. Platí aj pri napájaní z batérie.",
        runningAppsActive: "Aktívne, kým beží vybraná aplikácia",
        runningAppsListTitle: "Vybrané aplikácie",
        runningAppsAddButton: "Pridať aplikáciu…",
        runningAppsRemoveButton: "Odstrániť",
        runningAppsListCaption: "Bdelý režim je aktívny, kým je otvorená ktorákoľvek z týchto aplikácií, aj na pozadí.",
        automationActive: "Aktívne, pretože je splnená automatická podmienka",
        pauseWhenLockedToggle: "Pozastaviť, keď je Mac uzamknutý",
        pauseWhenLockedCaption: "Počas uzamknutia sa riadi bežnými pravidlami uspávania a po odomknutí pokračuje zvyšná časť relácie.",
        matchAny: "Ktorákoľvek",
        matchAll: "Všetky",
        automationCaptionAll: "Spustí sa iba vtedy, keď sú aktívne všetky vybrané podmienky."
    )

    static let de = KeepAwakeAutomationStrings(
        automationSection: "Automatik",
        automationCaption: "Startet, wenn eine ausgewählte Bedingung erfüllt ist.",
        automationOff: "Aus",
        externalDisplayToggle: "Externes Display",
        externalDisplayActive: "Aktiv, solange ein externes Display verbunden ist",
        powerToggle: "Strom",
        powerActive: "Aktiv, solange Strom verbunden ist",
        runningAppsToggle: "Apps",
        agentWorkToggle: "Während ein Agent arbeitet",
        agentWorkCaption: "Hält den Computer wach, solange eine Sitzung arbeitet oder auf dich wartet. Eine Minute nach Ende aller Sitzungen ist der Ruhezustand wieder möglich. Der Bildschirm darf sich ausschalten. Gilt auch im Akkubetrieb.",
        agentWorkCaptionMac: "Hält den Mac wach, solange eine Sitzung arbeitet oder auf dich wartet. Eine Minute nach Ende aller Sitzungen ist der Ruhezustand wieder möglich. Der Bildschirm darf sich ausschalten. Durch Zuklappen geht das MacBook weiterhin in den Ruhezustand, außer im unterstützten Betrieb mit geschlossenem Display. Gilt auch im Akkubetrieb.",
        runningAppsActive: "Aktiv, solange eine ausgewählte App läuft",
        runningAppsListTitle: "Ausgewählte Apps",
        runningAppsAddButton: "App hinzufügen…",
        runningAppsRemoveButton: "Entfernen",
        runningAppsListCaption: "Wachhalten startet, solange eine dieser Apps geöffnet ist, auch im Hintergrund.",
        automationActive: "Aktiv, weil eine automatische Bedingung erfüllt ist",
        pauseWhenLockedToggle: "Pausieren, solange der Mac gesperrt ist",
        pauseWhenLockedCaption: "Im Sperrzustand gelten die normalen Ruhezustandsregeln. Nach dem Entsperren läuft die verbleibende Sitzung weiter.",
        matchAny: "Eine",
        matchAll: "Alle",
        automationCaptionAll: "Startet nur, wenn alle ausgewählten Bedingungen erfüllt sind."
    )

    static let fr = KeepAwakeAutomationStrings(
        automationSection: "Automatisation",
        automationCaption: "Démarre lorsqu’une condition sélectionnée est remplie.",
        automationOff: "Désactivé",
        externalDisplayToggle: "Écran externe",
        externalDisplayActive: "Actif tant qu’un écran externe est connecté",
        powerToggle: "Secteur",
        powerActive: "Actif tant que le Mac est branché sur secteur",
        runningAppsToggle: "Applications",
        agentWorkToggle: "Pendant qu’un agent travaille",
        agentWorkCaption: "Garde l’ordinateur éveillé tant qu’une session travaille ou attend votre réponse. La mise en veille redevient possible une minute après la fin de toutes les sessions. L’écran peut s’éteindre. Fonctionne aussi sur batterie.",
        agentWorkCaptionMac: "Garde le Mac éveillé tant qu’une session travaille ou attend votre réponse. La mise en veille redevient possible une minute après la fin de toutes les sessions. L’écran peut s’éteindre. Fermer le capot met le MacBook en veille, sauf en mode écran fermé compatible. Fonctionne aussi sur batterie.",
        runningAppsActive: "Actif tant qu’une app sélectionnée est ouverte",
        runningAppsListTitle: "Apps sélectionnées",
        runningAppsAddButton: "Ajouter une app…",
        runningAppsRemoveButton: "Retirer",
        runningAppsListCaption: "Garder éveillé démarre tant que l’une de ces apps est ouverte, même en arrière-plan.",
        automationActive: "Actif car une condition automatique est remplie",
        pauseWhenLockedToggle: "Suspendre lorsque le Mac est verrouillé",
        pauseWhenLockedCaption: "Suit les règles de veille habituelles pendant le verrouillage et reprend le temps restant après le déverrouillage.",
        matchAny: "L’une",
        matchAll: "Toutes",
        automationCaptionAll: "Démarre uniquement lorsque toutes les conditions sélectionnées sont actives."
    )

    static let it = KeepAwakeAutomationStrings(
        automationSection: "Automazione",
        automationCaption: "Si avvia quando una condizione selezionata è soddisfatta.",
        automationOff: "Disattivato",
        externalDisplayToggle: "Schermo esterno",
        externalDisplayActive: "Attivo mentre è collegato uno schermo esterno",
        powerToggle: "Alimentazione",
        powerActive: "Attivo mentre è collegato all’alimentazione",
        runningAppsToggle: "App",
        agentWorkToggle: "Mentre un agente lavora",
        agentWorkCaption: "Mantiene il computer attivo mentre una sessione lavora o aspetta una risposta. La sospensione torna disponibile un minuto dopo la fine di tutte le sessioni. Lo schermo può spegnersi. Funziona anche a batteria.",
        agentWorkCaptionMac: "Mantiene il Mac attivo mentre una sessione lavora o aspetta una risposta. La sospensione torna disponibile un minuto dopo la fine di tutte le sessioni. Lo schermo può spegnersi. Chiudendo il coperchio, il MacBook va in stop, salvo nella modalità a schermo chiuso supportata. Funziona anche a batteria.",
        runningAppsActive: "Attivo mentre un’app selezionata è in esecuzione",
        runningAppsListTitle: "App selezionate",
        runningAppsAddButton: "Aggiungi app…",
        runningAppsRemoveButton: "Rimuovi",
        runningAppsListCaption: "Mantieni attivo si avvia mentre una di queste app è aperta, anche in background.",
        automationActive: "Attivo perché una condizione automatica è soddisfatta",
        pauseWhenLockedToggle: "Metti in pausa quando il Mac è bloccato",
        pauseWhenLockedCaption: "Segue le normali regole di stop quando è bloccato e riprende il tempo rimanente dopo lo sblocco.",
        matchAny: "Qualsiasi",
        matchAll: "Tutte",
        automationCaptionAll: "Si avvia solo quando tutte le condizioni selezionate sono attive."
    )

    static let ja = KeepAwakeAutomationStrings(
        automationSection: "自動化",
        automationCaption: "選択した条件のいずれかが満たされると開始します。",
        automationOff: "オフ",
        externalDisplayToggle: "外部ディスプレイ",
        externalDisplayActive: "外部ディスプレイ接続中は有効",
        powerToggle: "電源",
        powerActive: "電源に接続されている間は有効",
        runningAppsToggle: "アプリケーション",
        agentWorkToggle: "エージェントの作業中",
        agentWorkCaption: "セッションが作業中または応答待ちの間は、コンピューターのスリープを防ぎます。すべてのセッションが終わると、1分後にスリープできるようになります。画面は消灯できます。バッテリー駆動時にも適用されます。",
        agentWorkCaptionMac: "セッションが作業中または応答待ちの間は、Macのスリープを防ぎます。すべてのセッションが終わると、1分後にスリープできるようになります。画面は消灯できます。対応するクローズドディスプレイモード以外では、蓋を閉じるとMacBookはスリープします。バッテリー駆動時にも適用されます。",
        runningAppsActive: "選択したアプリの実行中は有効",
        runningAppsListTitle: "選択したアプリ",
        runningAppsAddButton: "アプリを追加…",
        runningAppsRemoveButton: "削除",
        runningAppsListCaption: "これらのアプリのいずれかが開いている間（バックグラウンドでも）スリープを防ぎます。",
        automationActive: "自動条件が満たされているため有効",
        pauseWhenLockedToggle: "Macのロック中は一時停止",
        pauseWhenLockedCaption: "ロック中は通常のスリープ設定に従い、ロック解除後に残りのセッションを再開します。",
        matchAny: "いずれか",
        matchAll: "すべて",
        automationCaptionAll: "選択したすべての条件が満たされているときだけ開始します。"
    )

    static let ko = KeepAwakeAutomationStrings(
        automationSection: "자동화",
        automationCaption: "선택한 조건 중 하나가 충족되면 시작합니다.",
        automationOff: "꺼짐",
        externalDisplayToggle: "외부 디스플레이",
        externalDisplayActive: "외부 디스플레이가 연결된 동안 활성화",
        powerToggle: "전원",
        powerActive: "전원에 연결된 동안 활성화",
        runningAppsToggle: "앱",
        agentWorkToggle: "에이전트가 작업하는 동안",
        agentWorkCaption: "세션이 작업 중이거나 응답을 기다리는 동안 컴퓨터가 잠들지 않습니다. 모든 세션이 끝나면 1분 후에 절전 모드로 들어갈 수 있습니다. 디스플레이는 꺼질 수 있습니다. 배터리 사용 중에도 적용됩니다.",
        agentWorkCaptionMac: "세션이 작업 중이거나 응답을 기다리는 동안 Mac이 잠들지 않습니다. 모든 세션이 끝나면 1분 후에 절전 모드로 들어갈 수 있습니다. 디스플레이는 꺼질 수 있습니다. 지원되는 닫힌 디스플레이 모드를 제외하면 덮개를 닫을 때 MacBook이 잠자기 상태가 됩니다. 배터리 사용 중에도 적용됩니다.",
        runningAppsActive: "선택한 앱이 실행 중일 때 활성화",
        runningAppsListTitle: "선택한 앱",
        runningAppsAddButton: "앱 추가…",
        runningAppsRemoveButton: "제거",
        runningAppsListCaption: "이 앱 중 하나라도 열려 있으면(백그라운드 포함) 절전 방지가 시작됩니다.",
        automationActive: "자동 조건이 충족되어 활성화",
        pauseWhenLockedToggle: "Mac이 잠겨 있는 동안 일시 정지",
        pauseWhenLockedCaption: "잠겨 있는 동안 일반 잠자기 설정을 따르고 잠금 해제 후 남은 세션을 다시 시작합니다.",
        matchAny: "하나",
        matchAll: "모두",
        automationCaptionAll: "선택한 모든 조건이 충족될 때만 시작합니다."
    )

    static let zhHans = KeepAwakeAutomationStrings(
        automationSection: "自动化",
        automationCaption: "任一所选条件满足时自动启动。",
        automationOff: "关闭",
        externalDisplayToggle: "外接显示器",
        externalDisplayActive: "外接显示器连接期间保持唤醒",
        powerToggle: "电源",
        powerActive: "连接电源期间保持唤醒",
        runningAppsToggle: "App",
        agentWorkToggle: "代理运行时",
        agentWorkCaption: "有会话正在运行或等待你回复时，阻止电脑进入睡眠。所有会话结束一分钟后，电脑可恢复睡眠。屏幕仍可关闭。使用电池时也适用。",
        agentWorkCaptionMac: "有会话正在运行或等待你回复时，阻止 Mac 进入睡眠。所有会话结束一分钟后，Mac 可恢复睡眠。屏幕仍可关闭。除支持的闭盖显示模式外，合上盖子仍会让 MacBook 进入睡眠。使用电池时也适用。",
        runningAppsActive: "所选 App 运行期间保持唤醒",
        runningAppsListTitle: "所选 App",
        runningAppsAddButton: "添加 App…",
        runningAppsRemoveButton: "移除",
        runningAppsListCaption: "只要这些 App 中有任一在运行（包括后台），就会保持唤醒。",
        automationActive: "因满足自动条件而保持唤醒",
        pauseWhenLockedToggle: "Mac 锁定时暂停",
        pauseWhenLockedCaption: "锁定期间遵循正常的睡眠设置，解锁后继续剩余时段。",
        matchAny: "任一",
        matchAll: "所有",
        automationCaptionAll: "仅当所有选定条件都满足时才启动。"
    )

    static let zhTW = KeepAwakeAutomationStrings(
        automationSection: "自動化",
        automationCaption: "任一所選條件符合時自動啟動。",
        automationOff: "關閉",
        externalDisplayToggle: "外接顯示器",
        externalDisplayActive: "外接顯示器連接期間保持喚醒",
        powerToggle: "電源",
        powerActive: "連接電源期間保持喚醒",
        runningAppsToggle: "應用程式",
        agentWorkToggle: "代理程式執行時",
        agentWorkCaption: "有工作階段正在執行或等待你回覆時，讓電腦保持喚醒。所有工作階段結束一分鐘後，電腦可恢復睡眠。螢幕仍可關閉。使用電池時也適用。",
        agentWorkCaptionMac: "有工作階段正在執行或等待你回覆時，讓 Mac 保持喚醒。所有工作階段結束一分鐘後，Mac 可恢復睡眠。螢幕仍可關閉。除支援的闔蓋顯示模式外，闔上上蓋仍會讓 MacBook 進入睡眠。使用電池時也適用。",
        runningAppsActive: "所選 App 執行期間保持喚醒",
        runningAppsListTitle: "所選 App",
        runningAppsAddButton: "新增 App…",
        runningAppsRemoveButton: "移除",
        runningAppsListCaption: "只要這些 App 中有任一正在執行（包括背景），就會保持喚醒。",
        automationActive: "因符合自動條件而保持喚醒",
        pauseWhenLockedToggle: "Mac 鎖定時暫停",
        pauseWhenLockedCaption: "鎖定期間會依照正常的睡眠設定，解鎖後繼續剩餘時段。",
        matchAny: "任一",
        matchAll: "所有",
        automationCaptionAll: "僅當所有選定條件都符合時才啟動。"
    )

    static let zhHK = KeepAwakeAutomationStrings(
        automationSection: "自動化",
        automationCaption: "任何所選條件符合時自動啟動。",
        automationOff: "關閉",
        externalDisplayToggle: "外置顯示器",
        externalDisplayActive: "外置顯示器連接期間保持喚醒",
        powerToggle: "電源",
        powerActive: "連接電源期間保持喚醒",
        runningAppsToggle: "應用程式",
        agentWorkToggle: "代理程式運作時",
        agentWorkCaption: "有工作階段正在執行或等候你回覆時，讓電腦保持喚醒。所有工作階段結束一分鐘後，電腦可恢復睡眠。螢幕仍可關閉。使用電池時亦適用。",
        agentWorkCaptionMac: "有工作階段正在執行或等候你回覆時，讓 Mac 保持喚醒。所有工作階段結束一分鐘後，Mac 可恢復睡眠。螢幕仍可關閉。除支援的合蓋顯示模式外，合上機蓋仍會讓 MacBook 進入睡眠。使用電池時亦適用。",
        runningAppsActive: "所選 App 執行期間保持喚醒",
        runningAppsListTitle: "所選 App",
        runningAppsAddButton: "新增 App…",
        runningAppsRemoveButton: "移除",
        runningAppsListCaption: "只要這些 App 中有任何一個正在執行（包括背景），就會保持喚醒。",
        automationActive: "因符合自動條件而保持喚醒",
        pauseWhenLockedToggle: "Mac 鎖定時暫停",
        pauseWhenLockedCaption: "鎖定期間會按正常睡眠設定運作，解鎖後繼續餘下時段。",
        matchAny: "任一",
        matchAll: "所有",
        automationCaptionAll: "只有當所有已選條件都符合時才啟動。"
    )
    static let uk = KeepAwakeAutomationStrings(
        automationSection: "Автоматизація",
        automationCaption: "Запускається, коли будь-яка обрана умова активна.",
        automationOff: "Вимкнено",
        externalDisplayToggle: "Зовнішній дисплей",
        externalDisplayActive: "Активно при підключеному зовнішньому дисплеї",
        powerToggle: "Живлення",
        powerActive: "Активно при підключеному живленні",
        runningAppsToggle: "Програми",
        agentWorkToggle: "Поки агент працює",
        agentWorkCaption: "Комп’ютер не переходить у режим сну, доки сеанс працює або чекає на вашу відповідь. Сон знову доступний через хвилину після завершення всіх сеансів. Екран може вимикатися. Працює і від батареї.",
        agentWorkCaptionMac: "Mac не переходить у режим сну, доки сеанс працює або чекає на вашу відповідь. Сон знову доступний через хвилину після завершення всіх сеансів. Екран може вимикатися. Закриття кришки переводить MacBook у сон, за винятком підтримуваного режиму із закритим дисплеєм. Працює і від батареї.",
        runningAppsActive: "Активно, поки запущена обрана програма",
        runningAppsListTitle: "Обрані програми",
        runningAppsAddButton: "Додати програму…",
        runningAppsRemoveButton: "Видалити",
        runningAppsListCaption: "Режим без сну вмикається, поки будь-яка з цих програм відкрита, навіть у фоновому режимі.",
        automationActive: "Активно, оскільки виконано автоматичну умову",
        pauseWhenLockedToggle: "Призупиняти, коли Mac заблоковано",
        pauseWhenLockedCaption: "Під час блокування діють звичайні правила сну; після розблокування сеанс продовжується.",
        matchAny: "Будь-яка",
        matchAll: "Усі",
        automationCaptionAll: "Запускається лише коли всі обрані умови активні."
    )
    static let pl = KeepAwakeAutomationStrings(
        automationSection: "Automatyzacja",
        automationCaption: "Uruchamia się, gdy spełniony jest dowolny z wybranych warunków.",
        automationOff: "Wyłączone",
        externalDisplayToggle: "Ekran zewnętrzny",
        externalDisplayActive: "Aktywne, gdy podłączony jest ekran zewnętrzny",
        powerToggle: "Zasilanie",
        powerActive: "Aktywne po podłączeniu do zasilania",
        runningAppsToggle: "Aplikacje",
        agentWorkToggle: "Gdy agent pracuje",
        agentWorkCaption: "Nie pozwala komputerowi zasnąć, gdy sesja pracuje lub czeka na Ciebie, i pozwala mu zasnąć minutę po zakończeniu wszystkich sesji. Ekran nadal może się wyłączyć. Działa też na zasilaniu z baterii.",
        agentWorkCaptionMac: "Nie pozwala Macowi zasnąć, gdy któraś sesja pracuje lub czeka na Ciebie, i pozwala mu zasnąć minutę po ich zakończeniu. Ekran nadal może zgasnąć. Zamknięcie pokrywy nadal usypia MacBooka, chyba że działa obsługiwany tryb z zamkniętą pokrywą. Dotyczy to także pracy na baterii.",
        runningAppsActive: "Aktywne, gdy działa wybrana aplikacja",
        runningAppsListTitle: "Wybrane aplikacje",
        runningAppsAddButton: "Dodaj aplikację…",
        runningAppsRemoveButton: "Usuń",
        runningAppsListCaption: "„Nie usypiaj” uruchamia się, gdy któraś z tych aplikacji jest otwarta, nawet w tle.",
        automationActive: "Aktywne, bo spełniony jest warunek automatyczny",
        pauseWhenLockedToggle: "Wstrzymuj, gdy Mac jest zablokowany",
        pauseWhenLockedCaption: "Po zablokowaniu obowiązują zwykłe zasady usypiania, a po odblokowaniu pozostała część sesji jest wznawiana.",
        matchAny: "Dowolny",
        matchAll: "Wszystkie",
        automationCaptionAll: "Uruchamia się tylko wtedy, gdy spełnione są wszystkie wybrane warunki."
    )
}
