// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let pl = NotchClaudeSessionStrings(
        title: "Sesje",
        summary: "Uruchomione sesje Claude Code i Codex oraz to, czego od Ciebie potrzebują.",
        settingsDescription: "Odczytuje stan, który Claude Code i Codex zapisują dla każdej uruchomionej sesji na tym Macu. Prompty i odpowiedzi nie są czytane, dopóki nie włączysz podglądów, i nigdy nie opuszczają Maca.",
        emptyTitle: "Brak uruchomionych sesji",
        emptyDetail: "Uruchom Claude Code lub Codex w terminalu albo edytorze, a sesja pojawi się tutaj.",
        generating: "Pracuje",
        runningTool: "W toku",
        waitingPermission: "Potrzebuje zgody",
        waitingInput: "Czeka na Ciebie",
        finished: "Gotowe",
        idle: "Bezczynna",
        limited: "Osiągnięto limit",
        resumesFormat: "wznowienie: %@",
        limitsSetting: "Pokazuj limity planu",
        limitsSettingHint: "Pokazuje na pasku limit Claude, Codex lub Grok, gdy się zbliża, i informuje, kiedy sesja zatrzymana na limicie ruszy dalej. Gdy sekcja AI jest wyłączona, wyspa nadal odczytuje w tym celu limity.",
        allow: "Zezwól",
        alwaysAllow: "Zawsze",
        alwaysOn: "Zawsze: WŁ.",
        alwaysOnHelp: "⌘T. Akceptuje każdą prośbę tego zadania Codex od razu. Wyłącza się po zakończeniu zadania.",
        alwaysOffHelp: "Wszystkie prośby tego zadania Codex są akceptowane. Kliknij, aby to wyłączyć.",
        cancelAlways: "Anuluj",
        cancelAlwaysHelp: "Przestań automatycznie akceptować prośby tego zadania.",
        deny: "Odmów",
        plan: "Plan do zatwierdzenia",
        approvePlan: "Zatwierdź",
        keepPlanning: "Planuj dalej",
        planAuto: "Tryb automatyczny",
        planAutoHelp: "Zatwierdza plan i przełącza w tryb automatyczny, w którym działania Claude sprawdza model recenzujący, zamiast pytać Ciebie.",
        planAcceptEdits: "Akceptuj edycje",
        planAcceptEditsHelp: "Zatwierdza plan i pozwala Claude edytować pliki bez pytania.",
        planBypass: "Bez pytań",
        planBypassHelp: "Zatwierdza plan i pomija uprawnienia, więc Claude o nic nie pyta.",
        planManual: "Ręcznie",
        planManualHelp: "Zatwierdza plan, a Claude pyta przed każdą edycją.",
        answerInTerminal: "Na to odpowiedz w terminalu.",
        question: "Claude pyta",
        questionCodex: "Codex pyta",
        pickAny: "Zaznacz wszystkie pasujące",
        ownAnswer: "Albo wpisz własną odpowiedź…",
        sendAnswer: "Odpowiedz",
        skip: "Pomiń",
        questionHint: "Odpowiedź trafia prosto do Claude. Return wysyła wpisany tekst, a ⌘N pomija pytanie.",
        questionHintCodex: "Odpowiedź trafia prosto do Codex. Return wysyła wpisany tekst, a ⌘N pomija pytanie.",
        open: "Otwórz",
        enlarge: "Powiększ",
        leftRunningFormat: "Nadal działa: %d",
        showDetails: "Pokaż szczegóły",
        hideDetails: "Ukryj szczegóły",
        rename: "Zmień nazwę",
        renamePlaceholder: "Nazwij tę sesję",
        conversation: "Rozmowa",
        noMessages: "Nic tu jeszcze nie ma.",
        answer: "Podsumowanie",
        showAllFormat: "Pokaż wszystkie (%d)",
        showLess: "Pokaż mniej",
        shrink: "Zmniejsz",
        smallerText: "Mniejszy tekst",
        largerText: "Większy tekst",
        sendShortcut: "⌘↩ wysyła",
        pasteImages: "⌘V lub upuszczenie dodaje obrazy",
        removeImage: "Usuń obraz",
        imageFormat: "Obraz %d",
        imageUnavailable: "Obraz niedostępny",
        send: "Wyślij",
        replyPlaceholder: "Odpowiedz Claude…",
        replyPlaceholderCodex: "Odpowiedz Codex…",
        replyUnavailable: "Do tej sesji nie można jeszcze wysyłać odpowiedzi",
        replyUnavailableFormat: "Odpowiedzi nie są jeszcze dostępne w %@",
        replyKittyRemote: "Aby odpowiadać, włącz zdalne sterowanie w kitty.conf",
        openInFormat: "Otwórz w %@",
        replyWhileWaiting: "Najpierw odpowiedz na pytanie",
        replyWhileDialog: "Najpierw zamknij okno dialogowe w terminalu",
        tasksFormat: "Zadania: %1$d z %2$d",
        subagents: "Subagenci",
        moreSubagentsFormat: "jeszcze %d",
        recentTools: "Ostatnie",
        lastReply: "Ostatnia odpowiedź",
        previewsOff: "Włącz podglądy w Ustawieniach, aby widzieć, co pisze Claude.",
        previewsOffCodex: "Włącz podglądy w Ustawieniach, aby widzieć, co pisze Codex.",
        permissionNotice: "Potrzebuje zgody",
        inputNotice: "Czeka na Ciebie",
        finishedNotice: "Gotowe",
        finishedAfterFormat: "Gotowe po %@",
        liveActivity: "Pokazuj sesje obok kamery",
        autoExpand: "Otwieraj wyspę, gdy sesja Cię potrzebuje",
        autoExpandHint: "Nie zastąpi strony, którą masz już otwartą.",
        waitingSound: "Dźwięk, gdy sesja czeka",
        waitingSoundHint: "Odtwarza krótki dźwięk, gdy sesja prosi o zgodę, zadaje pytanie lub czeka na zatwierdzenie planu. Milczy, gdy tura po prostu się kończy, gdy wyspa już pokazuje sesję i gdy na wierzchu jest karta terminala tej sesji.",
        waitingSoundChoice: "Dźwięk",
        playSound: "Odtwórz",
        contentPreview: "Pokazuj podglądy",
        contentPreviewHint: "Pokazuje tytuły, polecenia, nazwy plików i rozmowę. Są tylko w pamięci i znikają po wyłączeniu tej opcji.",
        hooksTitle: "Hooki Claude Code",
        hooksHint: "Dzięki hookom wyspa pokazuje, które narzędzie działa, oraz odpowiada na prośby o zgodę i pytania Claude. Są dodawane do pliku settings.json każdego z poniższych kont Claude, obok Twoich własnych hooków, po wykonaniu kopii zapasowej. Gdy aplikacja nie działa, Claude Code pyta w terminalu jak zwykle.",
        hooksInstalled: "Zainstalowane",
        hooksMissing: "Nie zainstalowano",
        installHooks: "Zainstaluj hooki",
        removeHooks: "Usuń hooki",
        hooksFailedFormat: "Nie udało się zmienić ustawień: %@",
        shortcutsHint: "⌘Y zezwala, a ⌘N odmawia, także gdy na wierzchu jest inna aplikacja.",
        shortcutsHintAlways: "⌘Y zezwala, ⌘T wybiera Zawsze, a ⌘N odmawia, nawet gdy na wierzchu jest inna aplikacja.",
        shortcutsHintPlanFormat: "⌘Y zatwierdza z opcją %@, a ⌘N planuje dalej, nawet gdy na wierzchu jest inna aplikacja.",
        commandCut: "Za długie, by pokazać je tutaj. Zanim zezwolisz, otwórz całe polecenie.",
        commandControls: "Zawiera niewidoczne znaki. Zanim zezwolisz, otwórz całe polecenie, aby je zobaczyć.",
        commandIncomplete: "Agent nie przesłał całego polecenia, więc nie można na nie tu zezwolić. Odmów lub odpowiedz w agencie.",
        commandTooLarge: "Za duże, by je tu otworzyć, więc nie można na nie tu zezwolić. Odmów lub odpowiedz w agencie.",
        commandOpen: "Całe polecenie. Niewidoczne znaki są pokazane jako ⟦U+XXXX⟧.",
        showCommand: "Pokaż całość",
        hideCommand: "Ukryj",
        openingCommand: "Otwieranie…",
        commandOpenFailed: "Nie udało się otworzyć polecenia. Zezwolenie pozostaje niedostępne.",
        shortcutsHintInspect: "⌘N odmawia. Przycisk Zezwól działa po otwarciu całego polecenia.",
        shortcutsHintDenyOnly: "⌘N odmawia, także gdy na wierzchu jest inna aplikacja.",
        sendFailed: "Nie udało się połączyć z tym terminalem",
        sendWhileWaiting: "Sesja czeka teraz na odpowiedź. Najpierw jej udziel.",
        sendTypedAsked: "Sesja zdążyła o coś zapytać. Twój tekst jest w jej polu wpisywania, ale nie został wysłany.",
        sendTypedNotSent: "Twój tekst jest w polu wpisywania sesji, ale nie udało się nacisnąć Return.",
        bridgeTitle: "Rozszerzenie edytora",
        bridgeHint: "Odpowiedzi do sesji w terminalu VS Code, Cursor, Windsurf lub Antigravity przechodzą przez małe rozszerzenie dołączone do tej aplikacji. Pokazuje terminal lub wpisuje w nim tekst tylko na Twoją prośbę.",
        codexHint: "Nie trzeba nic instalować. Wyspa rozmawia z serwerem, który Codex uruchamia, gdy jest otwarty, więc zgody i odpowiedzi trafiają do samego Codex, a nie przez terminal.",
        codexConnected: "Połączono",
        codexNotRunning: "Uruchamia się razem z Codex",
        codexNotFound: "Nie znaleziono na tym Macu",
        installBridge: "Zainstaluj rozszerzenie",
        updateBridge: "Zaktualizuj rozszerzenie",
        settingsUnreadable: "Nie można odczytać settings.json, więc plik pozostał bez zmian",
        settingsBusy: "Claude Code ciągle zmieniał settings.json",
        settingsNoBackup: "Nie udało się zachować kopii settings.json, więc plik pozostał bez zmian",
        bridgeMissing: "W aplikacji brakuje rozszerzenia",
        editorMissingFormat: "%@: nie zainstalowano",
        bridgePackageFailed: "Nie udało się przygotować pakietu rozszerzenia",
        bridgeRefusedFormat: "%@ odrzuca rozszerzenie",
        bridgeNoEditors: "Na tym Macu nie ma VS Code, Cursor, Windsurf ani Antigravity",
        openFailed: "Nie znaleziono tego okna",
        backgroundMark: "W tle",
        backgroundHelp: "Działa w tle, bez terminala. Przycisk Otwórz go dołącza.",
        backgroundStopped: "Zatrzymano",
        backgroundFailed: "Błąd",
        backgroundNeedsReply: "Czeka na odpowiedź",
        logs: "Logi",
        logsTitle: "Ostatnie wyjście",
        logsEmpty: "Nic jeszcze nie wypisano",
        logsGone: "Zatrzymana sesja nie przechowuje wyjścia. Otwórz ją, aby ją przywrócić.",
        stopSession: "Zatrzymaj",
        stopConfirm: "Zatrzymać tę sesję? Rozmowa zostanie zachowana, a przycisk Otwórz ją przywróci.",
        removeSession: "Usuń",
        removeConfirm: "Usunąć tę sesję na dobre? Claude Code ją skasuje, a wraz z nią jej worktree, jeśli to bezpieczne.",
        keepSession: "Zachowaj",
        replyEnded: "Otwórz tę sesję, aby ją kontynuować",
        commandFailed: "Claude Code nie mógł tego zrobić",
        newSession: "Nowa sesja",
        chooseFolder: "Folder",
        browseFolder: "Przeglądaj…",
        noRecentFolders: "Brak ostatnich projektów",
        firstPrompt: "Pierwszy prompt (opcjonalnie)",
        firstPromptRequired: "Pierwszy prompt",
        runInBackground: "W tle",
        runInTerminal: "Terminal",
        backgroundOffHelp: "Agent View jest wyłączony w Claude Code, więc sesje można uruchamiać tylko w terminalu.",
        startSession: "Rozpocznij",
        folderNotTrusted: "Claude Code nie ufa jeszcze temu folderowi. Uruchom go raz w terminalu i potwierdź.",
        ownWorktree: "Osobny worktree",
        ownWorktreeHelp: "Uruchamia sesję w jej własnym worktree git, więc sesje w jednym projekcie nie zmieniają sobie nawzajem plików.",
        worktreeNamePlaceholder: "Nazwa worktree",
        worktreeNotRepo: "To nie jest repozytorium git, więc sesja działa w folderze.",
        worktreeFromHead: "Niezatwierdzone zmiany zostają tutaj. Worktree zaczyna od ostatniego commita.",
        worktreeFailed: "Nie udało się utworzyć worktree",
        worktreeMark: "Worktree",
        openWorktree: "Otwórz folder",
        copyBranch: "Kopiuj gałąź",
        branchCopied: "Skopiowano",
        removeWorktree: "Usuń worktree",
        removeWorktreeConfirm: "Usunąć ten worktree? Jego gałąź zostanie wraz ze wszystkimi commitami.",
        worktreeUnsaved: "Ten worktree ma niezapisane zmiany. Usunąć mimo to?",
        removeAnyway: "Usuń mimo to",
        agentPicker: "Agent",
        modelPicker: "Model",
        defaultModel: "Domyślny",
        effortPicker: "Wysiłek",
        defaultEffort: "Domyślny",
        backgroundNeedsPrompt: "Sesja w tle wymaga pierwszego promptu.",
        codexNotStarted: "Serwer Codex działający w tle nie uruchomił się. Spróbuj w terminalu.",
        codexFailed: "Codex nie mógł uruchomić sesji",
        background: "W tle",
        buddies: "Towarzysz dla każdej sesji",
        buddiesHint: "Każda sesja i każdy podagent dostaje własnego towarzysza w losowym stroju: Clawd dla Claude Code, mały robot dla Codex. Kliknij go na stronie sesji, aby zmienić strój.",
        wardrobe: "Garderoba",
        dressUp: "Zmień strój",
        dressUpFormat: "Zmień strój: %@",
        surpriseMe: "Zaskocz mnie",
        ownOutfit: "Przywróć pierwotny strój",
        goToSession: "Przejdź do niej",
        shellTitle: "Skorupa",
        hatTitle: "Nakrycie głowy",
        eyewearTitle: "Okulary i maski",
        extrasTitle: "Dodatki",
        nothing: "Brak",
        shells: [
            .amber: "Bursztyn",
            .clay: "Glina",
            .coral: "Koral",
            .iris: "Irys",
            .midnight: "Północ",
            .mint: "Mięta",
            .moss: "Mech",
            .orchid: "Orchidea",
            .rose: "Róż",
            .sky: "Błękit",
            .teal: "Morski",
        ],
        hats: [
            .beanie: "Czapka zimowa",
            .beret: "Beret",
            .bowEars: "Mysie uszy z kokardą",
            .cap: "Czapka z daszkiem",
            .chef: "Czapka kucharska",
            .crown: "Korona",
            .doomHood: "Kaptur Doktora Dooma",
            .lokiHorns: "Rogi Lokiego",
            .mouseEars: "Mysie uszy",
            .party: "Czapeczka imprezowa",
            .propeller: "Czapka ze śmigiełkiem",
            .sorcererHat: "Kapelusz czarodzieja",
            .santaHat: "Czapka Mikołaja",
            .pirateHat: "Kapelusz pirata",
            .cowboyHat: "Kapelusz kowbojski",
            .graduationCap: "Biret",
            .halo: "Aureola",
            .bunnyEars: "Królicze uszy",
            .elfHat: "Czapka elfa",
            .antlers: "Poroże renifera",
            .earmuffs: "Nauszniki",
            .treeHat: "Choinka",
            .snowPile: "Czapa śniegu",
            .thorHelmet: "Hełm Thora",
            .topHat: "Cylinder",
            .wonderTiara: "Tiara Wonder Woman",
        ],
        eyewears: [
            .anaglyph: "Okulary 3D",
            .batmanMask: "Maska Batmana",
            .blackPantherMask: "Maska Czarnej Pantery",
            .captainMask: "Maska Kapitana Ameryki",
            .daredevilMask: "Maska Daredevila",
            .deadpoolMask: "Maska Deadpoola",
            .doomMask: "Maska Doktora Dooma",
            .flashMask: "Maska Flasha",
            .glasses: "Okulary",
            .greenLanternMask: "Maska Zielonej Latarni",
            .ironManMask: "Maska Iron Mana",
            .monocle: "Monokl",
            .robinMask: "Maska Robina",
            .heartGlasses: "Okulary serduszka",
            .catEyeGlasses: "Okulary kocie oczy",
            .pixelShades: "Pikselowe okulary",
            .skiGoggles: "Gogle narciarskie",
            .eyePatch: "Opaska na oko",
            .redNose: "Czerwony nos",
            .whiteBeard: "Biała broda",
            .round: "Okrągłe okulary",
            .shades: "Okulary przeciwsłoneczne",
            .spiderManMask: "Maska Spider-Mana",
            .starLordMask: "Maska Star-Lorda",
            .venomMask: "Maska Venoma",
            .wolverineMask: "Maska Wolverine’a",
        ],
        extras: [
            .aquamanTrident: "Trójząb Aquamana",
            .batarang: "Batarang Batmana",
            .batmanCape: "Peleryna Batmana",
            .bow: "Kokarda",
            .bowTie: "Muszka",
            .captainShield: "Tarcza Kapitana Ameryki",
            .coffee: "Kawa",
            .doomCape: "Peleryna Doktora Dooma",
            .fairyWand: "Różdżka wróżki",
            .flashEmblem: "Błyskawica Flasha",
            .flower: "Kwiatek",
            .hawkeyeBow: "Łuk Hawkeye’a",
            .headphones: "Słuchawki",
            .ironReactor: "Reaktor łukowy Iron Mana",
            .lanternEmblem: "Emblemat Zielonej Latarni",
            .lanternRing: "Pierścień Zielonej Latarni",
            .magicLamp: "Magiczna lampa",
            .balloon: "Balon",
            .iceCream: "Lody",
            .candyCane: "Świąteczna laska cukrowa",
            .lollipop: "Lizak",
            .giftBox: "Prezent",
            .pizza: "Kawałek pizzy",
            .stringLights: "Światełka",
            .cocoa: "Kakao",
            .snowball: "Śnieżka",
            .sparkler: "Zimny ogień",
            .mjolnir: "Thor / Mjolnir",
            .scarf: "Szalik",
            .strangeCape: "Płaszcz Doktora Strange’a",
            .strangeSpell: "Zaklęcie Doktora Strange’a",
            .supermanCape: "Peleryna Supermana",
            .supermanEmblem: "Emblemat Supermana",
            .thorCape: "Peleryna Thora",
            .webShooter: "Sieć Spider-Mana",
            .wolverineClaws: "Szpony Wolverine’a",
        ]
    ).with {
        $0.language = .pl
        $0.progressStyle = "Postęp zadań"
        $0.progressStyleHint = "Jak lista zadań sesji wygląda w jej wierszu."
        $0.progressRing = "Pierścień"
        $0.progressDots = "Kropki"
        $0.progressBar = "Pasek"
        $0.awayCard = "Pod Twoją nieobecność"
        $0.awayCardHint = "Po powrocie z ekranu blokady lub przerwy jedna karta pokazuje, co zrobiły Twoje sesje."
        $0.awayMinutes = "Przerwa po"
        $0.autoExpandOpeningHint = "Po wyłączeniu sesje pokazują tylko komunikat, łącznie z kartą „Pod Twoją nieobecność”. Wyspa otwiera się po jego kliknięciu."
        $0.contextUse = "Pokazuj zapełnienie kontekstu"
        $0.contextUseHint = "Mały pierścień przy każdej sesji pokazuje, jak zapełniona jest rozmowa. Zmienia kolor na bursztynowy, a potem czerwony, zanim agent ją skompaktuje."
        $0.contextLabel = "Kontekst"
        $0.contextFullFormat = "Kontekst zapełniony w %d%%"
        $0.contextSoonFormat = "%@ wkrótce skompaktuje tę rozmowę"
        $0.compactedAtFormat = "Skompaktowano: %@"
        $0.teamTitle = "Zespół"
        $0.teamTasksTitle = "Zadania"
        $0.teamWorking = "Pracuje"
        $0.teamIdle = "Bezczynny"
        $0.teamWaiting = "Czeka na Ciebie"
        $0.teamFailed = "Błąd"
        $0.teamShutDown = "Wyłączony"
        $0.teamTasksFormat = "Zespół · zadania: %1$d z %2$d"
        $0.teamMembersOne = "Zespół · %d członek"
        $0.teamMembersFew = "Zespół · %d członków"
        $0.teamMembersMany = "Zespół · %d członków"
        $0.teamAsksFormat = "Prosi o użycie: %@"
        $0.teamFailedDetail = "Zatrzymano z powodu błędu"
        $0.teamShutDownDetail = "Opuścił zespół"
        $0.teamFree = "Czeka na zadanie"
        $0.teamBusy = "Zajęty"
        $0.teamAskerAfter = " pyta"
        $0.teamWantsToRunFormat = "%1$@ chce uruchomić %2$@"
        $0.teamAnswerInLead = "Odpowiedz w terminalu lidera."
        $0.teamReplyLeadOnly = "Aby zwrócić się do członka zespołu działającego w sesji lidera, odpowiedz liderowi."
        $0.teamReplyToFormat = "Odpowiedz: %@…"
        $0.teamOpenPaneFormat = "Otwórz panel: %@"
        $0.teamReplyFailed = "Nie udało się połączyć z jego panelem"
        $0.teamUnowned = "Jeszcze nikt"
        $0.teamSend = "Wyślij"
        $0.hooksTeamEvents = "Śledzi też zespoły agentów: TeammateIdle, TaskCreated i TaskCompleted. Openbar przepuszcza każde z tych zdarzeń."
        $0.stop = "Zatrzymaj"
        $0.stopHold = "Przytrzymaj, aby zatrzymać tę turę"
        $0.stoppedByYou = "Zatrzymano przez Ciebie"
        $0.compact = "Kompaktuj"
        $0.compactInstructions = "Co zachować w podsumowaniu (opcjonalnie)"
        $0.stopFailed = "Nie udało się połączyć. Zrób to w jej terminalu."
        $0.stopInTerminal = "Zatrzymaj ją w jej terminalu"
        $0.quietMenu = "Wycisz lub ukryj"
        $0.quietMute = "Wycisz"
        $0.quietUnmute = "Wyłącz wyciszenie"
        $0.quietHide = "Ukryj"
        $0.quietUnhide = "Pokaż ponownie"
        $0.quietMuteFolder = "Wycisz ten folder"
        $0.quietUnmuteFolder = "Wyłącz wyciszenie tego folderu"
        $0.quietHideFolder = "Ukryj ten folder"
        $0.quietUnhideFolder = "Przestań ukrywać ten folder"
        $0.quietMuted = "Wyciszona"
        $0.quietMutedByFolder = "Wyciszona razem z folderem"
        $0.quietHidden = "Ukryta"
        $0.quietShowHidden = "Pokaż"
        $0.quietHideAgain = "Ukryj ponownie"
        $0.quietHiddenCountFormat = "Ukryte: %d"
        $0.noticeFromFormat = "Komunikat od: %@"
        $0.questionFromFormat = "Pytanie od: %@"
        $0.noticeNow = "teraz"
        $0.noticeDismiss = "Zamknij"
        $0.noticeYes = "Tak"
        $0.noticeNo = "Nie"
        $0.noticeLeftFormat = "Zostało: %@"
        $0.cliTitle = "Narzędzie wiersza poleceń"
        $0.cliCaption = "Skrypty i agenci mogą tu publikować komunikaty i zadawać pytania za pomocą openbar notify, openbar ask i openbar mcp."
        $0.cliInstall = "Zainstaluj"
        $0.cliUninstall = "Odinstaluj"
        $0.cliNotInstalled = "Nie zainstalowano"
        $0.cliInstalledFormat = "Zainstalowano w %@"
        $0.cliOccupiedFormat = "W %@ jest już coś innego"
        $0.cliCancelled = "Anulowano"
        $0.cliFailedFormat = "Nie udało się: %@"
        $0.cliMissing = "Ta kopia Openbar nie zawiera narzędzia wiersza poleceń."
        $0.cliDocs = "Jak to działa"
        $0.quietFolders = "Wyciszone i ukryte foldery"
        $0.quietFoldersCaption = "Folder obejmuje podfoldery i worktree git. Wyciszone sesje zostają na liście, ale bez dźwięków, otwierania wyspy i przypomnień. Ukryte znikają z listy, a ich prośby o zgodę trafiają do terminala."
        $0.quietFoldersEmpty = "Nie ma jeszcze folderów. Użyj „Wycisz ten folder” w menu sesji lub dodaj folder poniżej."
        $0.quietAddFolder = "Dodaj folder…"
        $0.quietRemove = "Usuń folder"
        $0.quietHours = "Godziny ciszy"
        $0.quietHoursCaption = "Bez dźwięków, a wyspa nie otwiera się sama. Sesje nadal aktualizują się na liście, a przypomnienia czekają."
        $0.quietFrom = "Od"
        $0.quietTo = "Do"
        $0.quietDays = "Dni"
        $0.quietAsksThrough = "Przepuszczaj prośby o zgodę"
        $0.quietAsksThroughCaption = "Agent, który czeka na Twoją zgodę, nadal otwiera wyspę. Zakończone tury i pytania milczą."
        $0.quietFocus = "Także gdy włączone jest Skupienie"
        $0.quietFocusCaption = "Używa tego samego wykrywania co przypomnienia. Bez Dostępności liczy się tylko harmonogram."
        $0.detachedAttach = "Dołącz"
        $0.detachedMark = "odłączona"
        $0.detachedHelpFormat = "Żaden terminal nie pokazuje tej sesji %@. Przycisk Dołącz otworzy ją w nowym oknie."
        $0.attachFailed = "Nie udało się otworzyć terminala"
        $0.inMultiplexerFormat = "W panelu %@"
        $0.awayWaiting = "czeka na Ciebie"
        $0.awayError = "zatrzymała się z powodu błędu"
        $0.awayLimited = "osiągnęła limit"
        $0.awayFinished = "zakończyła pracę"
        $0.awayWorking = "nadal pracuje"
        $0.awayClose = "Zamknij"
        $0.minutesFormat = "%d min"
        $0.hoursMinutesFormat = "%1$d godz. %2$d min"
        $0.awayFilesFormat = "Zmienione pliki: %d"
        $0.handoff = "Podsumowanie pracy"
        $0.handoffWholeSession = "Cała sesja"
        $0.handoffNothingChecked = "Nic nie sprawdzono"
        $0.handoffTurnChanges = "Zmiany w tej turze"
        $0.handoffBack = "Wstecz"
        $0.handoffOpenTask = "Nieukończone zadanie"
        $0.handoffPassed = "zaliczone"
        $0.handoffFailed = "niezaliczone"
        $0.handoffUnknown = "uruchomione, wynik nieznany"
        $0.handoffRunning = "w toku"
        $0.handoffFilesOne = "%d plik"
        $0.handoffFilesFew = "%d pliki"
        $0.handoffFilesMany = "%d plików"
        $0.handoffOpenFormat = "Otwarte: %d"
        $0.checkTests = "Testy"
        $0.checkBuild = "Kompilacja"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Kontrola typów"
        $0.checkFormat = "Formatowanie"
        $0.handoffCheckFailedFormat = "%@: błąd"
        $0.groupSessions = "Grupuj sesje"
        $0.groupNone = "Jedna lista"
        $0.groupByProject = "Według projektu"
        $0.groupByAgent = "Według agenta"
        $0.groupingSetting = "Grupuj listę"
        $0.groupingSettingHint = "Sesje jednego projektu lub agenta są razem pod nagłówkiem, który można zwinąć."
        $0.groupFolded = "Zwinięta"
        $0.groupOpen = "Rozwinięta"
        $0.groupOpenHint = "Pokazuje sesje tej grupy."
        $0.groupFoldHint = "Ukrywa sesje tej grupy."
        $0.groupCountFormat = "Sesje: %d"
        $0.groupWaitingFormat = "Czekają na Ciebie: %d"
        $0.remindersSetting = "Przypominaj"
        $0.remindersSettingHint = "Gdy sesja czeka i nikt nie reaguje, wyspa ponownie się na niej otwiera i odtwarza jej dźwięk. Nie dzieje się tak, gdy karta terminala tej sesji jest na wierzchu lub ekran jest zablokowany."
        $0.remindPermission = "Prośba o zgodę bez odpowiedzi"
        $0.remindQuestion = "Pytanie bez odpowiedzi"
        $0.remindFinished = "Zakończona tura, której nikt nie obejrzał"
        $0.remindAfter = "Przypomnij po"
        $0.remindEvery = "Przypomnij ponownie"
        $0.remindOnce = "Raz"
        $0.remindEveryFormat = "Co %d min"
        $0.remindDuringFocus = "Także podczas Skupienia"
        $0.remindDuringFocusHint = "Przypomina, gdy włączone jest Skupienie lub Nie przeszkadzać. W przeciwnym razie przypomnienie czeka, aż się skończy."
        $0.reminderStill = "Nadal czeka"
        $0.reminderTitleFormat = "Czekające sesje: %d"
        $0.placementSetting = "Pokazuj sesje w"
        $0.placementSettingHint = "Sesje pojawiają się na wyspie, w panelu pod własną ikoną na pasku menu albo w obu miejscach. Pasek menu działa nawet przy wyłączonej wyspie."
        $0.placementIsland = "Wyspa"
        $0.placementMenuBar = "Pasek menu"
        $0.placementBoth = "Oba"
        $0.menuBarOpens = "Otwieraj panel, gdy sesja Cię potrzebuje"
        $0.menuBarOpensHint = "Tylko gdy jesteś na pulpicie lub w Openbar, tak jak wyspa. W innych przypadkach ikona pulsuje, a prośba czeka."
        $0.menuBarItemName = "Sesje Openbar"
        $0.menuBarWaitingNone = "Nic na Ciebie nie czeka"
        $0.menuBarWaitingOne = "%d sesja czeka na Ciebie"
        $0.menuBarWaitingFew = "%d sesje czekają na Ciebie"
        $0.menuBarWaitingMany = "%d sesji czeka na Ciebie"
        $0.menuBarOpenSessions = "Otwórz Sesje"
        $0.menuBarOpenAsk = "Otwórz"
        $0.menuBarSettings = "Ustawienia sesji…"
        $0.menuBarAsksAction = "Pokaż czekające prośby"
        $0.menuBarAnnouncementFormat = "%@ czeka na Ciebie"
        $0.queueTitleFormat = "Czekające: %d"
        $0.allowAll = "Zezwól na wszystkie"
        $0.allowAllHelp = "Zezwala na prośby, które wyglądają bezpiecznie. Pozostałe czekają tu na Ciebie."
        $0.batchApprovals = "Ostatnie zgody zbiorcze"
        $0.batchApprovalsHint = "Wszystkie prośby przepuszczone w kolejce przez „Zezwól na wszystkie”, od najnowszych, z pełnym poleceniem lub ścieżkami plików. Prośby dozwolone pojedynczo nie są tu wymienione. Ostatnie 500 zostaje na tym Macu."
        $0.batchApprovalsEmpty = "Nic jeszcze nie przeszło przez „Zezwól na wszystkie”."
        $0.batchApprovalsClear = "Wyczyść"
        $0.batchApprovalsCountFormat = "Dozwolone: %d"
        $0.queueHeldBackFormat = "Pozostawione dla Ciebie: %d"
        $0.queueReview = "Sprawdź"
        $0.queueOpenHelp = "Otwórz tę prośbę na stronie jej sesji"
        $0.riskUnassessed = "Jeszcze niesprawdzone"
        $0.riskRule = "Twoje ustawienia wymagają pytania"
        $0.riskDeletes = "Usuwa pliki"
        $0.riskOutside = "Poza projektem"
        $0.riskNetwork = "Używa sieci"
        $0.riskSystem = "Zmienia system"
        $0.riskRunsCode = "Uruchamia kod, który tworzy"
        $0.riskUnfamiliar = "Nieznane narzędzie"
        $0.autoMark = "auto"
        $0.autoMarkHelpCodex = "Codex działa tu z wyłączonymi zgodami. Wyspa przepuszcza jego prośby o zgodę, ale nadal pokazuje Ci pytania."
        $0.autoMarkHelpClaude = "Claude Code działa tu z pominięciem uprawnień. Wyspa przepuszcza jego prośby o zgodę, ale nadal pokazuje Ci pytania."
        $0.letThroughTitle = "Przepuszczone"
        $0.letThroughAlways = "Zawsze kontynuuj"
        $0.moreLetThroughFormat = "jeszcze %d"
        $0.rulesTitle = "Reguły"
        $0.rulesCaption = "Zezwalaj, pytaj lub odmawiaj, zanim pojawi się karta z prośbą dowolnego agenta. Odmowa ma pierwszeństwo przed zgodą, a polecenie łączone lub przekierowane nigdy nie pasuje do zgody. Reguły zostają w Openbar i nie zmieniają ustawień agentów."
        $0.rulesEmpty = "Brak reguł."
        $0.ruleNew = "Nowa reguła"
        $0.ruleAdd = "Dodaj regułę"
        $0.ruleRemove = "Usuń regułę"
        $0.ruleFolder = "Folder"
        $0.ruleAgents = "Agenci"
        $0.ruleAllProjects = "Wszystkie projekty"
        $0.ruleAllAgents = "Wszyscy agenci"
        $0.ruleOutside = "Tylko poza projektem"
        $0.ruleRefused = "Tylko zwykłe słowa: bez ; | & > < $, cudzysłowów i nawiasów."
        $0.ruleActionLabel = "Działanie"
        $0.ruleWhat = "Dotyczy"
        $0.makeRule = "Utwórz regułę…"
        $0.byRuleTitle = "Według reguły"
        $0.ruleAllow = "Zezwalaj"
        $0.ruleAsk = "Pytaj"
        $0.ruleDeny = "Odmawiaj"
        $0.ruleCommand = "Polecenie"
        $0.ruleEdit = "Edycja pliku"
        $0.ruleTool = "Narzędzie"
        $0.rulePatternCommand = "Pierwsze słowa, np. npm test"
        $0.rulePatternEdit = "Plik lub folder, np. src lub *.env"
        $0.rulePatternTool = "Nazwa narzędzia, np. WebFetch"
        $0.allowedByRuleFormat = "Dozwolone przez regułę: %@"
        $0.deniedByRuleFormat = "Odrzucone przez regułę: %@"
        $0.continueAtFormat = "Kontynuuj o %@"
        $0.continueTitle = "Kontynuacja po limicie"
        $0.continueSwitch = "Kontynuuj automatycznie"
        $0.continueInFormat = "Kontynuacja za %@"
        $0.continueSending = "Kontynuowanie…"
        $0.continuedFormat = "Wznowiono o %@."
        $0.continuedLateFormat = "Wznowiono z opóźnieniem, o %@: w chwili odnowienia limitu komputer był uśpiony."
        $0.continueGaveUp = "Limit od razu został znów osiągnięty, więc Openbar przestał próbować."
        $0.continueFailed = "Openbar nie mógł nic wpisać w sesji."
        $0.continueAfterLimitSetting = "Kontynuuj po odnowieniu limitu"
        $0.continueAfterLimitCaption = "Gdy sesja zatrzyma się na limicie planu, Openbar wpisze w niej odpowiedź minutę po odnowieniu limitu."
        $0.continueAfterLimitOff = "Wyłączone"
        $0.continueAfterLimitAsk = "Pytaj w każdej sesji"
        $0.continueAfterLimitAlways = "Zawsze"
        $0.continueAfterLimitText = "Odpowiedź"
        $0.continueAfterLimitTextCaption = "Co Openbar wpisuje w sesji."
        $0.laterStartNow = "Rozpocznij teraz"
        $0.laterStartAt = "Rozpocznij o…"
        $0.laterToday = "Dzisiaj"
        $0.laterTomorrow = "Jutro"
        $0.laterLimitReset = "Gdy odnowi się mój limit"
        $0.laterHour = "Godzina"
        $0.laterMinute = "Minuta"
        $0.laterScheduleFormat = "Rozpocznij o %@"
        $0.laterCancel = "Anuluj"
        $0.laterPast = "Ta godzina już minęła."
        $0.laterFull = "Openbar nie może mieć więcej zaplanowanych sesji."
        $0.scheduledTitle = "Zaplanowane"
        $0.scheduledInFormat = "za %@"
        $0.scheduledAtResetFormat = "Po odnowieniu limitu, %@"
        $0.scheduledMissedFormat = "Pominięto o %@"
        $0.scheduledMissedHelp = "Openbar był wtedy zamknięty lub komputer był uśpiony."
        $0.scheduledFailedFormat = "Nie uruchomiono: %@"
        $0.scheduledStarting = "Uruchamianie…"
        $0.scheduledNoPrompt = "Brak pierwszego promptu"
        $0.scheduledEdit = "Edytuj"
        $0.scheduledSkip = "Pomiń"
        $0.scheduledSave = "Zapisz"
        $0.scheduledCountFormat = "Zaplanowane: %@"
        $0.worktreeCopyFiles = "Kopiowane pliki"
        $0.worktreeCopyFilesHelp = "Każdy nowy worktree tego repozytorium dostaje kopię tych ignorowanych plików."
        $0.worktreeCopyFilesNone = "Ignorowane pliki, takie jak .env, nie trafią do worktree, jeśli ich nie dodasz."
        $0.worktreeCopyFilesNoMatch = "Żadne ignorowane pliki nie pasują do tych wzorców."
        $0.worktreeCopyShared = "Z pliku .worktreeinclude w repozytorium"
        $0.worktreeCopyAdd = "Dodaj plik lub wzorzec"
        $0.worktreeCopyRemoveFormat = "Nie kopiuj %@"
        $0.worktreeCopyRefused = "Podaj ścieżkę lub wzorzec wewnątrz repozytorium."
        $0.worktreeSetupCommand = "Polecenie przygotowujące"
        $0.worktreeSetupCommandHelp = "Uruchamia się w każdym nowym worktree przed startem agenta."
        $0.worktreeSetupFromFormat = "Podpowiedź z %@"
        $0.worktreeSetupClaudeHook = "Worktree dla Claude Code tworzy tu hook WorktreeCreate, więc te ustawienia nie działają."
        $0.worktreeSettingUpTitle = "Przygotowywanie"
        $0.worktreeSettingUpFormat = "Przygotowywanie: %@"
        $0.worktreeSetupFailedCodeFormat = "Przygotowanie nie powiodło się, kod %@"
        $0.worktreeSetupFailed = "Przygotowanie zostało przerwane"
        $0.worktreeSetupNotRun = "Nie udało się uruchomić polecenia przygotowującego"
        $0.worktreeSetupInterrupted = "Openbar został zamknięty podczas przygotowywania"
        $0.worktreeSetupCopyFailed = "Nie udało się skopiować części plików"
        $0.worktreeSetupStartAnyway = "Uruchom mimo to"
        $0.worktreeSetupTryAgain = "Spróbuj ponownie"
        $0.worktreeSetupCopiedFormat = "Skopiowano: %@"
        $0.worktreeSetupMissedFormat = "Nie skopiowano: %@"
        $0.worktreeSetupOutput = "Wynik polecenia przygotowującego"
        $0.sendWhenDone = "Wyślij po zakończeniu"
        $0.queuedTitle = "Zostanie wysłane po zakończeniu"
        $0.queuedSending = "Wysyłanie…"
        $0.queuedRemove = "Usuń"
        $0.unsentTitle = "Niewysłane prompty"
        $0.unsentEnded = "Sesja zakończyła się przed wysłaniem."
        $0.unsentFailed = "Openbar nie mógł tego wysłać."
        $0.unsentCopy = "Kopiuj"
        $0.unsentCopied = "Skopiowano"
        $0.autoModeSetting = "Nie zatrzymuj na wyspie sesji w trybie automatycznym"
        $0.autoModeSettingHint = "Sesja uruchomiona w trybie bez pytań nigdy nie czeka na wyspie: Claude Code z pominięciem uprawnień, Codex z wyłączonymi zgodami (yolo), Grok CLI w trybie always-approve. Jej prośby przechodzą od razu i są wymienione na jej stronie. Pytania nadal trafiają do Ciebie."
        $0.alwaysProceedSetting = "Zawsze kontynuuj"
        $0.alwaysProceedSettingHint = "Wyspa bez pytania zezwala na każdą prośbę o zgodę wybranych agentów, w każdym trybie. Pytania nadal trafiają do Ciebie."
        $0.alwaysProceedConfirmTitleFormat = "Zawsze kontynuować dla %@?"
        $0.alwaysProceedConfirmMessageFormat = "Wyspa zezwoli na każde polecenie i każdą zmianę pliku, o które poprosi %@, w każdej sesji i w każdym trybie, bez wcześniejszego pokazywania. Obejmuje to usuwanie plików i dostęp do sieci. Pytania nadal trafiają do Ciebie, a każda dozwolona prośba jest wymieniona na stronie sesji."
        $0.alwaysProceedConfirm = "Zawsze kontynuuj"
        $0.cancel = "Anuluj"
        $0.alwaysProceedOnWarning = "Włączone: prośby tego agenta są dozwolone bez pytania."
        $0.waitingMinutesFormat = "czeka %d min"
        $0.waitingHoursMinutesFormat = "czeka %1$d godz. %2$d min"
        $0.diffNewFile = "Nowy plik"
        $0.diffDeletedFile = "Usuwa plik"
        $0.diffReplacesFile = "Zastępuje cały plik"
        $0.diffNewCell = "Nowa komórka"
        $0.diffDeletedCell = "Usuwa komórkę"
        $0.diffEveryMatch = "Każde wystąpienie"
        $0.diffCellFormat = "Komórka %@"
        $0.diffPlacesFormat = "Miejsca: %d"
        $0.diffMovesToFormat = "Przenosi do %@"
        $0.diffMoreLinesOne = "… jeszcze %d wiersz"
        $0.diffMoreLinesFew = "… jeszcze %d wiersze"
        $0.diffMoreLinesMany = "… jeszcze %d wierszy"
        $0.diffHiddenLinesOne = "%d niezmieniony wiersz"
        $0.diffHiddenLinesFew = "%d niezmienione wiersze"
        $0.diffHiddenLinesMany = "%d niezmienionych wierszy"
        $0.diffShowLine = "Pokaż wiersz"
        $0.diffShowAllOne = "Pokaż %d wiersz"
        $0.diffShowAllFew = "Pokaż wszystkie %d wiersze"
        $0.diffShowAllMany = "Pokaż wszystkie %d wierszy"
        $0.diffShowBelowFormat = "Pokaż kolejne wiersze poniżej: %d"
        $0.diffShowAboveFormat = "Pokaż kolejne wiersze powyżej: %d"
        $0.diffCountsFormat = "Dodane: %1$d, usunięte: %2$d"
        $0.diffAdded = "Dodano"
        $0.diffRemoved = "Usunięto"
        $0.diffUnchanged = "Bez zmian"
        $0.diffLineFormat = "%1$@, wiersz %2$d"
        $0.answerInAgentFormat = "Na to odpowiedz w %@."
        $0.onlyAgentAnswersFormat = "Na to można odpowiedzieć tylko w %@."
        $0.originHelpCowork = "Sesja Cowork w Claude Desktop"
        $0.originHelpDesktop = "Sesja w karcie Code aplikacji Claude Desktop"
        $0.claudeDesktopCodeTab = "Sesje z karty Code"
        $0.claudeDesktopCodeTabHint = "Sesje z karty Code w Claude Desktop, z etykietą Desktop. Docierają przez hooki Claude Code, więc na prośby o zgodę można odpowiadać na wyspie."
        $0.claudeDesktopCowork = "Odczytuj sesje Cowork"
        $0.claudeDesktopCoworkHint = "Odczytuje, bez zmieniania, pliki sesji Cowork zapisywane przez Claude Desktop, aby pokazać sesje aktywne w ostatnich minutach. Cowork zadaje pytania i przyjmuje odpowiedzi tylko w Claude Desktop."
        $0.replyInAgentFormat = "Odpowiedz w %@"
        $0.agentHooksOutdated = "Wymaga aktualizacji"
        $0.tryAgain = "Spróbuj ponownie"
        $0.agentOff = "Wyłączony"
        $0.agentTurningOff = "Wyłączanie…"
        $0.agentConnected = "Połączono"
        $0.agentConnectedNotFound = "Połączony, nie znaleziono na tym Macu"
        $0.agentUpdating = "Aktualizowanie…"
        $0.agentConnecting = "Łączenie…"
        $0.opensInTerminalFormat = "%@ otwiera się w terminalu z Twoim pierwszym promptem."
        $0.agentHooksUnreadable = "Nie udało się odczytać jego ustawień"
        $0.agentsTitle = "Więcej agentów"
        $0.agentsHint = "Każdy agent zainstalowany na tym Macu łączy się sam: wyspa dodaje swoje hooki lub wtyczkę obok Twoich, po wykonaniu kopii zapasowej. Wyłączenie agenta usuwa tylko to, co dodała wyspa."
        $0.agentHintGemini = "Hooki w ~/.gemini/settings.json, obok Twoich. Sesje pokazują, co działa i kiedy Gemini CLI czeka na Ciebie. Zezwól, Zawsze i Odmów naciskają klawisze w jego pytaniu, jeśli terminal je przyjmuje (Gemini CLI 0.66 lub nowszy); w innych przypadkach odpowiadasz w Gemini CLI. Odpowiedzi są wpisywane w jego terminalu."
        $0.agentHintCopilot = "Własny plik hooków wyspy w ~/.copilot/hooks. Sesje pokazują, co działa i kiedy Copilot CLI czeka na Ciebie. Zezwól, Zawsze i Odmów naciskają klawisze w jego pytaniu, jeśli terminal je przyjmuje (Copilot CLI 1.0.105 lub nowszy); w innych przypadkach odpowiadasz w Copilot CLI. Odpowiedzi są wpisywane w jego terminalu."
        $0.agentHintOpenCode = "Własna wtyczka wyspy w ~/.config/opencode/plugins. Pokazuje, co robi każda sesja, i pozwala z wyspy zezwalać na prośby OpenCode lub ich odmawiać oraz wysyłać odpowiedzi."
        $0.agentHintCursor = "Hooki w ~/.cursor/hooks.json, obok Twoich, dla agenta Cursor i cursor-agent. Zgody pozostają w Cursor; przenosi tam przycisk Otwórz."
        $0.agentHintPi = "Własne rozszerzenie wyspy w ~/.pi/agent/extensions. Pokazuje, co robi każda sesja, i wysyła odpowiedzi z wyspy; Pi nie prosi o zgody, a na okno otwarte przez inne rozszerzenie odpowiada się w Pi."
        $0.agentHintVibe = "Hooki w ~/.vibe/hooks.toml, po Twoich. Sesje pokazują, co działa i kiedy Mistral Vibe czeka na Ciebie. W sesjach rozpoczętych przez „Nowa sesja” odpowiadasz tutaj na prośby i pytania, przez serwer aplikacji Vibe; w tych uruchomionych samodzielnie odpowiadasz w terminalu i tam są wpisywane odpowiedzi."
        $0.agentHintDevin = "Hooki w ~/.config/devin/config.json, obok Twoich. Sesje pokazują, co działa i kiedy Devin CLI czeka na Ciebie; na jego prośby o zgodę odpowiadasz w terminalu i tam są wpisywane odpowiedzi."
        $0.agentHintGrok = "Hooki we własnym pliku wyspy w ~/.grok/hooks. Sesje pokazują, co działa i kiedy Grok CLI czeka na Ciebie. Zezwól i Odmów naciskają Return lub Ctrl-C w jego pytaniu w Terminalu, iTerm2, tmux, zellij, WezTerm lub kitty; w innych przypadkach odpowiadasz w Grok CLI. Tam też odpowiadasz na jego pytania, a odpowiedzi są wpisywane w jego terminalu."
        $0.agentHintZCode = "Hooki w ~/.zcode/cli/config.json, obok Twoich, dla zcode i aplikacji ZCode. Sesje pokazują, co działa i kiedy ZCode czeka na Ciebie. Zezwolić, odmówić i odpowiedzieć na pytania można tutaj lub w ZCode, liczy się pierwsza odpowiedź; odpowiedzi są wpisywane w terminalu sesji zcode."
        $0.agentHintQwen = "Hooki w ~/.qwen/settings.json, obok Twoich, dla qwen. Sesje pokazują, co działa i kiedy Qwen Code czeka na Ciebie. Zezwalasz i odmawiasz na wyspie, która wstrzymuje prośbę Qwen Code do Twojej odpowiedzi; aby odpowiedzieć w Qwen Code, naciśnij Otwórz. Na pytania i plany też odpowiadasz na wyspie, klawiszami wpisywanymi w terminalu; tam trafiają również odpowiedzi."
        $0.agentInEditorFormat = "%@ w %@"
        $0.agentHintCline = "Do Cline nic nie jest dodawane: wyspa odczytuje sesje, które Cline przechowuje w ~/.cline, z VS Code (i opartych na nim edytorów) oraz z cline. W CLI na prośby i pytania odpowiadasz na wyspie klawiszami wpisywanymi w terminalu lub przez hub Cline; tak samo trafiają odpowiedzi. Rozszerzenie pyta we własnym panelu, do którego przenosi Otwórz."
        $0.agentHintKimi = "Hooki w ~/.kimi-code/config.toml, obok Twoich, dla kimi, kimi web i aplikacji Kimi Code. Sesje pokazują, co działa i kiedy Kimi Code czeka na Ciebie. Zezwól, Zawsze, Odmów, pytania i plany obsłużysz na wyspie: klawiszami wpisywanymi w Terminalu, iTerm2, tmux, zellij, WezTerm lub kitty, a w kimi web i aplikacji przez własny serwer Kimi. Tak samo trafiają odpowiedzi. Kimi Code dla VS Code pyta we własnym panelu, do którego przenosi Otwórz."
        $0.agentHintGoose = "Do Goose nic nie jest dodawane: wyspa odczytuje sesje, które Goose przechowuje w ~/.local/share/goose, z goose session, goose run, aplikacji komputerowej i goose acp w edytorze. W CLI Zezwól, Zawsze i Odmów wybierasz na wyspie klawiszami wpisywanymi w terminalu i tak samo trafiają odpowiedzi. Aplikacja komputerowa i edytory pytają we własnych oknach, do których przenosi Otwórz."
        $0.agentHintOpenClaw = "Własna wtyczka wyspy w ~/.openclaw/extensions, włączona w openclaw.json obok Twoich ustawień. Sesje z openclaw tui, Control UI i Twoich komunikatorów pokazują, co działa i kiedy OpenClaw czeka na Ciebie. Zezwól, Zawsze i Odmów wybierasz na wyspie dla poleceń, o które OpenClaw pyta po włączeniu zgód na wykonywanie, a odpowiedzi trafiają prosto do sesji."
        $0.agentHintAider = "Do Aider nic nie jest dodawane: wyspa znajduje aider po jego procesie i odczytuje historię rozmowy oraz terminal. Na pytania tak/nie odpowiadasz na wyspie klawiszami wpisywanymi w Terminalu, iTerm2, tmux, WezTerm lub kitty, gdzie wyspa może odczytać pytanie z ekranu; w innych przypadkach odpowiadasz w Aider. Tam też są wpisywane odpowiedzi."
        $0.agentHintAmp = "Własna wtyczka wyspy w ~/.config/amp/plugins, dla amp i runnerów obsługujących Twoje wątki Amp. Wątki pokazują, co działa i kiedy Amp czeka na Ciebie. Amp domyślnie o nic nie pyta; na to, o co pytają Twoje reguły lub wtyczki, odpowiadasz w Amp, do którego przenosi Otwórz. Odpowiedzi trafiają prosto do wątku."
        $0.agentHintDeepSeek = "Własna wtyczka wyspy w ~/.dsh, wczytywana jednym wierszem w ~/.dsh/cordis.patch.yml obok Twoich, dla dsh web, aplikacji DeepSeek Harness, dsh headless i dsh acp. Sesje pokazują, co działa i kiedy DeepSeek Harness czeka na Ciebie. Zezwolić, odmówić i odpowiedzieć na pytania można na wyspie lub w jego oknie, liczy się pierwsza odpowiedź, a odpowiedzi trafiają prosto do sesji. Zmiana wtyczki dociera do działającego dsh po jego ponownym uruchomieniu."
        $0.agentHintCodeBuddy = "Hooki w ~/.codebuddy/settings.json, obok Twoich, dla codebuddy i CodeBuddy IDE. Sesje pokazują, co działa i kiedy CodeBuddy czeka na Ciebie. Zezwalasz i odmawiasz na wyspie, która wstrzymuje prośbę CodeBuddy Code do Twojej odpowiedzi; aby odpowiedzieć w CodeBuddy, naciśnij Otwórz. Na pytania i plany też odpowiadasz na wyspie, klawiszami w iTerm2, tmux, zellij, WezTerm, kitty lub Alacritty; odpowiedzi są wpisywane w terminalu. IDE pyta we własnym oknie."
        $0.agentHintCommandCode = "Własny mod wyspy w ~/.commandcode/mods, dla cmd, cmd -p i cmd acp. Sesje pokazują, co działa i kiedy Command Code czeka na Ciebie. Zezwalasz, odmawiasz i odpowiadasz na pytania na wyspie, która wstrzymuje prośbę Command Code do Twojej odpowiedzi; aby odpowiedzieć w Command Code, naciśnij Otwórz. Na plan i kontrole bezpieczeństwa odpowiadasz w Command Code. Odpowiedzi trafiają prosto do sesji. Działająca już sesja wczyta mod po ponownym uruchomieniu."
        $0.agentHintMiniMax = "Hooki w ~/.minimax/hooks.json, obok Twoich, dla mcode. Sesje pokazują, co działa i kiedy MiniMax czeka na Ciebie. Zezwolić i odmówić na wyspie można przez kilka sekund, bo tyle MiniMax czeka na hook; potem pyta w terminalu, gdzie wyspa nadal odpowiada klawiszami w iTerm2, tmux, zellij, WezTerm, kitty lub Alacritty. Tak samo odpowiadasz na pytania i plany. Odpowiedzi są wpisywane w terminalu."
        $0.agentHintMiMo = "Własna wtyczka wyspy w ~/.config/mimocode/plugins, dla mimo i aplikacji Xiaomi MiMo, której silnikiem jest MiMo Code. Sesje pokazują, co działa i kiedy MiMo czeka na Ciebie. Zezwolić, odmówić i odpowiedzieć na pytania można na wyspie lub w MiMo, liczy się pierwsza odpowiedź, a odpowiedzi trafiają prosto do sesji. MiMo wczytuje wtyczki przy starcie: po instalacji uruchom raz ponownie działające mimo lub Xiaomi MiMo."
        $0.agentHintOhMyPi = "Własne rozszerzenie wyspy w ~/.omp/agent/extensions, dla omp. Sesje pokazują, co działa i kiedy Oh My Pi czeka na Ciebie. Zezwolić, odmówić oraz odpowiedzieć na plany i pytania można na wyspie lub w Oh My Pi, liczy się pierwsza odpowiedź; na formularz, którego wyspa nie może pokazać, kontrolę bezpieczeństwa lub folder z ograniczeniami odpowiadasz w Oh My Pi. Odpowiedzi trafiają prosto do sesji. Działająca już sesja wczyta rozszerzenie po ponownym uruchomieniu."
        $0.agentHintQoder = "Hooki w ~/.qoder/settings.json, obok Twoich, dla qodercli i Qoder IDE. Sesje pokazują, co działa i kiedy Qoder czeka na Ciebie. Zezwól, Odmów, Zawsze, pytania i plany obsłużysz na wyspie lub w Qoder, liczy się pierwsza odpowiedź, a odpowiedzi są wpisywane w terminalu. IDE pyta we własnym oknie. Dla Qoder CN lub QoderWork dodaj na stronie Hooki folder ~/.qoder-cn lub ~/.qoderwork."
        $0.agentHintKilo = "Własna wtyczka wyspy w ~/.config/kilo, dla kilo, Kilo Desktop oraz Kilo Code w VS Code i JetBrains, które uruchamiają kilo wewnątrz. Sesje pokazują, co działa i kiedy Kilo czeka na Ciebie. Zezwolić, odmówić oraz odpowiedzieć na pytania i plany można na wyspie lub w Kilo, liczy się pierwsza odpowiedź, a odpowiedzi trafiają prosto do sesji. Kilo wczytuje wtyczki przy starcie: po instalacji uruchom raz ponownie działające kilo, Kilo Desktop lub edytor."
        $0.agentHintTrae = "Hooki w ~/.trae/hooks.json, obok Twoich, dla TRAE IDE, jego trybu SOLO i okna Agent. Trae uruchamia je po włączeniu Settings › Hooks › Global w Trae. Sesje pokazują, co działa i kiedy Trae czeka na Ciebie; na prośby i pytania odpowiadasz w Trae. Dla TRAE CN dodaj na stronie Hooki folder ~/.trae-cn."
        $0.agentHintTraeCli = "Hooki w ~/.trae/cli/hooks.json, obok Twoich, dla traecli. TRAE CLI raz pyta o zaufanie nowym hookom: wybierz Trust all and continue. Sesje pokazują, co działa i kiedy TRAE CLI czeka na Ciebie. Zezwalasz i odmawiasz na wyspie, która wstrzymuje prośbę TRAE CLI do Twojej odpowiedzi; po otwarciu sesji pyta ono w terminalu. Tam odpowiadasz na pytania i plany i tam są wpisywane odpowiedzi."
        $0.agentHintKiro = "Własny plik hooków wyspy w ~/.kiro/hooks, dla kiro-cli. Sesje pokazują, co działa i kiedy Kiro CLI czeka na Ciebie. Zezwalasz i odmawiasz na wyspie, która wstrzymuje prośbę Kiro do Twojej odpowiedzi; po otwarciu sesji Kiro pyta w terminalu, gdzie wyspa nadal może odpowiedzieć klawiszami w Terminalu, iTerm2, tmux, zellij, WezTerm lub kitty. Tam też są wpisywane odpowiedzi."
        $0.agentHintDroid = "Hooki w ~/.factory, obok Twoich, dla droid. Sesje pokazują, co działa i kiedy Factory Droid czeka na Ciebie. Zezwól i Odmów, pytania i specyfikacje obsłużysz na wyspie klawiszami wpisywanymi w Terminalu, iTerm2, tmux, zellij, WezTerm lub kitty; w innych przypadkach odpowiadasz w Factory Droid. Tam też są wpisywane odpowiedzi."
        $0.agentHintHermes = "Hooki w ~/.hermes/config.yaml, obok Twoich, dla hermes, jego interfejsu terminalowego i aplikacji. Hermes raz pyta o zgodę na każdy nowy hook: odpowiedz y w jego terminalu lub uruchom raz hermes --accept-hooks. Do tego czasu aplikacja i brama je pomijają. Zezwalasz, odmawiasz i odpowiadasz na pytania na wyspie, w interfejsie terminalowym, Ink UI i aplikacji. Hasło sudo nadal wpisujesz w Hermes. Rozmowy prowadzone na Telegramie, Discordzie i podobnych nie są wymienione."
        $0.hermesOff = "Włączenie dodaje hooki wyspy do ~/.hermes/config.yaml, obok Twoich. Hermes raz zapyta w terminalu, zanim uruchomi każdy z nich."
        $0.hermesWaitingFormat = "Hermes nie zezwolił jeszcze na wszystkie hooki wyspy, więc je pomija (liczba: %d). Odpowiedz y, gdy hermes zapyta w terminalu, lub uruchom raz hermes --accept-hooks."
        $0.hermesApproved = "Hermes uruchamia hooki wyspy. Na jego prośby o zgodę i pytania możesz odpowiadać na wyspie."
        $0.agentHintAntigravity = "Hooki w ~/.gemini/config/hooks.json, obok Twoich, dla aplikacji Antigravity, jej IDE i agy. Sesje pokazują, co uruchamia agent; zgody pozostają w Antigravity, do którego przenosi Otwórz."
        $0.stepProject = "Projekt"
        $0.stepAgent = "Agent"
        $0.stepOptions = "Opcje"
        $0.stepPrompt = "Prompt"
        $0.stepsLabel = "Kroki"
        $0.stepLabelFormat = "Krok %1$d z %2$d: %3$@"
        $0.previousStep = "Wstecz"
        $0.nextStep = "Dalej"
        $0.rememberedProject = "Ustawienia jak ostatnio. Kliknij, aby przejść do promptu."
        $0.safeCommands = "Bezpieczne polecenia"
        $0.safeCommandsHelp = "Uruchamiane bez pytania, tylko w tej sesji. O wszystko inne nadal padnie tu pytanie."
        $0.safeCountOne = "%d bezpieczne polecenie"
        $0.safeCountFew = "%d bezpieczne polecenia"
        $0.safeCountMany = "%d bezpiecznych poleceń"
        $0.addCommand = "Dodaj polecenie"
        $0.removeCommand = "Usuń"
        $0.commandRefused = "Tylko proste polecenia: bez cudzysłowów, ; | & > $ i *."
        $0.replyWarpMultiplexer = "Odpowiedzi docierają do Warp, gdy sesja działa w tmux lub zellij"
        $0.unsureNotShownFormat = "Nie udało się potwierdzić, że karta %@ tej sesji jest na wierzchu, więc nic nie wpisano"
        $0.unsureSeveralFormat = "Więcej niż jedna karta %@ wyglądała na kartę tej sesji, więc nic nie wpisano"
        $0.unsureTakenFormat = "Na karcie %@ przed tą sesją działa coś innego, więc nic nie wpisano"
        $0.replyJetBrainsBridge = "Zainstaluj mostek JetBrains, aby odpowiadać"
        $0.replyJetBrainsRestartFormat = "Uruchom ponownie %@, aby odpowiadać"
        $0.bridgeSettings = "Ustawienia"
        $0.jetbrainsTitle = "Mostek JetBrains"
        $0.jetbrainsNone = "Nie znaleziono żadnego IDE JetBrains"
        $0.jetbrainsHint = "Otwórz znajduje okno projektu sesji w dowolnym IDE JetBrains. Z wtyczką mostka wybiera też kartę terminala i wpisuje w niej odpowiedzi. IDE wczytuje wtyczkę po ponownym uruchomieniu."
        $0.installPlugin = "Zainstaluj wtyczkę"
        $0.updatePlugin = "Zaktualizuj wtyczkę"
        $0.removeBridge = "Usuń"
        $0.jetbrainsRestartFormat = "Uruchom ponownie %@, aby wczytać wtyczkę"
        $0.jetbrainsRestartRemovedFormat = "Uruchom ponownie %@, aby usunąć wtyczkę z pamięci"
        $0.jetbrainsMissing = "Ta wersja Openbar nie zawiera mostka JetBrains."
        $0.recentShow = "Ostatnie sesje"
        $0.recentBack = "Uruchomione sesje"
        $0.recentSearch = "Szukaj"
        $0.recentResume = "Wznów"
        $0.recentBackground = "Wznów w tle"
        $0.recentFork = "Rozgałęź"
        $0.recentFolder = "Otwórz folder"
        $0.recentCopy = "Kopiuj polecenie wznowienia"
        $0.recentCopied = "Skopiowano"
        $0.recentHide = "Ukryj"
        $0.recentHidden = "Ukryta"
        $0.recentUndo = "Cofnij"
        $0.recentClear = "Wyczyść ostatnie"
        $0.recentClearConfirmFormat = "Wyczyść %d"
        $0.recentEmptyTitle = "Brak ostatnich sesji"
        $0.recentEmptyDetail = "Sesje pojawiają się tu po zakończeniu."
        $0.recentNoMatches = "Brak wyników"
        $0.recentFinished = "Zakończona"
        $0.recentStopped = "Zatrzymano"
        $0.recentLimit = "Osiągnęła limit"
        $0.recentLimitResetsFormat = "Odnowienie limitu: %@"
        $0.recentWorktreeGone = "Worktree usunięto"
        $0.recentRecreate = "Odtwórz"
        $0.recentMainFolder = "Główny folder"
        $0.recentFolderGone = "Folderu już nie ma"
        $0.recentFailed = "Nie udało się"
        $0.recentMore = "Więcej"
        $0.recentAskPlaceholder = "Co ma zrobić dalej?"
        $0.recentSetting = "Ostatnie sesje"
        $0.recentSettingHelp = "Zakończone sesje, gotowe do wznowienia. Ukrycie lub wyczyszczenie nigdy nie rusza plików agenta."
        $0.recentDays = "Przechowuj przez"
        $0.recentDaysOne = "%d dzień"
        $0.recentDaysFew = "%d dni"
        $0.recentDaysMany = "%d dni"
        $0.running = "Uruchomione"
        $0.runningStop = "Zatrzymaj"
        $0.runningStopHold = "Przytrzymaj, aby zatrzymać to i wszystko, co zostało przez to uruchomione"
        $0.runningStopFailed = "Nie udało się zatrzymać. Przytrzymaj, aby spróbować ponownie."
        $0.runningOpenPortFormat = "Otwórz %@ w przeglądarce"
        $0.runningCountFormat = "Uruchomione: %d"
        $0.endedMark = "Zakończona"
        $0.endedReply = "Agent zakończył działanie; to, co po sobie zostawił, jest poniżej."
        $0.runningGuess = "Poza swoim agentem: dopasowano po folderze i czasie rozpoczęcia sesji. Zatrzymaj to tam, gdzie działa."
        $0.asksYou = "Ma pytanie"
        $0.shortSummary = "Krótkie podsumowanie"
        $0.shortSummaryCaption = "Jedno zdanie po każdej zakończonej turze: co zostało zrobione i czego sesja od Ciebie potrzebuje."
        $0.shortSummaryFound = "Gdy jest dostępne"
        $0.shortSummaryAsk = "Poproś agenta"
        $0.shortSummaryAskCaption = "Każdy prompt prosi też agenta, by zakończył odpowiedź jedną linijką dla Openbara. Zużywa to trochę tokenów, a linijkę widać też w terminalu."
        $0.shortSummaryPreviewsFormat = "Najpierw włącz „%@”."
    }
}
