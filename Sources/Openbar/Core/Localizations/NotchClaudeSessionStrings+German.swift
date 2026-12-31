// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let de = NotchClaudeSessionStrings(
        title: "Sitzungen",
        summary: "Laufende Sitzungen von Claude Code und Codex und was jede einzelne von dir braucht.",
        settingsDescription: "Liest den Status, den Claude Code und Codex für jede laufende Sitzung auf diesem Mac speichern. Prompts und Antworten bleiben ungelesen, solange du keine Vorschauen einschaltest, und sie verlassen deinen Mac nie.",
        emptyTitle: "Keine laufenden Sitzungen",
        emptyDetail: "Starte Claude Code oder Codex in einem Terminal oder Editor, dann erscheint es hier.",
        generating: "Arbeitet",
        runningTool: "Läuft",
        waitingPermission: "Braucht Erlaubnis",
        waitingInput: "Braucht dich",
        finished: "Fertig",
        idle: "Inaktiv",
        limited: "Limit erreicht",
        resumesFormat: "weiter ab %@",
        limitsSetting: "Planlimits anzeigen",
        limitsSettingHint: "Zeigt ein Limit von Claude, Codex oder Grok in der geschlossenen Insel, sobald es knapp wird, und sagt, wann eine am Limit gestoppte Sitzung weitergeht. Ist der Bereich KI-Agenten aus, liest die Insel die Limits trotzdem dafür.",
        allow: "Erlauben",
        alwaysAllow: "Immer",
        alwaysOn: "Immer: AN",
        alwaysOnHelp: "⌘T. Erlaubt jede Anfrage dieser Codex-Aufgabe, sobald sie kommt. Schaltet sich aus, wenn die Aufgabe endet.",
        alwaysOffHelp: "Erlaubt jede Anfrage dieser Codex-Aufgabe. Zum Ausschalten klicken.",
        cancelAlways: "Abbrechen",
        cancelAlwaysHelp: "Anfragen dieser Aufgabe nicht mehr von selbst erlauben.",
        deny: "Ablehnen",
        plan: "Plan zur Freigabe",
        approvePlan: "Freigeben",
        keepPlanning: "Weiter planen",
        planAuto: "Automodus",
        planAutoHelp: "Plan freigeben und in den Automodus wechseln, in dem ein Prüfmodell kontrolliert, was Claude tut, statt dich zu fragen.",
        planAcceptEdits: "Änderungen annehmen",
        planAcceptEditsHelp: "Plan freigeben und Claude Dateien ohne Rückfrage bearbeiten lassen.",
        planBypass: "Bypass",
        planBypassHelp: "Plan freigeben und bypass permissions einschalten, damit Claude nach nichts mehr fragt.",
        planManual: "Manuell",
        planManualHelp: "Plan freigeben und Claude vor jeder Änderung fragen lassen.",
        answerInTerminal: "Beantworte diese Frage im Terminal.",
        question: "Claude fragt",
        questionCodex: "Codex fragt",
        pickAny: "Wähle alle zutreffenden aus",
        ownAnswer: "Oder schreib deine eigene Antwort…",
        sendAnswer: "Antworten",
        skip: "Überspringen",
        questionHint: "Deine Antwort geht direkt an Claude. Return sendet, was du geschrieben hast, und ⌘N überspringt die Frage.",
        questionHintCodex: "Deine Antwort geht direkt an Codex. Return sendet, was du geschrieben hast, und ⌘N überspringt die Frage.",
        open: "Öffnen",
        enlarge: "Vergrößern",
        leftRunningFormat: "%d weiter aktiv",
        showDetails: "Details anzeigen",
        hideDetails: "Details ausblenden",
        rename: "Umbenennen",
        renamePlaceholder: "Diese Sitzung benennen",
        conversation: "Unterhaltung",
        noMessages: "Noch nichts gesagt.",
        answer: "Zusammenfassung",
        showAllFormat: "Alle %d anzeigen",
        showLess: "Weniger anzeigen",
        shrink: "Verkleinern",
        smallerText: "Kleinerer Text",
        largerText: "Größerer Text",
        sendShortcut: "⌘↩ sendet",
        pasteImages: "⌘V oder hierher ziehen, um Bilder hinzuzufügen",
        removeImage: "Bild entfernen",
        imageFormat: "Bild %d",
        imageUnavailable: "Bild nicht verfügbar",
        send: "Senden",
        replyPlaceholder: "Antwort an Claude…",
        replyPlaceholderCodex: "Antwort an Codex…",
        replyUnavailable: "Antworten erreichen diese Sitzung noch nicht",
        replyUnavailableFormat: "Antworten sind in %@ noch nicht möglich",
        replyKittyRemote: "Schalte die Fernsteuerung in kitty.conf ein, um zu antworten",
        openInFormat: "In %@ öffnen",
        replyWhileWaiting: "Beantworte zuerst die Anfrage",
        replyWhileDialog: "Schließe zuerst den Dialog im Terminal",
        tasksFormat: "%1$d von %2$d Aufgaben",
        subagents: "Subagenten",
        moreSubagentsFormat: "%d weitere",
        recentTools: "Zuletzt",
        lastReply: "Letzte Antwort",
        previewsOff: "Schalte in den Einstellungen Vorschauen ein, um zu sehen, was Claude geschrieben hat.",
        previewsOffCodex: "Schalte in den Einstellungen Vorschauen ein, um zu sehen, was Codex geschrieben hat.",
        permissionNotice: "Braucht Erlaubnis",
        inputNotice: "Wartet auf dich",
        finishedNotice: "Fertig",
        finishedAfterFormat: "Fertig nach %@",
        liveActivity: "Sitzungen neben der Kamera anzeigen",
        autoExpand: "Insel öffnen, wenn eine Sitzung dich braucht",
        autoExpandHint: "Eine Seite, die du schon geöffnet hast, wird nicht ersetzt.",
        waitingSound: "Ton, wenn eine Sitzung wartet",
        waitingSoundHint: "Spielt einen kurzen Ton, wenn eine Sitzung um Erlaubnis bittet, eine Frage stellt oder darauf wartet, dass du einen Plan freigibst. Still bleibt es, wenn eine Runde einfach endet, wenn die Insel die Sitzung schon zeigt und wenn der eigene Terminal-Tab der Sitzung vorne ist.",
        waitingSoundChoice: "Ton",
        playSound: "Abspielen",
        contentPreview: "Vorschauen anzeigen",
        contentPreviewHint: "Zeigt Titel, Befehle, Dateinamen und die Unterhaltung. Sie bleiben im Arbeitsspeicher und werden gelöscht, wenn du das ausschaltest.",
        hooksTitle: "Hooks für Claude Code",
        hooksHint: "Mit Hooks zeigt die Insel, welches Werkzeug läuft, und du kannst dort Berechtigungsanfragen und Fragen von Claude beantworten. Sie werden der settings.json jedes Claude-Kontos unten hinzugefügt, neben deinen eigenen Hooks, vorher mit einer Sicherung. Läuft die App nicht, fragt Claude Code wie gewohnt im Terminal.",
        hooksInstalled: "Installiert",
        hooksMissing: "Nicht installiert",
        installHooks: "Hooks installieren",
        removeHooks: "Hooks entfernen",
        hooksFailedFormat: "Die Einstellungen ließen sich nicht ändern: %@",
        shortcutsHint: "⌘Y erlaubt und ⌘N lehnt ab, auch wenn eine andere App vorne ist.",
        shortcutsHintAlways: "⌘Y erlaubt, ⌘T wählt „Immer“ und ⌘N lehnt ab, auch wenn eine andere App vorne ist.",
        shortcutsHintPlanFormat: "⌘Y gibt mit %@ frei und ⌘N plant weiter, auch wenn eine andere App vorne ist.",
        commandCut: "Zu lang für diese Ansicht. Öffne den ganzen Befehl, bevor du ihn erlaubst.",
        commandControls: "Enthält unsichtbare Zeichen. Öffne den ganzen Befehl, um sie zu sehen, bevor du ihn erlaubst.",
        commandIncomplete: "Der Agent hat nicht den ganzen Befehl geschickt, daher kann er hier nicht erlaubt werden. Lehne ihn ab oder antworte im Agenten.",
        commandTooLarge: "Zu groß, um ihn hier zu öffnen, daher kann er hier nicht erlaubt werden. Lehne ihn ab oder antworte im Agenten.",
        commandOpen: "Der ganze Befehl. Unsichtbare Zeichen erscheinen als ⟦U+XXXX⟧.",
        showCommand: "Alles anzeigen",
        hideCommand: "Ausblenden",
        openingCommand: "Wird geöffnet…",
        commandOpenFailed: "Der Befehl ließ sich nicht öffnen. „Erlauben“ bleibt aus.",
        shortcutsHintInspect: "⌘N lehnt ab. „Erlauben“ geht über die Tasten, sobald der ganze Befehl geöffnet ist.",
        shortcutsHintDenyOnly: "⌘N lehnt ab, auch wenn eine andere App vorne ist.",
        sendFailed: "Dieses Terminal war nicht erreichbar",
        sendWhileWaiting: "Gerade wartet eine Anfrage. Beantworte sie zuerst.",
        sendTypedAsked: "Es hat zuerst etwas gefragt. Deine Worte stehen in seiner Eingabe, nicht gesendet.",
        sendTypedNotSent: "Deine Worte stehen in seiner Eingabe, aber Return ließ sich nicht drücken.",
        bridgeTitle: "Editor-Erweiterung",
        bridgeHint: "Antworten an Sitzungen im Terminal von VS Code, Cursor, Windsurf oder Antigravity laufen über eine kleine Erweiterung, die in dieser App enthalten ist. Sie zeigt ein Terminal oder tippt hinein, aber nur, wenn du darum bittest.",
        codexHint: "Nichts zu installieren. Die Insel spricht mit dem App-Server, den Codex betreibt, solange es geöffnet ist. So gehen Freigaben und Antworten direkt an Codex und nicht über das Terminal.",
        codexConnected: "Verbunden",
        codexNotRunning: "Startet mit Codex",
        codexNotFound: "Nicht auf diesem Mac gefunden",
        installBridge: "Erweiterung installieren",
        updateBridge: "Erweiterung aktualisieren",
        settingsUnreadable: "settings.json ist nicht lesbar und blieb daher unverändert",
        settingsBusy: "Claude Code hat settings.json ständig geändert",
        settingsNoBackup: "Es ließ sich keine Kopie von settings.json anlegen, daher blieb sie unverändert",
        bridgeMissing: "Die Erweiterung fehlt in der App",
        editorMissingFormat: "%@ ist nicht installiert",
        bridgePackageFailed: "Die Erweiterung ließ sich nicht packen",
        bridgeRefusedFormat: "%@ hat die Erweiterung abgelehnt",
        bridgeNoEditors: "Kein VS Code, Cursor, Windsurf oder Antigravity auf diesem Mac",
        openFailed: "Dieses Fenster wurde nicht gefunden",
        backgroundMark: "Hintergrund",
        backgroundHelp: "Läuft im Hintergrund, ohne Terminal. „Öffnen“ verbindet ein Terminal.",
        backgroundStopped: "Gestoppt",
        backgroundFailed: "Fehlgeschlagen",
        backgroundNeedsReply: "Braucht eine Antwort",
        logs: "Protokolle",
        logsTitle: "Letzte Ausgabe",
        logsEmpty: "Noch keine Ausgabe",
        logsGone: "Eine gestoppte Sitzung behält keine Ausgabe. Öffne sie, um sie zurückzuholen.",
        stopSession: "Stoppen",
        stopConfirm: "Diese Sitzung stoppen? Die Unterhaltung bleibt erhalten, und „Öffnen“ holt sie zurück.",
        removeSession: "Entfernen",
        removeConfirm: "Diese Sitzung endgültig entfernen? Claude Code löscht sie und, wenn das sicher ist, auch ihren Worktree.",
        keepSession: "Behalten",
        replyEnded: "Öffne diese Sitzung, um sie fortzusetzen",
        commandFailed: "Claude Code konnte das nicht ausführen",
        newSession: "Neue Sitzung",
        chooseFolder: "Ordner",
        browseFolder: "Durchsuchen…",
        noRecentFolders: "Noch keine letzten Projekte",
        firstPrompt: "Erster Prompt (optional)",
        firstPromptRequired: "Erster Prompt",
        runInBackground: "Hintergrund",
        runInTerminal: "Terminal",
        backgroundOffHelp: "Agent View ist in Claude Code aus, daher können Sitzungen nur im Terminal starten.",
        startSession: "Starten",
        folderNotTrusted: "Claude Code vertraut diesem Ordner noch nicht. Starte es dort einmal im Terminal und antworte mit Ja.",
        folderInUse: "%@ nutzt diesen Ordner, daher bekommt diese Sitzung eine eigene Kopie.",
        folderInUseHelp: "Die Kopie ist ein Git-Worktree, so ändern die beiden Agenten nicht gegenseitig ihre Dateien. Nicht committete Änderungen bleiben im Ordner.",
        ownCopy: "Eigene Kopie",
        folderShared: "Diese Sitzung teilt sich den Ordner mit %@.",
        shareFolder: "Ordner teilen",
        separateFolder: "Eigene Kopie nutzen",
        worktreeFailed: "Der Worktree ließ sich nicht anlegen",
        worktreeMark: "Worktree",
        openWorktree: "Ordner öffnen",
        copyBranch: "Branch kopieren",
        branchCopied: "Kopiert",
        removeWorktree: "Worktree entfernen",
        removeWorktreeConfirm: "Diesen Worktree entfernen? Sein Branch bleibt, samt allen Commits darauf.",
        worktreeUnsaved: "Dieser Worktree hat ungesicherte Änderungen. Trotzdem entfernen?",
        removeAnyway: "Trotzdem entfernen",
        agentPicker: "Agent",
        modelPicker: "Modell",
        defaultModel: "Standard",
        effortPicker: "Aufwand",
        defaultEffort: "Standard",
        backgroundNeedsPrompt: "Im Hintergrund braucht eine Sitzung einen ersten Prompt.",
        codexNotStarted: "Der Hintergrundserver von Codex ist nicht gestartet. Versuch es mit Terminal.",
        codexFailed: "Codex konnte die Sitzung nicht starten",
        background: "Im Hintergrund",
        buddies: "Ein Begleiter für jede Sitzung",
        buddiesHint: "Jede Sitzung und jeder Subagent bekommt einen eigenen Begleiter, zufällig eingekleidet: Clawd für Claude Code, ein kleiner Roboter für Codex. Klicke auf der Seite seiner Sitzung auf einen, um das Outfit zu wechseln.",
        wardrobe: "Kleiderschrank",
        dressUp: "Outfit wechseln",
        dressUpFormat: "Outfit von %@ wechseln",
        surpriseMe: "Überrasch mich",
        ownOutfit: "Zurück zum ursprünglichen Outfit",
        goToSession: "Zur Sitzung",
        shellTitle: "Hülle",
        hatTitle: "Hut",
        eyewearTitle: "Brillen & Masken",
        extrasTitle: "Extras",
        nothing: "Ohne",
        shells: [
            .amber: "Bernstein",
            .clay: "Terrakotta",
            .coral: "Koralle",
            .iris: "Iris",
            .midnight: "Mitternacht",
            .mint: "Minze",
            .moss: "Moos",
            .orchid: "Orchidee",
            .rose: "Rosa",
            .sky: "Himmel",
            .teal: "Petrol",
        ],
        hats: [
            .beanie: "Mütze",
            .beret: "Baskenmütze",
            .bowEars: "Mausohren mit Schleife",
            .cap: "Kappe",
            .chef: "Kochmütze",
            .crown: "Krone",
            .doomHood: "Doctor-Doom-Kapuze",
            .lokiHorns: "Loki-Hörner",
            .mouseEars: "Mausohren",
            .party: "Partyhut",
            .propeller: "Propellermütze",
            .sorcererHat: "Zauberhut",
            .santaHat: "Weihnachtsmütze",
            .pirateHat: "Piratenhut",
            .cowboyHat: "Cowboyhut",
            .graduationCap: "Doktorhut",
            .halo: "Heiligenschein",
            .bunnyEars: "Hasenohren",
            .elfHat: "Elfenmütze",
            .antlers: "Rentiergeweih",
            .earmuffs: "Ohrenschützer",
            .treeHat: "Weihnachtsbaum",
            .snowPile: "Schneehaube",
            .thorHelmet: "Thor-Helm",
            .topHat: "Zylinder",
            .wonderTiara: "Wonder-Woman-Diadem",
        ],
        eyewears: [
            .anaglyph: "3D-Brille",
            .batmanMask: "Batman-Maske",
            .blackPantherMask: "Black-Panther-Maske",
            .captainMask: "Captain-America-Maske",
            .daredevilMask: "Daredevil-Maske",
            .deadpoolMask: "Deadpool-Maske",
            .doomMask: "Doctor-Doom-Maske",
            .flashMask: "Flash-Maske",
            .glasses: "Brille",
            .greenLanternMask: "Green-Lantern-Maske",
            .ironManMask: "Iron-Man-Maske",
            .monocle: "Monokel",
            .robinMask: "Robin-Maske",
            .heartGlasses: "Herzbrille",
            .catEyeGlasses: "Cat-Eye-Brille",
            .pixelShades: "Pixel-Sonnenbrille",
            .skiGoggles: "Skibrille",
            .eyePatch: "Augenklappe",
            .redNose: "Rote Nase",
            .whiteBeard: "Weißer Bart",
            .round: "Runde Brille",
            .shades: "Sonnenbrille",
            .spiderManMask: "Spider-Man-Maske",
            .starLordMask: "Star-Lord-Maske",
            .venomMask: "Venom-Maske",
            .wolverineMask: "Wolverine-Maske",
        ],
        extras: [
            .aquamanTrident: "Aquaman-Dreizack",
            .batarang: "Batman-Batarang",
            .batmanCape: "Batman-Umhang",
            .bow: "Schleife",
            .bowTie: "Fliege",
            .captainShield: "Captain-America-Schild",
            .coffee: "Kaffee",
            .doomCape: "Doctor-Doom-Umhang",
            .fairyWand: "Feenstab",
            .flashEmblem: "Flash-Blitz",
            .flower: "Blume",
            .hawkeyeBow: "Hawkeye-Bogen",
            .headphones: "Kopfhörer",
            .ironReactor: "Iron-Man-Arc-Reaktor",
            .lanternEmblem: "Green-Lantern-Emblem",
            .lanternRing: "Green-Lantern-Ring",
            .magicLamp: "Wunderlampe",
            .balloon: "Luftballon",
            .iceCream: "Eis",
            .candyCane: "Zuckerstange",
            .lollipop: "Lutscher",
            .giftBox: "Geschenk",
            .pizza: "Pizzastück",
            .stringLights: "Lichterkette",
            .cocoa: "Kakao",
            .snowball: "Schneeball",
            .sparkler: "Wunderkerze",
            .mjolnir: "Thor / Mjölnir",
            .scarf: "Schal",
            .strangeCape: "Doctor-Strange-Mantel",
            .strangeSpell: "Doctor-Strange-Zauber",
            .supermanCape: "Superman-Umhang",
            .supermanEmblem: "Superman-Emblem",
            .thorCape: "Thor-Umhang",
            .webShooter: "Spider-Man-Netz",
            .wolverineClaws: "Wolverine-Klauen",
        ]
    ).with {
        $0.language = .de
        $0.progressStyle = "Aufgabenfortschritt"
        $0.progressStyleHint = "Wie die Aufgabenliste einer Sitzung in ihrer Zeile erscheint."
        $0.progressRing = "Ring"
        $0.progressDots = "Punkte"
        $0.progressBar = "Balken"
        $0.awayCard = "Während du weg warst"
        $0.awayCardHint = "Kommst du vom Sperrbildschirm oder aus einer Pause zurück, zeigt dir eine Karte, was deine Sitzungen getan haben."
        $0.awayMinutes = "Pause nach"
        $0.autoExpandOpeningHint = "Ist das aus, zeigen Sitzungen nur einen Hinweis, auch die Karte „Während du weg warst“. Die Insel öffnet sich, wenn du darauf klickst."
        $0.contextUse = "Kontextnutzung anzeigen"
        $0.contextUseHint = "Ein kleiner Ring an jeder Sitzung zeigt, wie voll ihre Unterhaltung ist, und wird gelb und dann rot, bevor der Agent sie komprimiert."
        $0.contextLabel = "Kontext"
        $0.contextFullFormat = "Kontext zu %d %% voll"
        $0.contextSoonFormat = "%@ komprimiert diese Unterhaltung bald"
        $0.compactedAtFormat = "Komprimiert um %@"
        $0.teamTitle = "Team"
        $0.teamTasksTitle = "Aufgaben"
        $0.teamWorking = "Arbeitet"
        $0.teamIdle = "Inaktiv"
        $0.teamWaiting = "Braucht dich"
        $0.teamFailed = "Fehlgeschlagen"
        $0.teamShutDown = "Beendet"
        $0.teamTasksFormat = "Team · %1$d von %2$d Aufgaben"
        $0.teamMembersOne = "Team · %d Teammitglied"
        $0.teamMembersFew = "Team · %d Teammitglieder"
        $0.teamMembersMany = "Team · %d Teammitglieder"
        $0.teamAsksFormat = "Will %@ verwenden"
        $0.teamFailedDetail = "Wegen eines Fehlers gestoppt"
        $0.teamShutDownDetail = "Hat das Team verlassen"
        $0.teamFree = "Wartet auf eine Aufgabe"
        $0.teamBusy = "Beschäftigt"
        $0.teamAskerAfter = " fragt"
        $0.teamWantsToRunFormat = "%1$@ will %2$@ ausführen"
        $0.teamAnswerInLead = "Beantworte das im Terminal des Leads."
        $0.teamReplyLeadOnly = "Um ein Teammitglied im Lead zu erreichen, antworte dem Lead."
        $0.teamReplyToFormat = "Antwort an %@…"
        $0.teamOpenPaneFormat = "Bereich von %@ öffnen"
        $0.teamReplyFailed = "Sein Bereich war nicht erreichbar"
        $0.teamUnowned = "Noch niemand"
        $0.teamSend = "Senden"
        $0.hooksTeamEvents = "Hört auch auf Agententeams: TeammateIdle, TaskCreated und TaskCompleted. Openbar lässt jedes davon durch."
        $0.stop = "Stoppen"
        $0.stopHold = "Halten, um diese Runde zu stoppen"
        $0.stoppedByYou = "Von dir gestoppt"
        $0.compact = "Komprimieren"
        $0.compactInstructions = "Was die Zusammenfassung behalten soll (optional)"
        $0.stopFailed = "Nicht erreichbar. Erledige das in seinem Terminal."
        $0.stopInTerminal = "Im Terminal stoppen"
        $0.quietMenu = "Stummschalten oder ausblenden"
        $0.quietMute = "Stummschalten"
        $0.quietUnmute = "Stummschaltung aufheben"
        $0.quietHide = "Ausblenden"
        $0.quietUnhide = "Wieder anzeigen"
        $0.quietMuteFolder = "Diesen Ordner stummschalten"
        $0.quietUnmuteFolder = "Ordner nicht mehr stummschalten"
        $0.quietHideFolder = "Diesen Ordner ausblenden"
        $0.quietUnhideFolder = "Ordner nicht mehr ausblenden"
        $0.quietMuted = "Stumm"
        $0.quietMutedByFolder = "Mit dem Ordner stummgeschaltet"
        $0.quietHidden = "Ausgeblendet"
        $0.quietShowHidden = "Anzeigen"
        $0.quietHideAgain = "Wieder ausblenden"
        $0.quietHiddenCountFormat = "%d ausgeblendet"
        $0.noticeFromFormat = "Hinweis von %@"
        $0.questionFromFormat = "Frage von %@"
        $0.noticeNow = "jetzt"
        $0.noticeDismiss = "Schließen"
        $0.noticeYes = "Ja"
        $0.noticeNo = "Nein"
        $0.noticeLeftFormat = "Noch %@"
        $0.cliTitle = "Befehlszeilentool"
        $0.cliCaption = "Skripte und Agenten können hier mit openbar notify, openbar ask und openbar mcp Hinweise posten und Fragen stellen."
        $0.cliInstall = "Installieren"
        $0.cliUninstall = "Deinstallieren"
        $0.cliNotInstalled = "Nicht installiert"
        $0.cliInstalledFormat = "Installiert unter %@"
        $0.cliOccupiedFormat = "Unter %@ liegt schon etwas anderes"
        $0.cliCancelled = "Abgebrochen"
        $0.cliFailedFormat = "Das hat nicht geklappt: %@"
        $0.cliMissing = "Diese Kopie von Openbar hat kein Befehlszeilentool."
        $0.cliDocs = "So funktioniert’s"
        $0.quietFolders = "Stumme und ausgeblendete Ordner"
        $0.quietFoldersCaption = "Ein Ordner gilt auch für seine Unterordner und Git-Worktrees. Stumme Sitzungen bleiben in der Liste, ohne Töne, Insel oder Erinnerungen. Ausgeblendete verschwinden aus der Liste, und ihre Berechtigungsanfragen gehen ans Terminal."
        $0.quietFoldersEmpty = "Noch keine Ordner. Nutze „Diesen Ordner stummschalten“ im Menü einer Sitzung oder füge unten einen hinzu."
        $0.quietAddFolder = "Ordner hinzufügen…"
        $0.quietRemove = "Ordner entfernen"
        $0.quietHours = "Ruhezeiten"
        $0.quietHoursCaption = "Keine Töne, und die Insel öffnet sich nicht von selbst. Sitzungen aktualisieren sich weiter in der Liste, und Erinnerungen warten."
        $0.quietFrom = "Von"
        $0.quietTo = "Bis"
        $0.quietDays = "Tage"
        $0.quietAsksThrough = "Berechtigungsanfragen durchlassen"
        $0.quietAsksThroughCaption = "Ein Agent, der auf dich wartet, öffnet die Insel trotzdem. Beendete Runden und Fragen bleiben still."
        $0.quietFocus = "Auch bei aktivem Fokus"
        $0.quietFocusCaption = "Nutzt dieselbe Erkennung wie die Erinnerungen. Ohne Bedienungshilfen zählt nur der Zeitplan."
        $0.detachedAttach = "Verbinden"
        $0.detachedMark = "getrennt"
        $0.detachedHelpFormat = "Kein Terminal zeigt diese %@-Sitzung. „Verbinden“ öffnet sie in einem neuen Fenster."
        $0.attachFailed = "Es ließ sich kein Terminal öffnen"
        $0.inMultiplexerFormat = "In einem %@-Bereich"
        $0.awayWaiting = "wartet auf dich"
        $0.awayError = "wegen eines Fehlers gestoppt"
        $0.awayLimited = "Limit erreicht"
        $0.awayFinished = "fertig"
        $0.awayWorking = "arbeitet noch"
        $0.awayClose = "Schließen"
        $0.minutesFormat = "%d Min."
        $0.hoursMinutesFormat = "%1$d Std. %2$d Min."
        $0.awayFilesFormat = "Geänderte Dateien: %d"
        $0.handoff = "Übergabe"
        $0.handoffWholeSession = "Ganze Sitzung"
        $0.handoffNothingChecked = "Nichts geprüft"
        $0.handoffTurnChanges = "Änderungen in dieser Runde"
        $0.handoffBack = "Zurück"
        $0.handoffOpenTask = "Eine offene Aufgabe"
        $0.handoffPassed = "bestanden"
        $0.handoffFailed = "fehlgeschlagen"
        $0.handoffUnknown = "gelaufen, Ergebnis unbekannt"
        $0.handoffRunning = "läuft"
        $0.handoffFilesOne = "%d Datei"
        $0.handoffFilesFew = "%d Dateien"
        $0.handoffFilesMany = "%d Dateien"
        $0.handoffOpenFormat = "%d offen"
        $0.checkTests = "Tests"
        $0.checkBuild = "Build"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Typprüfung"
        $0.checkFormat = "Formatierung"
        $0.handoffCheckFailedFormat = "%@ fehlgeschlagen"
        $0.groupSessions = "Sitzungen gruppieren"
        $0.groupNone = "Eine Liste"
        $0.groupByProject = "Nach Projekt"
        $0.groupByAgent = "Nach Agent"
        $0.groupingSetting = "Liste gruppieren"
        $0.groupingSettingHint = "Sitzungen eines Projekts oder eines Agenten stehen zusammen unter einer Überschrift, die du einklappen kannst."
        $0.groupFolded = "Eingeklappt"
        $0.groupOpen = "Aufgeklappt"
        $0.groupOpenHint = "Zeigt ihre Sitzungen."
        $0.groupFoldHint = "Blendet ihre Sitzungen aus."
        $0.groupCountFormat = "Sitzungen: %d"
        $0.groupWaitingFormat = "Warten auf dich: %d"
        $0.remindersSetting = "Erinnern"
        $0.remindersSettingHint = "Wenn eine Sitzung wartet und niemand reagiert, öffnet sich die Insel erneut bei ihr und spielt ihren Ton. Nicht, solange ihr eigener Terminal-Tab vorne ist oder der Bildschirm gesperrt ist."
        $0.remindPermission = "Unbeantwortete Berechtigungsanfrage"
        $0.remindQuestion = "Unbeantwortete Frage"
        $0.remindFinished = "Beendete Runde, die niemand angesehen hat"
        $0.remindAfter = "Erinnern nach"
        $0.remindEvery = "Erneut erinnern"
        $0.remindOnce = "Einmal"
        $0.remindEveryFormat = "Alle %d Min."
        $0.remindDuringFocus = "Auch bei aktivem Fokus"
        $0.remindDuringFocusHint = "Erinnert auch, wenn ein Fokus oder „Nicht stören“ aktiv ist. Sonst wartet die Erinnerung, bis das vorbei ist."
        $0.reminderStill = "Wartet noch"
        $0.reminderTitleFormat = "%d Sitzungen warten"
        $0.placementSetting = "Sitzungen anzeigen in"
        $0.placementSettingHint = "Sitzungen erscheinen in der Insel, in einem Panel unter ihrem eigenen Menüleistensymbol oder in beidem. Die Menüleiste funktioniert auch bei ausgeschalteter Insel."
        $0.placementIsland = "Insel"
        $0.placementMenuBar = "Menüleiste"
        $0.placementBoth = "Beides"
        $0.menuBarOpens = "Panel öffnen, wenn eine Sitzung dich braucht"
        $0.menuBarOpensHint = "Nur wenn du auf dem Schreibtisch oder in Openbar bist, wie bei der Insel. Sonst pulsiert das Symbol und die Anfrage wartet."
        $0.menuBarItemName = "Openbar-Sitzungen"
        $0.menuBarWaitingNone = "Nichts wartet auf dich"
        $0.menuBarWaitingOne = "%d Sitzung wartet auf dich"
        $0.menuBarWaitingFew = "%d Sitzungen warten auf dich"
        $0.menuBarWaitingMany = "%d Sitzungen warten auf dich"
        $0.menuBarOpenSessions = "Sitzungen öffnen"
        $0.menuBarOpenAsk = "Öffnen"
        $0.menuBarSettings = "Sitzungseinstellungen…"
        $0.menuBarAsksAction = "Wartende Anfragen zeigen"
        $0.menuBarAnnouncementFormat = "%@ braucht dich"
        $0.queueTitleFormat = "%d wartend"
        $0.allowAll = "Alle erlauben"
        $0.allowAllHelp = "Erlaubt die Anfragen, die sicher aussehen. Die anderen bleiben hier für dich."
        $0.batchApprovals = "Letzte Sammelfreigaben"
        $0.batchApprovalsHint = "Jede Anfrage, die „Alle erlauben“ in der Warteschlange durchgelassen hat, neueste zuerst, mit dem ganzen Befehl oder den Dateipfaden. Einzeln erlaubte Anfragen stehen nicht hier. Die letzten 500 bleiben auf diesem Mac."
        $0.batchApprovalsEmpty = "Über „Alle erlauben“ ist noch nichts durchgegangen."
        $0.batchApprovalsClear = "Leeren"
        $0.batchApprovalsCountFormat = "%d erlaubt"
        $0.queueHeldBackFormat = "Für dich übrig: %d"
        $0.queueReview = "Ansehen"
        $0.queueOpenHelp = "Diese Anfrage auf der Seite ihrer Sitzung öffnen"
        $0.riskUnassessed = "Noch nicht geprüft"
        $0.riskRule = "Deine Einstellungen fragen zuerst"
        $0.riskDeletes = "Löscht Dateien"
        $0.riskOutside = "Außerhalb des Projekts"
        $0.riskNetwork = "Nutzt das Netzwerk"
        $0.riskSystem = "Ändert das System"
        $0.riskRunsCode = "Führt selbst gebauten Code aus"
        $0.riskUnfamiliar = "Unbekanntes Werkzeug"
        $0.autoMark = "auto"
        $0.autoMarkHelpCodex = "Codex läuft hier mit ausgeschalteten Freigaben. Die Insel lässt seine Berechtigungsanfragen durch und bringt dir trotzdem seine Fragen."
        $0.autoMarkHelpClaude = "Claude Code läuft hier mit bypass permissions. Die Insel lässt seine Berechtigungsanfragen durch und bringt dir trotzdem seine Fragen."
        $0.letThroughTitle = "Durchgelassen"
        $0.letThroughAlways = "Immer fortfahren"
        $0.moreLetThroughFormat = "%d weitere"
        $0.rulesTitle = "Regeln"
        $0.rulesCaption = "Erlaube, frage nach oder verweigere, was ein Agent anfragt, bevor eine Karte erscheint. Verweigern geht vor Erlauben, und ein verketteter oder umgeleiteter Befehl passt nie zu Erlauben. Regeln bleiben in Openbar und ändern keine Agent-Einstellungen."
        $0.rulesEmpty = "Noch keine Regeln."
        $0.ruleNew = "Neue Regel"
        $0.ruleAdd = "Regel hinzufügen"
        $0.ruleRemove = "Regel entfernen"
        $0.ruleFolder = "Ordner"
        $0.ruleAgents = "Agenten"
        $0.ruleAllProjects = "Alle Projekte"
        $0.ruleAllAgents = "Alle Agenten"
        $0.ruleOutside = "Nur außerhalb des Projekts"
        $0.ruleRefused = "Nur einfache Wörter: kein ; | & > < $, keine Anführungszeichen oder Klammern."
        $0.ruleActionLabel = "Aktion"
        $0.ruleWhat = "Passt auf"
        $0.makeRule = "Regel erstellen…"
        $0.byRuleTitle = "Per Regel"
        $0.ruleAllow = "Erlauben"
        $0.ruleAsk = "Fragen"
        $0.ruleDeny = "Verweigern"
        $0.ruleCommand = "Befehl"
        $0.ruleEdit = "Dateiänderung"
        $0.ruleTool = "Werkzeug"
        $0.rulePatternCommand = "Erste Wörter, etwa npm test"
        $0.rulePatternEdit = "Datei oder Ordner, etwa src oder *.env"
        $0.rulePatternTool = "Werkzeugname, etwa WebFetch"
        $0.allowedByRuleFormat = "Per Regel erlaubt: %@"
        $0.deniedByRuleFormat = "Per Regel verweigert: %@"
        $0.continueAtFormat = "Fortsetzen um %@"
        $0.continueTitle = "Nach dem Limit fortsetzen"
        $0.continueSwitch = "Selbst fortsetzen"
        $0.continueInFormat = "Weiter in %@"
        $0.continueSending = "Wird fortgesetzt…"
        $0.continuedFormat = "Um %@ fortgesetzt."
        $0.continuedLateFormat = "Verspätet um %@ fortgesetzt: Der Computer schlief beim Zurücksetzen."
        $0.continueGaveUp = "Das Limit wurde sofort wieder erreicht, Openbar versucht es nicht erneut."
        $0.continueFailed = "Openbar konnte nicht in die Sitzung tippen."
        $0.continueAfterLimitSetting = "Nach Zurücksetzen des Limits fortsetzen"
        $0.continueAfterLimitCaption = "Stoppt eine Sitzung an ihrem Planlimit, tippt Openbar eine Minute nach dem Zurücksetzen eine Antwort hinein."
        $0.continueAfterLimitOff = "Aus"
        $0.continueAfterLimitAsk = "Bei jeder Sitzung fragen"
        $0.continueAfterLimitAlways = "Immer"
        $0.continueAfterLimitText = "Antwort"
        $0.continueAfterLimitTextCaption = "Was Openbar in die Sitzung tippt."
        $0.laterStartNow = "Jetzt starten"
        $0.laterStartAt = "Starten um…"
        $0.laterToday = "Heute"
        $0.laterTomorrow = "Morgen"
        $0.laterLimitReset = "Wenn mein Limit zurückgesetzt wird"
        $0.laterHour = "Stunde"
        $0.laterMinute = "Minute"
        $0.laterScheduleFormat = "Starten um %@"
        $0.laterCancel = "Abbrechen"
        $0.laterPast = "Diese Zeit ist schon vorbei."
        $0.laterFull = "Openbar kann keine weiteren Sitzungen planen."
        $0.scheduledTitle = "Geplant"
        $0.scheduledInFormat = "in %@"
        $0.scheduledAtResetFormat = "Beim Zurücksetzen des Limits, %@"
        $0.scheduledMissedFormat = "Verpasst um %@"
        $0.scheduledMissedHelp = "Openbar war zu dieser Zeit geschlossen oder der Computer im Ruhezustand."
        $0.scheduledFailedFormat = "Nicht gestartet: %@"
        $0.scheduledStarting = "Wird gestartet…"
        $0.scheduledNoPrompt = "Kein erster Prompt"
        $0.scheduledEdit = "Bearbeiten"
        $0.scheduledSkip = "Überspringen"
        $0.scheduledSave = "Sichern"
        $0.scheduledCountFormat = "%@ geplant"
        $0.worktreeCopyFiles = "Kopierte Dateien"
        $0.worktreeCopyFilesHelp = "Jeder neue Worktree dieses Repositorys erhält eine Kopie dieser ignorierten Dateien."
        $0.worktreeCopyFilesNone = "Ignorierte Dateien wie .env fehlen im Worktree, solange du sie nicht hinzufügst."
        $0.worktreeCopyFilesNoMatch = "Keine ignorierten Dateien passen zu diesen Mustern."
        $0.worktreeCopyShared = "Aus .worktreeinclude im Repository"
        $0.worktreeCopyAdd = "Datei oder Muster hinzufügen"
        $0.worktreeCopyRemoveFormat = "%@ nicht mehr kopieren"
        $0.worktreeCopyRefused = "Verwende einen Pfad oder ein Muster innerhalb des Repositorys."
        $0.worktreeSetupCommand = "Setup-Befehl"
        $0.worktreeSetupCommandHelp = "Läuft in jedem neuen Worktree, bevor der Agent startet."
        $0.worktreeSetupFromFormat = "Vorschlag aus %@"
        $0.worktreeSetupClaudeHook = "Ein WorktreeCreate-Hook erstellt hier die Worktrees von Claude Code, daher gelten diese Einstellungen nicht."
        $0.worktreeSettingUpTitle = "Wird eingerichtet"
        $0.worktreeSettingUpFormat = "Einrichtung: %@"
        $0.worktreeSetupFailedCodeFormat = "Setup mit Code %@ fehlgeschlagen"
        $0.worktreeSetupFailed = "Setup vorzeitig beendet"
        $0.worktreeSetupNotRun = "Der Setup-Befehl konnte nicht starten"
        $0.worktreeSetupInterrupted = "Openbar wurde während des Setups beendet"
        $0.worktreeSetupCopyFailed = "Einige Dateien konnten nicht kopiert werden"
        $0.worktreeSetupStartAnyway = "Trotzdem starten"
        $0.worktreeSetupTryAgain = "Erneut versuchen"
        $0.worktreeSetupCopiedFormat = "Kopiert: %@"
        $0.worktreeSetupMissedFormat = "Nicht kopiert: %@"
        $0.worktreeSetupOutput = "Setup-Ausgabe"
        $0.sendWhenDone = "Senden, wenn fertig"
        $0.queuedTitle = "Geht rein, sobald sie fertig ist"
        $0.queuedSending = "Wird gesendet…"
        $0.queuedRemove = "Entfernen"
        $0.unsentTitle = "Nicht gesendete Prompts"
        $0.unsentEnded = "Die Sitzung endete, bevor er gesendet wurde."
        $0.unsentFailed = "Openbar konnte ihn nicht senden."
        $0.unsentCopy = "Kopieren"
        $0.unsentCopied = "Kopiert"
        $0.autoModeSetting = "Sitzungen im Automodus ohne die Insel laufen lassen"
        $0.autoModeSettingHint = "Eine Sitzung, die im Modus ohne Rückfragen ihres Agenten gestartet wurde, wartet nie auf der Insel: Claude Code mit bypass permissions, Codex mit ausgeschalteten Freigaben (yolo), Grok CLI in always-approve. Ihre Anfragen laufen sofort durch und werden auf ihrer Seite aufgelistet. Fragen kommen weiterhin zu dir."
        $0.alwaysProceedSetting = "Immer fortfahren"
        $0.alwaysProceedSettingHint = "Die Insel erlaubt jede Berechtigungsanfrage der gewählten Agenten, in jedem Modus, ohne zu fragen. Fragen kommen weiterhin zu dir."
        $0.alwaysProceedConfirmTitleFormat = "Für %@ immer fortfahren?"
        $0.alwaysProceedConfirmMessageFormat = "Die Insel erlaubt dann jeden Befehl und jede Dateiänderung, um die %@ bittet, in jeder Sitzung und jedem Modus, ohne sie dir vorher zu zeigen. Dazu gehören das Löschen von Dateien und der Zugriff aufs Netzwerk. Fragen kommen weiterhin zu dir, und jede erlaubte Anfrage wird auf der Seite der Sitzung aufgelistet."
        $0.alwaysProceedConfirm = "Immer fortfahren"
        $0.cancel = "Abbrechen"
        $0.alwaysProceedOnWarning = "An: Anfragen dieses Agenten werden ohne Rückfrage erlaubt."
        $0.waitingMinutesFormat = "wartet seit %d Min."
        $0.waitingHoursMinutesFormat = "wartet seit %1$d Std. %2$d Min."
        $0.diffNewFile = "Neue Datei"
        $0.diffDeletedFile = "Löscht die Datei"
        $0.diffReplacesFile = "Ersetzt die ganze Datei"
        $0.diffNewCell = "Neue Zelle"
        $0.diffDeletedCell = "Löscht die Zelle"
        $0.diffEveryMatch = "Jeder Treffer"
        $0.diffCellFormat = "Zelle %@"
        $0.diffPlacesFormat = "Stellen: %d"
        $0.diffMovesToFormat = "Wird verschoben nach %@"
        $0.diffMoreLinesOne = "… %d weitere Zeile"
        $0.diffMoreLinesFew = "… %d weitere Zeilen"
        $0.diffMoreLinesMany = "… %d weitere Zeilen"
        $0.diffHiddenLinesOne = "%d unveränderte Zeile"
        $0.diffHiddenLinesFew = "%d unveränderte Zeilen"
        $0.diffHiddenLinesMany = "%d unveränderte Zeilen"
        $0.diffShowLine = "Zeile anzeigen"
        $0.diffShowAllOne = "%d Zeile anzeigen"
        $0.diffShowAllFew = "Alle %d Zeilen anzeigen"
        $0.diffShowAllMany = "Alle %d Zeilen anzeigen"
        $0.diffShowBelowFormat = "%d weitere Zeilen darunter anzeigen"
        $0.diffShowAboveFormat = "%d weitere Zeilen darüber anzeigen"
        $0.diffCountsFormat = "%1$d hinzugefügt, %2$d entfernt"
        $0.diffAdded = "Hinzugefügt"
        $0.diffRemoved = "Entfernt"
        $0.diffUnchanged = "Unverändert"
        $0.diffLineFormat = "%1$@, Zeile %2$d"
        $0.answerInAgentFormat = "Beantworte das in %@."
        $0.onlyAgentAnswersFormat = "Das kann nur %@ beantworten."
        $0.originHelpCowork = "Eine Cowork-Sitzung in Claude Desktop"
        $0.originHelpDesktop = "Eine Sitzung im Code-Tab von Claude Desktop"
        $0.claudeDesktopCodeTab = "Sitzungen im Code-Tab"
        $0.claudeDesktopCodeTabHint = "Sitzungen aus dem Code-Tab von Claude Desktop, mit der Markierung „Desktop“. Sie kommen über die Hooks von Claude Code, daher kannst du Berechtigungen auf der Insel beantworten."
        $0.claudeDesktopCowork = "Cowork-Sitzungen lesen"
        $0.claudeDesktopCoworkHint = "Liest die Sitzungsdateien, die Claude Desktop für Cowork anlegt, ohne sie zu ändern, um die Sitzungen der letzten paar Minuten aufzulisten. Cowork fragt und nimmt Antworten nur in Claude Desktop an."
        $0.replyInAgentFormat = "In %@ antworten"
        $0.agentHooksOutdated = "Braucht ein Update"
        $0.tryAgain = "Erneut versuchen"
        $0.agentOff = "Aus"
        $0.agentTurningOff = "Wird ausgeschaltet…"
        $0.agentConnected = "Verbunden"
        $0.agentConnectedNotFound = "Verbunden, aber nicht auf diesem Mac gefunden"
        $0.agentUpdating = "Wird aktualisiert…"
        $0.agentConnecting = "Wird verbunden…"
        $0.opensInTerminalFormat = "%@ öffnet sich in einem Terminal, mit deinem ersten Prompt."
        $0.agentHooksUnreadable = "Seine Einstellungen ließen sich nicht lesen"
        $0.agentsTitle = "Weitere Agenten"
        $0.agentsHint = "Jeder auf diesem Mac installierte Agent wird einzeln verbunden: Die Insel fügt seine Hooks oder sein Plugin neben deinen eigenen hinzu, nach einer Sicherung. Schaltest du einen Agenten aus, wird nur entfernt, was die Insel hinzugefügt hat."
        $0.agentHintGemini = "Hooks in ~/.gemini/settings.json, neben deinen eigenen. Sitzungen zeigen, was läuft und wann Gemini CLI auf dich wartet. „Erlauben“, „Immer“ und „Ablehnen“ drücken die Tasten seiner Anfrage, wo sein Terminal sie annimmt (Gemini CLI 0.66 oder neuer); sonst antwortest du in Gemini CLI. Antworten werden in sein Terminal getippt."
        $0.agentHintCopilot = "Eine eigene Hooks-Datei der Insel in ~/.copilot/hooks. Sitzungen zeigen, was läuft und wann Copilot CLI auf dich wartet. „Erlauben“, „Immer“ und „Ablehnen“ drücken die Tasten seiner Anfrage, wo sein Terminal sie annimmt (Copilot CLI 1.0.105 oder neuer); sonst antwortest du in Copilot CLI. Antworten werden in sein Terminal getippt."
        $0.agentHintOpenCode = "Ein eigenes Plugin der Insel in ~/.config/opencode/plugins. Es zeigt, was jede Sitzung tut, und du kannst auf der Insel die Berechtigungsanfragen von OpenCode erlauben oder ablehnen und Antworten senden."
        $0.agentHintCursor = "Hooks in ~/.cursor/hooks.json, neben deinen eigenen, für den Agenten von Cursor und cursor-agent. Freigaben bleiben in Cursor; „Öffnen“ bringt dich dorthin."
        $0.agentHintPi = "Eine eigene Erweiterung der Insel in ~/.pi/agent/extensions. Sie zeigt, was jede Sitzung tut, und sendet Antworten von der Insel; Pi fragt nach keinen Berechtigungen, und einen Dialog, den eine andere Erweiterung öffnet, beantwortest du in Pi."
        $0.agentHintVibe = "Hooks in ~/.vibe/hooks.toml, nach deinen eigenen. Sitzungen zeigen, was läuft und wann Mistral Vibe auf dich wartet. Bei Sitzungen, die mit „Neue Sitzung“ gestartet wurden, beantwortest du Freigaben und Fragen hier, über den App-Server von Vibe; selbst gestartete beantwortest du im Terminal, und Antworten werden dort getippt."
        $0.agentHintDevin = "Hooks in ~/.config/devin/config.json, neben deinen eigenen. Sitzungen zeigen, was läuft und wann Devin CLI auf dich wartet; Berechtigungsanfragen beantwortest du im Terminal, und Antworten werden dort getippt."
        $0.agentHintGrok = "Hooks in einer eigenen Datei der Insel in ~/.grok/hooks. Sitzungen zeigen, was läuft und wann Grok CLI auf dich wartet. „Erlauben“ und „Ablehnen“ drücken Return oder Ctrl-C an seiner Anfrage in Terminal, iTerm2, tmux, zellij, WezTerm oder kitty; sonst antwortest du in Grok CLI. Seine Fragen beantwortest du dort, und Antworten werden in sein Terminal getippt."
        $0.agentHintZCode = "Hooks in ~/.zcode/cli/config.json, neben deinen eigenen, für zcode und die ZCode-App. Sitzungen zeigen, was läuft und wann ZCode auf dich wartet. „Erlauben“, „Ablehnen“ und seine Fragen erledigst du hier oder in ZCode, die erste Antwort zählt; Antworten werden in das Terminal einer zcode-Sitzung getippt."
        $0.agentHintQwen = "Hooks in ~/.qwen/settings.json, neben deinen eigenen, für qwen. Sitzungen zeigen, was läuft und wann Qwen Code auf dich wartet. „Erlauben“ und „Ablehnen“ erledigst du auf der Insel, die die Anfrage von Qwen Code hält, bis du antwortest: Drück „Öffnen“, um stattdessen in Qwen Code zu antworten. Auch seine Fragen und Pläne beantwortest du auf der Insel, über Tasten, die in sein Terminal getippt werden; Antworten werden ebenfalls dort getippt."
        $0.agentInEditorFormat = "%@ in %@"
        $0.agentHintCline = "Bei Cline wird nichts hinzugefügt: Die Insel liest die Sitzungen, die Cline in ~/.cline speichert, aus VS Code (und den darauf basierenden Editoren) und aus cline. In der CLI erledigst du „Freigeben“, „Ablehnen“ und seine Fragen auf der Insel, über Tasten, die in sein Terminal getippt werden, oder über den Hub von Cline; Antworten gehen denselben Weg. Die Erweiterung fragt in ihrem eigenen Panel, wohin dich „Öffnen“ bringt."
        $0.agentHintKimi = "Hooks in ~/.kimi-code/config.toml, neben deinen eigenen, für kimi, kimi web und die Kimi-Code-App. Sitzungen zeigen, was läuft und wann Kimi Code auf dich wartet. „Erlauben“, „Immer“, „Ablehnen“, seine Fragen und seine Pläne erledigst du auf der Insel: über Tasten, die in Terminal, iTerm2, tmux, zellij, WezTerm oder kitty in sein Terminal getippt werden, und über den eigenen Server von Kimi in kimi web und der App. Antworten gehen denselben Weg. Kimi Code für VS Code fragt in seinem eigenen Panel, wohin dich „Öffnen“ bringt."
        $0.agentHintGoose = "Bei Goose wird nichts hinzugefügt: Die Insel liest die Sitzungen, die Goose in ~/.local/share/goose speichert, aus goose session, goose run, seiner Desktop-App und goose acp in deinem Editor. In der CLI erledigst du „Erlauben“, „Immer“ und „Ablehnen“ auf der Insel, über Tasten, die in sein Terminal getippt werden, und Antworten gehen denselben Weg. Die Desktop-App und Editoren fragen in ihren eigenen Fenstern, wohin dich „Öffnen“ bringt."
        $0.agentHintOpenClaw = "Ein eigenes Plugin der Insel in ~/.openclaw/extensions, eingeschaltet in openclaw.json neben deinen eigenen Einstellungen. Sitzungen aus openclaw tui, der Control UI und deinen Chat-Apps zeigen, was läuft und wann OpenClaw auf dich wartet. „Erlauben“, „Immer“ und „Ablehnen“ erledigst du auf der Insel für die Befehle, nach denen OpenClaw fragt, sobald du seine exec approvals einschaltest, und Antworten gehen direkt in die Sitzung."
        $0.agentHintAider = "Bei Aider wird nichts hinzugefügt: Die Insel findet aider über seinen Prozess und liest seinen Chatverlauf und sein Terminal. Seine Ja/Nein-Fragen beantwortest du auf der Insel, über Tasten, die in Terminal, iTerm2, tmux, WezTerm oder kitty in sein Terminal getippt werden, wo die Insel die Frage vom Bildschirm lesen kann; sonst antwortest du in Aider. Antworten werden ebenfalls dort getippt."
        $0.agentHintAmp = "Ein eigenes Plugin der Insel in ~/.config/amp/plugins, für amp und die Runner, die deine Amp-Threads bedienen. Threads zeigen, was läuft und wann Amp auf dich wartet. Amp fragt standardmäßig nichts; was deine eigenen Regeln oder Plugins fragen, beantwortest du in Amp, wohin dich „Öffnen“ bringt. Antworten gehen direkt in den Thread."
        $0.agentHintDeepSeek = "Ein eigenes Plugin der Insel in ~/.dsh, geladen über eine Zeile in ~/.dsh/cordis.patch.yml neben deinen eigenen, für dsh web, die DeepSeek-Harness-App, dsh headless und dsh acp. Sitzungen zeigen, was läuft und wann DeepSeek Harness auf dich wartet. „Erlauben“, „Ablehnen“ und seine Fragen erledigst du auf der Insel oder in seinem eigenen Fenster, die erste Antwort zählt, und Antworten gehen direkt in die Sitzung. Eine Änderung am Plugin erreicht ein bereits laufendes dsh erst nach einem Neustart."
        $0.agentHintCodeBuddy = "Hooks in ~/.codebuddy/settings.json, neben deinen eigenen, für codebuddy und die CodeBuddy IDE. Sitzungen zeigen, was läuft und wann CodeBuddy auf dich wartet. „Erlauben“ und „Ablehnen“ erledigst du auf der Insel, die die Anfrage von CodeBuddy Code hält, bis du antwortest: Drück „Öffnen“, um stattdessen in CodeBuddy zu antworten. Auch seine Fragen und Pläne beantwortest du auf der Insel, über Tasten in iTerm2, tmux, zellij, WezTerm, kitty oder Alacritty; Antworten werden in sein Terminal getippt. Die IDE fragt in ihrem eigenen Fenster."
        $0.agentHintCommandCode = "Ein eigener Mod der Insel in ~/.commandcode/mods, für cmd, cmd -p und cmd acp. Sitzungen zeigen, was läuft und wann Command Code auf dich wartet. „Erlauben“, „Ablehnen“ und seine Fragen erledigst du auf der Insel, die die Anfrage von Command Code hält, bis du antwortest: Drück „Öffnen“, um stattdessen in Command Code zu antworten. Einen Plan und die Sicherheitsprüfungen von Command Code beantwortest du in Command Code. Antworten gehen direkt in die Sitzung. Eine bereits laufende Sitzung übernimmt den Mod erst nach einem Neustart."
        $0.agentHintMiniMax = "Hooks in ~/.minimax/hooks.json, neben deinen eigenen, für mcode. Sitzungen zeigen, was läuft und wann MiniMax auf dich wartet. „Erlauben“ und „Ablehnen“ gehen ein paar Sekunden lang auf der Insel, so lange wartet MiniMax auf einen Hook; danach fragt MiniMax in seinem Terminal, wo die Insel trotzdem über Tasten in iTerm2, tmux, zellij, WezTerm, kitty oder Alacritty antwortet. Seine Fragen und Pläne werden genauso beantwortet. Antworten werden in sein Terminal getippt."
        $0.agentHintMiMo = "Ein eigenes Plugin der Insel in ~/.config/mimocode/plugins, für mimo und die Xiaomi-MiMo-App, deren Engine MiMo Code ist. Sitzungen zeigen, was läuft und wann MiMo auf dich wartet. „Erlauben“, „Ablehnen“ und seine Fragen erledigst du auf der Insel oder in MiMo, die erste Antwort zählt, und Antworten gehen direkt in die Sitzung. MiMo lädt Plugins beim Start: Starte ein bereits laufendes mimo oder Xiaomi MiMo nach „Installieren“ einmal neu."
        $0.agentHintOhMyPi = "Eine eigene Erweiterung der Insel in ~/.omp/agent/extensions, für omp. Sitzungen zeigen, was läuft und wann Oh My Pi auf dich wartet. „Erlauben“, „Ablehnen“, Pläne und seine Fragen erledigst du auf der Insel oder in Oh My Pi, die erste Antwort zählt; ein Formular, das die Insel nicht anzeigen kann, eine Sicherheitsprüfung oder ein gesperrter Ordner wird in Oh My Pi beantwortet. Antworten gehen direkt in die Sitzung. Eine bereits laufende Sitzung übernimmt die Erweiterung erst nach einem Neustart."
        $0.agentHintQoder = "Hooks in ~/.qoder/settings.json, neben deinen eigenen, für qodercli und die Qoder IDE. Sitzungen zeigen, was läuft und wann Qoder auf dich wartet. „Erlauben“, „Ablehnen“, „Immer“, seine Fragen und seine Pläne erledigst du auf der Insel oder in Qoder, die erste Antwort zählt, und Antworten werden in sein Terminal getippt. Die IDE fragt in ihrem eigenen Fenster. Für Qoder CN oder QoderWork füge ~/.qoder-cn oder ~/.qoderwork auf der Seite „Hooks“ hinzu."
        $0.agentHintKilo = "Ein eigenes Plugin der Insel in ~/.config/kilo, für kilo, Kilo Desktop und Kilo Code in VS Code und JetBrains, die kilo intern ausführen. Sitzungen zeigen, was läuft und wann Kilo auf dich wartet. „Erlauben“, „Ablehnen“, seine Fragen und seine Pläne erledigst du auf der Insel oder in Kilo, die erste Antwort zählt, und Antworten gehen direkt in die Sitzung. Kilo lädt Plugins beim Start: Starte ein bereits laufendes kilo, Kilo Desktop oder einen bereits geöffneten Editor nach „Installieren“ einmal neu."
        $0.agentHintTrae = "Hooks in ~/.trae/hooks.json, neben deinen eigenen, für die TRAE IDE, ihren SOLO-Modus und ihr Agent-Fenster. Trae führt sie aus, sobald du in Trae Settings › Hooks › Global einschaltest. Sitzungen zeigen, was läuft und wann Trae auf dich wartet; Freigaben und Fragen beantwortest du in Trae. Für TRAE CN füge ~/.trae-cn auf der Seite „Hooks“ hinzu."
        $0.agentHintTraeCli = "Hooks in ~/.trae/cli/hooks.json, neben deinen eigenen, für traecli. TRAE CLI bittet dich einmal, neuen Hooks zu vertrauen: Wähle Trust all und fahre fort. Sitzungen zeigen, was läuft und wann TRAE CLI auf dich wartet. „Erlauben“ und „Ablehnen“ erledigst du auf der Insel, die die Anfrage von TRAE CLI hält, bis du antwortest; öffnest du die Sitzung, fragt es in seinem Terminal. Seine Fragen und Pläne beantwortest du dort, und Antworten werden hineingetippt."
        $0.agentHintKiro = "Eine eigene Hooks-Datei der Insel in ~/.kiro/hooks, für kiro-cli. Sitzungen zeigen, was läuft und wann Kiro CLI auf dich wartet. „Erlauben“ und „Ablehnen“ erledigst du auf der Insel, die die Anfrage von Kiro hält, bis du antwortest; öffnest du die Sitzung, fragt Kiro in seinem Terminal, wo die Insel trotzdem über Tasten in Terminal, iTerm2, tmux, zellij, WezTerm oder kitty antworten kann. Antworten werden ebenfalls dort getippt."
        $0.agentHintDroid = "Hooks in ~/.factory, neben deinen eigenen, für droid. Sitzungen zeigen, was läuft und wann Factory Droid auf dich wartet. „Erlauben“ und „Ablehnen“, seine Fragen und seine Specs erledigst du auf der Insel, über Tasten, die in Terminal, iTerm2, tmux, zellij, WezTerm oder kitty in sein Terminal getippt werden; sonst antwortest du in Factory Droid. Antworten werden ebenfalls dort getippt."
        $0.agentHintHermes = "Hooks in ~/.hermes/config.yaml, neben deinen eigenen, für hermes, seine Terminal-UI und seine App. Hermes bittet dich einmal, jeden neuen Hook zu erlauben: Antworte y in seinem Terminal oder führe einmal hermes --accept-hooks aus. Bis dahin überspringen seine App und sein Gateway sie. „Erlauben“, „Ablehnen“ und seine Fragen erledigst du auf der Insel, ob in seiner Terminal-UI, seiner Ink-UI oder seiner App. Ein sudo-Passwort tippst du weiterhin in Hermes. Chats, die es auf Telegram, Discord und Ähnlichem beantwortet, werden nicht aufgelistet."
        $0.hermesOff = "Schaltest du das ein, fügt die Insel ihre Hooks in ~/.hermes/config.yaml hinzu, neben deinen. Hermes fragt dann einmal in seinem Terminal, bevor es jeden davon ausführt."
        $0.hermesWaitingFormat = "Hermes hat %d der Hooks der Insel noch nicht erlaubt und überspringt sie daher. Antworte y, wenn hermes in einem Terminal fragt, oder führe einmal hermes --accept-hooks aus."
        $0.hermesApproved = "Hermes führt die Hooks der Insel aus. Du kannst seine Berechtigungsanfragen und Fragen auf der Insel beantworten."
        $0.agentHintAntigravity = "Hooks in ~/.gemini/config/hooks.json, neben deinen eigenen, für die App von Antigravity, seine IDE und agy. Sitzungen zeigen, was sein Agent ausführt; Freigaben bleiben in Antigravity, und „Öffnen“ bringt dich dorthin."
        $0.stepProject = "Projekt"
        $0.stepAgent = "Agent"
        $0.stepOptions = "Optionen"
        $0.stepPrompt = "Prompt"
        $0.stepsLabel = "Schritte"
        $0.stepLabelFormat = "Schritt %1$d von %2$d: %3$@"
        $0.previousStep = "Zurück"
        $0.nextStep = "Weiter"
        $0.rememberedProject = "Startet wie beim letzten Mal. Klicke, um zum Prompt zu gehen."
        $0.safeCommands = "Sichere Befehle"
        $0.safeCommandsHelp = "Laufen ohne Rückfrage, nur in dieser Sitzung. Alles andere fragt weiterhin hier."
        $0.safeCountOne = "%d sicherer Befehl"
        $0.safeCountFew = "%d sichere Befehle"
        $0.safeCountMany = "%d sichere Befehle"
        $0.addCommand = "Befehl hinzufügen"
        $0.removeCommand = "Entfernen"
        $0.commandRefused = "Nur einfache Befehle: keine Anführungszeichen, ; | & > $ oder *."
        $0.replyWarpMultiplexer = "Antworten erreichen Warp, wenn die Sitzung in tmux oder zellij läuft"
        $0.unsureNotShownFormat = "Es war nicht sicher, dass der %@-Tab dieser Sitzung vorne ist, daher wurde nichts getippt"
        $0.unsureSeveralFormat = "Mehr als ein %@-Tab sah nach dieser Sitzung aus, daher wurde nichts getippt"
        $0.unsureTakenFormat = "Im %@-Tab dieser Sitzung läuft gerade etwas anderes im Vordergrund, daher wurde nichts getippt"
        $0.replyJetBrainsBridge = "Installiere die JetBrains-Brücke, um zu antworten"
        $0.replyJetBrainsRestartFormat = "Starte %@ neu, um zu antworten"
        $0.bridgeSettings = "Einstellungen"
        $0.jetbrainsTitle = "JetBrains-Brücke"
        $0.jetbrainsNone = "Keine JetBrains-IDEs gefunden"
        $0.jetbrainsHint = "„Öffnen“ findet das Projektfenster einer Sitzung in jeder JetBrains-IDE. Mit dem Brücken-Plugin wählt es auch den Terminal-Tab aus, und Antworten werden hineingetippt. Die IDE lädt das Plugin beim Neustart."
        $0.installPlugin = "Plugin installieren"
        $0.updatePlugin = "Plugin aktualisieren"
        $0.removeBridge = "Entfernen"
        $0.jetbrainsRestartFormat = "Starte %@ neu, um es zu laden"
        $0.jetbrainsRestartRemovedFormat = "Starte %@ neu, um es zu entladen"
        $0.jetbrainsMissing = "Dieser Build von Openbar hat keine JetBrains-Brücke."
        $0.recentShow = "Letzte Sitzungen"
        $0.recentBack = "Laufende Sitzungen"
        $0.recentSearch = "Suchen"
        $0.recentResume = "Fortsetzen"
        $0.recentBackground = "Im Hintergrund fortsetzen"
        $0.recentFork = "Forken"
        $0.recentFolder = "Ordner öffnen"
        $0.recentCopy = "Befehl zum Fortsetzen kopieren"
        $0.recentCopied = "Kopiert"
        $0.recentHide = "Ausblenden"
        $0.recentHidden = "Ausgeblendet"
        $0.recentUndo = "Widerrufen"
        $0.recentClear = "Verlauf leeren"
        $0.recentClearConfirmFormat = "%d entfernen"
        $0.recentEmptyTitle = "Noch nichts da"
        $0.recentEmptyDetail = "Sitzungen erscheinen hier, wenn sie enden."
        $0.recentNoMatches = "Keine Treffer"
        $0.recentFinished = "Beendet"
        $0.recentStopped = "Gestoppt"
        $0.recentLimit = "Limit erreicht"
        $0.recentLimitResetsFormat = "Neues Limit ab %@"
        $0.recentWorktreeGone = "Worktree entfernt"
        $0.recentRecreate = "Neu anlegen"
        $0.recentMainFolder = "Hauptordner"
        $0.recentFolderGone = "Ordner existiert nicht mehr"
        $0.recentFailed = "Hat nicht geklappt"
        $0.recentMore = "Mehr"
        $0.recentAskPlaceholder = "Was soll als Nächstes passieren?"
        $0.recentSetting = "Letzte Sitzungen"
        $0.recentSettingHelp = "Beendete Sitzungen, bereit zum Fortsetzen. Ausblenden oder Leeren rührt die eigenen Dateien des Agenten nie an."
        $0.recentDays = "Aufbewahren für"
        $0.recentDaysOne = "%d Tag"
        $0.recentDaysFew = "%d Tage"
        $0.recentDaysMany = "%d Tage"
        $0.running = "Läuft"
        $0.runningStop = "Stoppen"
        $0.runningStopHold = "Halten, um es mit allem, was es gestartet hat, zu stoppen"
        $0.runningStopFailed = "Ließ sich nicht stoppen. Zum erneuten Versuch halten."
        $0.runningOpenPortFormat = "%@ im Browser öffnen"
        $0.runningCountFormat = "%d aktiv"
        $0.endedMark = "Beendet"
        $0.endedReply = "Der Agent wurde beendet; was er laufen ließ, steht unten."
        $0.runningGuess = "Nicht unter dem Agenten: über Ordner und Startzeit der Sitzung zugeordnet. Dort stoppen, wo es läuft."
        $0.asksYou = "Hat eine Frage"
        $0.shortSummary = "Kurze Zusammenfassung"
        $0.shortSummaryCaption = "Ein Satz für jeden beendeten Durchgang: was erledigt wurde und was die Sitzung von dir braucht."
        $0.shortSummaryFound = "Wenn vorhanden"
        $0.shortSummaryAsk = "Den Agenten bitten"
        $0.shortSummaryAskCaption = "Jeder Prompt bittet den Agenten auch, seine Antwort mit einer Zeile für Openbar zu beenden. Das kostet einige Tokens, und die Zeile steht auch im Terminal."
        $0.shortSummaryPreviewsFormat = "Schalte zuerst „%@“ ein."
    }
}
