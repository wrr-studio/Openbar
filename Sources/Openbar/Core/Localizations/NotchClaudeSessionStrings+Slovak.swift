// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let sk = NotchClaudeSessionStrings(
        title: "Relácie",
        summary: "Prebiehajúce relácie Claude Code a Codex a čo od vás každá z nich potrebuje.",
        settingsDescription: "Číta stav, ktorý Claude Code a Codex ukladajú pre každú spustenú reláciu na tomto Macu. Prompty a odpovede ostávajú neprečítané, kým nezapnete náhľady, a nikdy neopustia váš Mac.",
        emptyTitle: "Nebeží žiadna relácia",
        emptyDetail: "Spustite Claude Code alebo Codex v termináli alebo editore a zobrazí sa tu.",
        generating: "Pracuje",
        runningTool: "Beží",
        waitingPermission: "Potrebuje povolenie",
        waitingInput: "Potrebuje vás",
        finished: "Hotovo",
        idle: "Nečinná",
        limited: "Limit vyčerpaný",
        resumesFormat: "pokračuje %@",
        limitsSetting: "Zobraziť limity plánu",
        limitsSettingHint: "Keď sa limit Claude, Codex alebo Grok blíži, ukáže ho na zatvorenom ostrove a povie, kedy bude pokračovať relácia zastavená na limite. Aj keď je sekcia AI vypnutá, ostrov na to limity naďalej číta.",
        allow: "Povoliť",
        alwaysAllow: "Vždy",
        alwaysOn: "Vždy: ZAPNUTÉ",
        alwaysOnHelp: "⌘T. Povolí každú žiadosť tejto úlohy Codexu hneď, ako príde. Vypne sa, keď úloha skončí.",
        alwaysOffHelp: "Povoľuje sa každá žiadosť tejto úlohy Codexu. Kliknutím to vypnete.",
        cancelAlways: "Zrušiť",
        cancelAlwaysHelp: "Prestať automaticky povoľovať žiadosti tejto úlohy.",
        deny: "Zamietnuť",
        plan: "Plán na schválenie",
        approvePlan: "Schváliť",
        keepPlanning: "Plánovať ďalej",
        planAuto: "Automatický režim",
        planAutoHelp: "Schváliť plán a prepnúť na automatický režim, v ktorom to, čo Claude robí, preveruje kontrolný model a vás sa nepýta.",
        planAcceptEdits: "Prijímať úpravy",
        planAcceptEditsHelp: "Schváliť plán a nechať Claude upravovať súbory bez pýtania.",
        planBypass: "Bypass",
        planBypassHelp: "Schváliť plán a obísť povolenia (bypass permissions), takže Claude sa nebude pýtať na nič.",
        planManual: "Ručne",
        planManualHelp: "Schváliť plán a nechať Claude pýtať sa pred každou úpravou.",
        answerInTerminal: "Na toto odpovedzte v termináli.",
        question: "Claude sa pýta",
        questionCodex: "Codex sa pýta",
        pickAny: "Vyberte všetky, ktoré platia",
        ownAnswer: "Alebo napíšte vlastnú odpoveď…",
        sendAnswer: "Odpovedať",
        skip: "Preskočiť",
        questionHint: "Vaša odpoveď ide priamo do Claude. Enter odošle, čo ste napísali, a ⌘N otázku preskočí.",
        questionHintCodex: "Vaša odpoveď ide priamo do Codex. Enter odošle, čo ste napísali, a ⌘N otázku preskočí.",
        open: "Otvoriť",
        enlarge: "Zväčšiť",
        leftRunningFormat: "Nechané bežať: %d",
        showDetails: "Zobraziť podrobnosti",
        hideDetails: "Skryť podrobnosti",
        rename: "Premenovať",
        renamePlaceholder: "Pomenujte túto reláciu",
        conversation: "Konverzácia",
        noMessages: "Zatiaľ sa nič nepovedalo.",
        answer: "Súhrn",
        showAllFormat: "Zobraziť všetko (%d)",
        showLess: "Zobraziť menej",
        shrink: "Zmenšiť",
        smallerText: "Menší text",
        largerText: "Väčší text",
        sendShortcut: "⌘↩ odošle",
        pasteImages: "Obrázky pridáte cez ⌘V alebo pretiahnutím",
        removeImage: "Odstrániť obrázok",
        imageFormat: "Obrázok %d",
        imageUnavailable: "Obrázok nie je dostupný",
        send: "Odoslať",
        replyPlaceholder: "Odpoveď pre Claude…",
        replyPlaceholderCodex: "Odpoveď pre Codex…",
        replyUnavailable: "Odpovede sa k tejto relácii zatiaľ nedostanú",
        replyUnavailableFormat: "%@ zatiaľ odpovede nepodporuje",
        replyKittyRemote: "Ak chcete odpovedať, zapnite v kitty.conf vzdialené ovládanie",
        openInFormat: "Otvoriť v %@",
        replyWhileWaiting: "Najprv odpovedzte na výzvu",
        replyWhileDialog: "Najprv zatvorte dialóg v termináli",
        tasksFormat: "Úlohy: %1$d z %2$d",
        subagents: "Podagenti",
        moreSubagentsFormat: "Ďalší: %d",
        recentTools: "Nedávne",
        lastReply: "Posledná odpoveď",
        previewsOff: "Ak chcete vidieť, čo Claude napísal, zapnite náhľady v Nastaveniach.",
        previewsOffCodex: "Ak chcete vidieť, čo Codex napísal, zapnite náhľady v Nastaveniach.",
        permissionNotice: "Potrebuje povolenie",
        inputNotice: "Čaká na vás",
        finishedNotice: "Hotovo",
        finishedAfterFormat: "Hotovo za %@",
        liveActivity: "Zobraziť relácie vedľa kamery",
        autoExpand: "Otvoriť ostrov, keď vás relácia potrebuje",
        autoExpandHint: "Nenahradí stránku, ktorú už máte otvorenú.",
        waitingSound: "Zvuk, keď relácia čaká",
        waitingSoundHint: "Prehrá krátky zvuk, keď relácia žiada o povolenie, kladie otázku alebo čaká, kým schválite plán. Neozve sa, keď sa kolo jednoducho skončí, keď ostrov reláciu už zobrazuje a keď je vpredu vlastná karta terminálu relácie.",
        waitingSoundChoice: "Zvuk",
        playSound: "Prehrať",
        contentPreview: "Zobraziť náhľady",
        contentPreviewHint: "Zobrazí názvy, príkazy, názvy súborov a konverzáciu. Ostávajú v pamäti a po vypnutí sa vymažú.",
        hooksTitle: "Hooky Claude Code",
        hooksHint: "Hooky umožňujú ostrovu ukázať, ktorý nástroj beží, a odpovedať na žiadosti o povolenie aj na otázky Claude. Pridávajú sa do settings.json každého účtu Claude nižšie, vedľa vašich vlastných hookov, a predtým sa vytvorí záloha. Keď aplikácia nebeží, Claude Code sa pýta v termináli ako zvyčajne.",
        hooksInstalled: "Nainštalované",
        hooksMissing: "Nenainštalované",
        installHooks: "Nainštalovať hooky",
        removeHooks: "Odstrániť hooky",
        hooksFailedFormat: "Nastavenia sa nepodarilo zmeniť: %@",
        shortcutsHint: "⌘Y povolí a ⌘N zamietne, aj keď je vpredu iná aplikácia.",
        shortcutsHintAlways: "⌘Y povolí, ⌘T vyberie Vždy a ⌘N zamietne, aj keď je vpredu iná aplikácia.",
        shortcutsHintPlanFormat: "⌘Y schváli s voľbou „%@“ a ⌘N pokračuje v plánovaní, aj keď je vpredu iná aplikácia.",
        commandCut: "Príkaz je pridlhý na zobrazenie tu. Pred povolením otvorte celý príkaz.",
        commandControls: "Obsahuje neviditeľné znaky. Pred povolením otvorte celý príkaz, aby ste ich videli.",
        commandIncomplete: "Agent neposlal celý príkaz, preto sa tu nedá povoliť. Zamietnite ho alebo odpovedzte v agentovi.",
        commandTooLarge: "Príkaz je príliš veľký na otvorenie tu, preto sa tu nedá povoliť. Zamietnite ho alebo odpovedzte v agentovi.",
        commandOpen: "Celý príkaz. Neviditeľné znaky sa zobrazujú ako ⟦U+XXXX⟧.",
        showCommand: "Zobraziť všetko",
        hideCommand: "Skryť",
        openingCommand: "Otvára sa…",
        commandOpenFailed: "Príkaz sa nepodarilo otvoriť. Povoliť ostáva vypnuté.",
        shortcutsHintInspect: "⌘N zamietne. Povoliť funguje cez tlačidlá, keď je otvorený celý príkaz.",
        shortcutsHintDenyOnly: "⌘N zamietne, aj keď je vpredu iná aplikácia.",
        sendFailed: "Tento terminál sa nepodarilo zastihnúť",
        sendWhileWaiting: "Práve čaká na výzvu. Najprv na ňu odpovedzte.",
        sendTypedAsked: "Najprv sa začala na niečo pýtať. Vaše slová sú v jej výzve, neodoslané.",
        sendTypedNotSent: "Vaše slová sú v jej výzve, ale Enter sa nepodarilo stlačiť.",
        bridgeTitle: "Rozšírenie editora",
        bridgeHint: "Odpovede reláciám v termináli VS Code, Cursor, Windsurf alebo Antigravity idú cez malé rozšírenie, ktoré je súčasťou tejto aplikácie. Terminál zobrazí alebo doň píše, len keď o to požiadate.",
        codexHint: "Nie je čo inštalovať. Ostrov komunikuje so serverom aplikácie, ktorý Codex spúšťa, kým je otvorený, takže schválenia a odpovede idú priamo do Codexu, nie cez terminál.",
        codexConnected: "Pripojené",
        codexNotRunning: "Spustí sa s Codexom",
        codexNotFound: "Na tomto Macu sa nenašiel",
        installBridge: "Nainštalovať rozšírenie",
        updateBridge: "Aktualizovať rozšírenie",
        settingsUnreadable: "Súbor settings.json sa nedá prečítať, preto ostal nezmenený",
        settingsBusy: "Claude Code stále menil settings.json",
        settingsNoBackup: "Nepodarilo sa uložiť kópiu settings.json, preto ostal nezmenený",
        bridgeMissing: "V aplikácii chýba rozšírenie",
        editorMissingFormat: "%@ nie je nainštalovaný",
        bridgePackageFailed: "Rozšírenie sa nepodarilo zabaliť",
        bridgeRefusedFormat: "%@ rozšírenie odmietol",
        bridgeNoEditors: "Na tomto Macu nie je VS Code, Cursor, Windsurf ani Antigravity",
        openFailed: "Toto okno sa nepodarilo nájsť",
        backgroundMark: "Na pozadí",
        backgroundHelp: "Beží na pozadí bez terminálu. Otvoriť k nej pripojí terminál.",
        backgroundStopped: "Zastavená",
        backgroundFailed: "Zlyhala",
        backgroundNeedsReply: "Čaká na odpoveď",
        logs: "Protokoly",
        logsTitle: "Posledný výstup",
        logsEmpty: "Zatiaľ žiadny výstup",
        logsGone: "Zastavená relácia si výstup neuchováva. Otvorením ju vrátite späť.",
        stopSession: "Zastaviť",
        stopConfirm: "Zastaviť túto reláciu? Konverzácia ostane uložená a Otvoriť ju vráti späť.",
        removeSession: "Odstrániť",
        removeConfirm: "Natrvalo odstrániť túto reláciu? Claude Code ju vymaže, a ak je to bezpečné, aj jej worktree.",
        keepSession: "Ponechať",
        replyEnded: "Ak chcete pokračovať, otvorte túto reláciu",
        commandFailed: "Claude Code to nedokázal",
        newSession: "Nová relácia",
        chooseFolder: "Priečinok",
        browseFolder: "Prehľadávať…",
        noRecentFolders: "Zatiaľ žiadne nedávne projekty",
        firstPrompt: "Prvý prompt (voliteľné)",
        firstPromptRequired: "Prvý prompt",
        runInBackground: "Na pozadí",
        runInTerminal: "Terminál",
        backgroundOffHelp: "Agent View je v Claude Code vypnutý, preto sa relácie dajú spustiť len v termináli.",
        startSession: "Spustiť",
        folderNotTrusted: "Claude Code tomuto priečinku zatiaľ nedôveruje. Raz ho v ňom spustite v termináli a potvrďte.",
        folderInUse: "%@ pracuje v tomto priečinku, preto táto relácia dostane vlastnú kópiu.",
        folderInUseHelp: "Kópia je git worktree, takže si agenti navzájom nemenia súbory. Necommitnuté zmeny zostávajú v priečinku.",
        ownCopy: "Vlastná kópia",
        folderShared: "Táto relácia zdieľa priečinok s %@.",
        shareFolder: "Zdieľať priečinok",
        separateFolder: "Použiť kópiu",
        worktreeFailed: "Worktree sa nepodarilo vytvoriť",
        worktreeMark: "Worktree",
        openWorktree: "Otvoriť priečinok",
        copyBranch: "Kopírovať vetvu",
        branchCopied: "Skopírované",
        removeWorktree: "Odstrániť worktree",
        removeWorktreeConfirm: "Odstrániť tento worktree? Jeho vetva ostane aj so všetkými commitmi.",
        worktreeUnsaved: "Tento worktree má neuložené zmeny. Napriek tomu odstrániť?",
        removeAnyway: "Napriek tomu odstrániť",
        agentPicker: "Agent",
        modelPicker: "Model",
        defaultModel: "Predvolený",
        effortPicker: "Úsilie",
        defaultEffort: "Predvolené",
        backgroundNeedsPrompt: "Na pozadí potrebuje relácia prvý prompt.",
        codexNotStarted: "Server Codexu na pozadí sa nespustil. Skúste Terminál.",
        codexFailed: "Codex nedokázal spustiť reláciu",
        background: "Na pozadí",
        buddies: "Spoločník pre každú reláciu",
        buddiesHint: "Každá relácia a podagent dostane vlastného spoločníka v náhodnom oblečení: Clawda pre Claude Code, malého robota pre Codex. Kliknutím na spoločníka na stránke jeho relácie mu zmeníte oblečenie.",
        wardrobe: "Šatník",
        dressUp: "Zmeniť oblečenie",
        dressUpFormat: "Zmeniť oblečenie: %@",
        surpriseMe: "Prekvap ma",
        ownOutfit: "Späť k pôvodnému oblečeniu",
        goToSession: "Prejsť na reláciu",
        shellTitle: "Škrupina",
        hatTitle: "Na hlave",
        eyewearTitle: "Okuliare a masky",
        extrasTitle: "Doplnky",
        nothing: "Nič",
        shells: [
            .amber: "Jantárová",
            .clay: "Hlinená",
            .coral: "Korálová",
            .iris: "Kosatcová",
            .midnight: "Polnočná",
            .mint: "Mätová",
            .moss: "Machová",
            .orchid: "Orchideová",
            .rose: "Ružová",
            .sky: "Nebeská",
            .teal: "Tyrkysová",
        ],
        hats: [
            .beanie: "Čiapka",
            .beret: "Baretka",
            .bowEars: "Myšie uši s mašľou",
            .cap: "Šiltovka",
            .chef: "Kuchárska čiapka",
            .crown: "Koruna",
            .doomHood: "Kapucňa Doctora Dooma",
            .lokiHorns: "Rohy Lokiho",
            .mouseEars: "Myšie uši",
            .party: "Párty čiapka",
            .propeller: "Čiapka s vrtuľkou",
            .sorcererHat: "Čarodejnícky klobúk",
            .santaHat: "Mikulášska čiapka",
            .pirateHat: "Pirátsky klobúk",
            .cowboyHat: "Kovbojský klobúk",
            .graduationCap: "Promočná čiapka",
            .halo: "Svätožiara",
            .bunnyEars: "Zajačie uši",
            .elfHat: "Čiapka škriatka",
            .antlers: "Parohy soba",
            .earmuffs: "Klapky na uši",
            .treeHat: "Vianočný stromček",
            .snowPile: "Kôpka snehu",
            .thorHelmet: "Prilba Thora",
            .topHat: "Cylinder",
            .wonderTiara: "Tiara Wonder Woman",
        ],
        eyewears: [
            .anaglyph: "3D okuliare",
            .batmanMask: "Maska Batmana",
            .blackPantherMask: "Maska Black Panther",
            .captainMask: "Maska Captain America",
            .daredevilMask: "Maska Daredevila",
            .deadpoolMask: "Maska Deadpoola",
            .doomMask: "Maska Doctora Dooma",
            .flashMask: "Maska Flasha",
            .glasses: "Okuliare",
            .greenLanternMask: "Maska Green Lantern",
            .ironManMask: "Maska Iron Mana",
            .monocle: "Monokel",
            .robinMask: "Maska Robina",
            .heartGlasses: "Okuliare so srdiečkami",
            .catEyeGlasses: "Okuliare mačacie oko",
            .pixelShades: "Pixelové slnečné okuliare",
            .skiGoggles: "Lyžiarske okuliare",
            .eyePatch: "Páska cez oko",
            .redNose: "Červený nos",
            .whiteBeard: "Biela brada",
            .round: "Okrúhle okuliare",
            .shades: "Slnečné okuliare",
            .spiderManMask: "Maska Spider-Mana",
            .starLordMask: "Maska Star-Lorda",
            .venomMask: "Maska Venoma",
            .wolverineMask: "Maska Wolverina",
        ],
        extras: [
            .aquamanTrident: "Trojzubec Aquamana",
            .batarang: "Batarang Batmana",
            .batmanCape: "Plášť Batmana",
            .bow: "Mašľa",
            .bowTie: "Motýlik",
            .captainShield: "Štít Captain America",
            .coffee: "Káva",
            .doomCape: "Plášť Doctora Dooma",
            .fairyWand: "Čarovný prútik",
            .flashEmblem: "Blesk Flasha",
            .flower: "Kvet",
            .hawkeyeBow: "Luk Hawkeya",
            .headphones: "Slúchadlá",
            .ironReactor: "Oblúkový reaktor Iron Mana",
            .lanternEmblem: "Znak Green Lantern",
            .lanternRing: "Prsteň Green Lantern",
            .magicLamp: "Čarovná lampa",
            .balloon: "Balón",
            .iceCream: "Zmrzlina",
            .candyCane: "Cukrová palička",
            .lollipop: "Lízanka",
            .giftBox: "Darček",
            .pizza: "Kúsok pizze",
            .stringLights: "Svetelná reťaz",
            .cocoa: "Kakao",
            .snowball: "Snehová guľa",
            .sparkler: "Prskavka",
            .mjolnir: "Thor / Mjolnir",
            .scarf: "Šál",
            .strangeCape: "Plášť Doctora Strangea",
            .strangeSpell: "Kúzlo Doctora Strangea",
            .supermanCape: "Plášť Supermana",
            .supermanEmblem: "Znak Supermana",
            .thorCape: "Plášť Thora",
            .webShooter: "Pavučina Spider-Mana",
            .wolverineClaws: "Pazúry Wolverina",
        ]
    ).with {
        $0.language = .sk
        $0.progressStyle = "Priebeh úloh"
        $0.progressStyleHint = "Ako sa zoznam úloh relácie zobrazuje v jej riadku."
        $0.progressRing = "Kruh"
        $0.progressDots = "Bodky"
        $0.progressBar = "Pruh"
        $0.awayCard = "Kým ste boli preč"
        $0.awayCardHint = "Keď sa vrátite z uzamknutej obrazovky alebo z prestávky, jedna karta ukáže, čo robili vaše relácie."
        $0.awayMinutes = "Prestávka po"
        $0.autoExpandOpeningHint = "Keď je to vypnuté, relácie zobrazia len oznámenie, vrátane karty „Kým ste boli preč“. Ostrov sa otvorí, keď naň kliknete."
        $0.contextUse = "Zobraziť využitie kontextu"
        $0.contextUseHint = "Malý kruh pri každej relácii ukazuje, aká plná je jej konverzácia, a skôr, ako ju agent skomprimuje, zmení farbu na jantárovú a potom na červenú."
        $0.contextLabel = "Kontext"
        $0.contextFullFormat = "Kontext zaplnený na %d %%"
        $0.contextSoonFormat = "%@ čoskoro skomprimuje túto konverzáciu"
        $0.compactedAtFormat = "Skomprimované o %@"
        $0.teamTitle = "Tím"
        $0.teamTasksTitle = "Úlohy"
        $0.teamWorking = "Pracuje"
        $0.teamIdle = "Nečinný"
        $0.teamWaiting = "Potrebuje vás"
        $0.teamFailed = "Zlyhal"
        $0.teamShutDown = "Ukončený"
        $0.teamTasksFormat = "Tím · úlohy: %1$d z %2$d"
        $0.teamMembersOne = "Tím · %d člen"
        $0.teamMembersFew = "Tím · %d členovia"
        $0.teamMembersMany = "Tím · %d členov"
        $0.teamAsksFormat = "Žiada o použitie %@"
        $0.teamFailedDetail = "Zastavil sa na chybe"
        $0.teamShutDownDetail = "Odišiel z tímu"
        $0.teamFree = "Čaká na úlohu"
        $0.teamBusy = "Zaneprázdnený"
        $0.teamAskerAfter = " sa pýta"
        $0.teamWantsToRunFormat = "%1$@ chce spustiť %2$@"
        $0.teamAnswerInLead = "Odpovedzte v termináli vedúceho."
        $0.teamReplyLeadOnly = "Ak chcete osloviť člena tímu vnútri vedúceho, odpovedzte vedúcemu."
        $0.teamReplyToFormat = "Odpoveď pre %@…"
        $0.teamOpenPaneFormat = "Otvoriť panel %@"
        $0.teamReplyFailed = "Jeho panel sa nepodarilo zastihnúť"
        $0.teamUnowned = "Zatiaľ nikto"
        $0.teamSend = "Odoslať"
        $0.hooksTeamEvents = "Počúva aj tímy agentov: TeammateIdle, TaskCreated a TaskCompleted. Openbar každú z týchto udalostí prepustí."
        $0.stop = "Zastaviť"
        $0.stopHold = "Podržaním zastavíte toto kolo"
        $0.stoppedByYou = "Zastavili ste"
        $0.compact = "Skomprimovať"
        $0.compactInstructions = "Čo zachovať v súhrne (voliteľné)"
        $0.stopFailed = "Nepodarilo sa ju zastihnúť. Urobte to v jej termináli."
        $0.stopInTerminal = "Zastavte ju v jej termináli"
        $0.quietMenu = "Stlmiť alebo skryť"
        $0.quietMute = "Stlmiť"
        $0.quietUnmute = "Zrušiť stlmenie"
        $0.quietHide = "Skryť"
        $0.quietUnhide = "Znova zobraziť"
        $0.quietMuteFolder = "Stlmiť tento priečinok"
        $0.quietUnmuteFolder = "Zrušiť stlmenie priečinka"
        $0.quietHideFolder = "Skryť tento priečinok"
        $0.quietUnhideFolder = "Prestať skrývať tento priečinok"
        $0.quietMuted = "Stlmená"
        $0.quietMutedByFolder = "Stlmená spolu s priečinkom"
        $0.quietHidden = "Skrytá"
        $0.quietShowHidden = "Zobraziť"
        $0.quietHideAgain = "Znova skryť"
        $0.quietHiddenCountFormat = "Skryté: %d"
        $0.noticeFromFormat = "Oznámenie od %@"
        $0.questionFromFormat = "Otázka od %@"
        $0.noticeNow = "teraz"
        $0.noticeDismiss = "Zavrieť"
        $0.noticeYes = "Áno"
        $0.noticeNo = "Nie"
        $0.noticeLeftFormat = "Zostáva %@"
        $0.cliTitle = "Nástroj príkazového riadka"
        $0.cliCaption = "Skripty a agenti tu môžu cez openbar notify, openbar ask a openbar mcp zobrazovať oznámenia a klásť otázky."
        $0.cliInstall = "Nainštalovať"
        $0.cliUninstall = "Odinštalovať"
        $0.cliNotInstalled = "Nenainštalované"
        $0.cliInstalledFormat = "Nainštalované v %@"
        $0.cliOccupiedFormat = "V %@ už je niečo iné"
        $0.cliCancelled = "Zrušené"
        $0.cliFailedFormat = "Nepodarilo sa to: %@"
        $0.cliMissing = "Táto kópia Openbaru nemá nástroj príkazového riadka."
        $0.cliDocs = "Ako to funguje"
        $0.quietFolders = "Stlmené a skryté priečinky"
        $0.quietFoldersCaption = "Priečinok platí aj pre svoje podpriečinky a git worktree. Stlmené relácie ostanú v zozname bez zvukov, ostrova a pripomenutí. Skryté zmiznú zo zoznamu a ich žiadosti o povolenie idú do terminálu."
        $0.quietFoldersEmpty = "Zatiaľ žiadne priečinky. Použite „Stlmiť tento priečinok“ v ponuke relácie alebo priečinok pridajte nižšie."
        $0.quietAddFolder = "Pridať priečinok…"
        $0.quietRemove = "Odstrániť priečinok"
        $0.quietHours = "Tiché hodiny"
        $0.quietHoursCaption = "Bez zvukov a ostrov sa sám neotvorí. Relácie sa v zozname ďalej aktualizujú a pripomenutia počkajú."
        $0.quietFrom = "Od"
        $0.quietTo = "Do"
        $0.quietDays = "Dni"
        $0.quietAsksThrough = "Prepúšťať žiadosti o povolenie"
        $0.quietAsksThroughCaption = "Agent, ktorý na vás čaká, ostrov aj tak otvorí. Dokončené kolá a otázky ostanú potichu."
        $0.quietFocus = "Aj keď je zapnutý režim sústredenia"
        $0.quietFocusCaption = "Používa rovnaké zisťovanie ako pripomenutia. Bez povolenia Prístupnosť sa riadi len rozvrhom."
        $0.detachedAttach = "Pripojiť"
        $0.detachedMark = "odpojená"
        $0.detachedHelpFormat = "Túto reláciu %@ nezobrazuje žiadny terminál. Pripojiť ju otvorí v novom okne."
        $0.attachFailed = "Terminál sa nepodarilo otvoriť"
        $0.inMultiplexerFormat = "V paneli %@"
        $0.awayWaiting = "čaká na vás"
        $0.awayError = "zastavila sa na chybe"
        $0.awayLimited = "narazila na limit"
        $0.awayFinished = "dokončená"
        $0.awayWorking = "stále pracuje"
        $0.awayClose = "Zavrieť"
        $0.minutesFormat = "%d min"
        $0.hoursMinutesFormat = "%1$d h %2$d min"
        $0.awayFilesFormat = "Zmenené súbory: %d"
        $0.handoff = "Odovzdanie"
        $0.handoffWholeSession = "Celá relácia"
        $0.handoffNothingChecked = "Nič sa neoverilo"
        $0.handoffTurnChanges = "Zmeny v tomto kole"
        $0.handoffBack = "Späť"
        $0.handoffOpenTask = "Ešte nedokončená úloha"
        $0.handoffPassed = "v poriadku"
        $0.handoffFailed = "s chybou"
        $0.handoffUnknown = "spustené, výsledok neznámy"
        $0.handoffRunning = "v behu"
        $0.handoffFilesOne = "%d súbor"
        $0.handoffFilesFew = "%d súbory"
        $0.handoffFilesMany = "%d súborov"
        $0.handoffOpenFormat = "Otvorené: %d"
        $0.checkTests = "Testy"
        $0.checkBuild = "Zostavenie"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Kontrola typov"
        $0.checkFormat = "Formátovanie"
        $0.handoffCheckFailedFormat = "%@ s chybou"
        $0.groupSessions = "Zoskupiť relácie"
        $0.groupNone = "Jeden zoznam"
        $0.groupByProject = "Podľa projektu"
        $0.groupByAgent = "Podľa agenta"
        $0.groupingSetting = "Zoskupiť zoznam"
        $0.groupingSettingHint = "Relácie jedného projektu alebo jedného agenta sú spolu pod hlavičkou, ktorú môžete zbaliť."
        $0.groupFolded = "Zbalené"
        $0.groupOpen = "Rozbalené"
        $0.groupOpenHint = "Zobrazí relácie skupiny."
        $0.groupFoldHint = "Skryje relácie skupiny."
        $0.groupCountFormat = "Relácie: %d"
        $0.groupWaitingFormat = "Čaká na vás: %d"
        $0.remindersSetting = "Pripomínať"
        $0.remindersSettingHint = "Keď relácia čaká a nikto nereaguje, ostrov sa na nej znova otvorí a prehrá jej zvuk. Nie však vtedy, keď je vpredu jej vlastná karta terminálu alebo je obrazovka zamknutá."
        $0.remindPermission = "Nezodpovedané povolenie"
        $0.remindQuestion = "Nezodpovedaná otázka"
        $0.remindFinished = "Dokončené kolo, na ktoré sa nikto nepozrel"
        $0.remindAfter = "Pripomenúť po"
        $0.remindEvery = "Pripomenúť znova"
        $0.remindOnce = "Raz"
        $0.remindEveryFormat = "Raz za %d min"
        $0.remindDuringFocus = "Aj počas režimu sústredenia"
        $0.remindDuringFocusHint = "Pripomína aj vtedy, keď je zapnutý režim sústredenia alebo Nerušiť. Inak pripomenutie počká, kým sa skončí."
        $0.reminderStill = "Stále čaká"
        $0.reminderTitleFormat = "Čakajúce relácie: %d"
        $0.placementSetting = "Kde zobrazovať relácie"
        $0.placementSettingHint = "Relácie sa zobrazujú na ostrove, v paneli pod vlastnou ikonou v lište s ponukami alebo na oboch miestach. Lišta s ponukami funguje, aj keď je ostrov vypnutý."
        $0.placementIsland = "Ostrov"
        $0.placementMenuBar = "Lišta s ponukami"
        $0.placementBoth = "Oboje"
        $0.menuBarOpens = "Otvoriť panel, keď vás relácia potrebuje"
        $0.menuBarOpensHint = "Len keď ste na ploche alebo v Openbare, rovnako ako pri ostrove. Inak ikona pulzuje a žiadosť počká."
        $0.menuBarItemName = "Relácie Openbar"
        $0.menuBarWaitingNone = "Nič na vás nečaká"
        $0.menuBarWaitingOne = "%d relácia na vás čaká"
        $0.menuBarWaitingFew = "%d relácie na vás čakajú"
        $0.menuBarWaitingMany = "%d relácií na vás čaká"
        $0.menuBarOpenSessions = "Otvoriť relácie"
        $0.menuBarOpenAsk = "Otvoriť"
        $0.menuBarSettings = "Nastavenia relácií…"
        $0.menuBarAsksAction = "Zobraziť čakajúce žiadosti"
        $0.menuBarAnnouncementFormat = "%@ vás potrebuje"
        $0.queueTitleFormat = "Čaká: %d"
        $0.allowAll = "Povoliť všetko"
        $0.allowAllHelp = "Povolí žiadosti, ktoré vyzerajú bezpečne. Ostatné tu na vás počkajú."
        $0.batchApprovals = "Nedávne hromadné povolenia"
        $0.batchApprovalsHint = "Každá žiadosť, ktorú vo fronte prepustilo „Povoliť všetko“, od najnovšej, s celým príkazom alebo cestami k súborom. Žiadosti, ktoré ste povolili jednotlivo, sa tu neuvádzajú. Na tomto Macu ostáva posledných 500."
        $0.batchApprovalsEmpty = "Cez „Povoliť všetko“ zatiaľ nič neprešlo."
        $0.batchApprovalsClear = "Vymazať"
        $0.batchApprovalsCountFormat = "Povolené: %d"
        $0.queueHeldBackFormat = "Ostáva pre vás: %d"
        $0.queueReview = "Skontrolovať"
        $0.queueOpenHelp = "Otvoriť túto žiadosť na stránke jej relácie"
        $0.riskUnassessed = "Zatiaľ neskontrolované"
        $0.riskRule = "Vaše nastavenia vyžadujú potvrdenie"
        $0.riskDeletes = "Maže súbory"
        $0.riskOutside = "Mimo projektu"
        $0.riskNetwork = "Používa sieť"
        $0.riskSystem = "Mení systém"
        $0.riskRunsCode = "Spúšťa kód, ktorý si zostaví"
        $0.riskUnfamiliar = "Neznámy nástroj"
        $0.autoMark = "auto"
        $0.autoMarkHelpCodex = "Codex tu beží s vypnutými schváleniami. Ostrov prepúšťa jeho žiadosti o povolenie a otázky vám stále prináša."
        $0.autoMarkHelpClaude = "Claude Code tu beží s bypass permissions. Ostrov prepúšťa jeho žiadosti o povolenie a otázky vám stále prináša."
        $0.letThroughTitle = "Prepustené"
        $0.letThroughAlways = "Vždy pokračovať"
        $0.moreLetThroughFormat = "Ďalšie: %d"
        $0.rulesTitle = "Pravidlá"
        $0.rulesCaption = "Povoľte, opýtajte sa alebo zamietnite, o čo ktorýkoľvek agent žiada, ešte pred zobrazením karty. Zamietnutie má prednosť pred povolením a reťazený alebo presmerovaný príkaz sa s povolením nikdy nezhoduje. Pravidlá zostávajú v Openbare a nemenia nastavenia agentov."
        $0.rulesEmpty = "Zatiaľ žiadne pravidlá."
        $0.ruleNew = "Nové pravidlo"
        $0.ruleAdd = "Pridať pravidlo"
        $0.ruleRemove = "Odstrániť pravidlo"
        $0.ruleFolder = "Priečinok"
        $0.ruleAgents = "Agenti"
        $0.ruleAllProjects = "Všetky projekty"
        $0.ruleAllAgents = "Všetci agenti"
        $0.ruleOutside = "Iba mimo projektu"
        $0.ruleRefused = "Iba jednoduché slová: bez ; | & > < $, úvodzoviek a zátvoriek."
        $0.ruleActionLabel = "Akcia"
        $0.ruleWhat = "Zhoduje sa s"
        $0.makeRule = "Vytvoriť pravidlo…"
        $0.byRuleTitle = "Podľa pravidla"
        $0.ruleAllow = "Povoliť"
        $0.ruleAsk = "Opýtať sa"
        $0.ruleDeny = "Zamietnuť"
        $0.ruleCommand = "Príkaz"
        $0.ruleEdit = "Úprava súboru"
        $0.ruleTool = "Nástroj"
        $0.rulePatternCommand = "Prvé slová, napr. npm test"
        $0.rulePatternEdit = "Súbor alebo priečinok, napr. src alebo *.env"
        $0.rulePatternTool = "Názov nástroja, napr. WebFetch"
        $0.allowedByRuleFormat = "Povolené pravidlom: %@"
        $0.deniedByRuleFormat = "Zamietnuté pravidlom: %@"
        $0.continueAtFormat = "Pokračovať o %@"
        $0.continueTitle = "Pokračovať po limite"
        $0.continueSwitch = "Pokračovať sama"
        $0.continueInFormat = "Pokračuje o %@"
        $0.continueSending = "Pokračuje sa…"
        $0.continuedFormat = "Pokračovala o %@."
        $0.continuedLateFormat = "Pokračovala neskoro, o %@: počítač pri obnovení spal."
        $0.continueGaveUp = "Hneď znova narazila na limit, Openbar to už neskúša."
        $0.continueFailed = "Openbar nemohol písať do relácie."
        $0.continueAfterLimitSetting = "Pokračovať po obnovení limitu"
        $0.continueAfterLimitCaption = "Keď sa relácia zastaví na limite plánu, Openbar do nej minútu po obnovení napíše odpoveď."
        $0.continueAfterLimitOff = "Vypnuté"
        $0.continueAfterLimitAsk = "Pýtať sa pri každej relácii"
        $0.continueAfterLimitAlways = "Vždy"
        $0.continueAfterLimitText = "Odpoveď"
        $0.continueAfterLimitTextCaption = "Čo Openbar napíše do relácie."
        $0.laterStartNow = "Spustiť teraz"
        $0.laterStartAt = "Spustiť o…"
        $0.laterToday = "Dnes"
        $0.laterTomorrow = "Zajtra"
        $0.laterLimitReset = "Keď sa obnoví môj limit"
        $0.laterHour = "Hodina"
        $0.laterMinute = "Minúta"
        $0.laterScheduleFormat = "Spustiť o %@"
        $0.laterCancel = "Zrušiť"
        $0.laterPast = "Ten čas už prešiel."
        $0.laterFull = "Openbar nemôže naplánovať ďalšie relácie."
        $0.scheduledTitle = "Naplánované"
        $0.scheduledInFormat = "o %@"
        $0.scheduledAtResetFormat = "Pri obnovení limitu, %@"
        $0.scheduledMissedFormat = "Zmeškané o %@"
        $0.scheduledMissedHelp = "Openbar bol v tom čase zatvorený alebo počítač spal."
        $0.scheduledFailedFormat = "Nespustilo sa: %@"
        $0.scheduledStarting = "Spúšťa sa…"
        $0.scheduledNoPrompt = "Bez prvej požiadavky"
        $0.scheduledEdit = "Upraviť"
        $0.scheduledSkip = "Preskočiť"
        $0.scheduledSave = "Uložiť"
        $0.scheduledCountFormat = "Naplánované: %@"
        $0.worktreeCopyFiles = "Kopírované súbory"
        $0.worktreeCopyFilesHelp = "Každý nový worktree tohto repozitára dostane kópiu týchto ignorovaných súborov."
        $0.worktreeCopyFilesNone = "Ignorované súbory ako .env sa do worktree nedostanú, ak ich nepridáte."
        $0.worktreeCopyFilesNoMatch = "Týmto vzorom nezodpovedajú žiadne ignorované súbory."
        $0.worktreeCopyShared = "Zo súboru .worktreeinclude v repozitári"
        $0.worktreeCopyAdd = "Pridať súbor alebo vzor"
        $0.worktreeCopyRemoveFormat = "Nekopírovať %@"
        $0.worktreeCopyRefused = "Použite cestu alebo vzor vnútri repozitára."
        $0.worktreeSetupCommand = "Prípravný príkaz"
        $0.worktreeSetupCommandHelp = "Spustí sa v každom novom worktree pred štartom agenta."
        $0.worktreeSetupFromFormat = "Návrh z %@"
        $0.worktreeSetupClaudeHook = "Worktree pre Claude Code tu vytvára hook WorktreeCreate, preto tieto nastavenia neplatia."
        $0.worktreeSettingUpTitle = "Pripravuje sa"
        $0.worktreeSettingUpFormat = "Pripravuje sa: %@"
        $0.worktreeSetupFailedCodeFormat = "Príprava zlyhala s kódom %@"
        $0.worktreeSetupFailed = "Príprava sa predčasne zastavila"
        $0.worktreeSetupNotRun = "Prípravný príkaz sa nepodarilo spustiť"
        $0.worktreeSetupInterrupted = "Openbar sa počas prípravy zavrel"
        $0.worktreeSetupCopyFailed = "Niektoré súbory sa nepodarilo skopírovať"
        $0.worktreeSetupStartAnyway = "Aj tak spustiť"
        $0.worktreeSetupTryAgain = "Skúsiť znova"
        $0.worktreeSetupCopiedFormat = "Skopírované: %@"
        $0.worktreeSetupMissedFormat = "Neskopírované: %@"
        $0.worktreeSetupOutput = "Výstup prípravy"
        $0.sendWhenDone = "Odoslať po dokončení"
        $0.queuedTitle = "Odíde, keď skončí"
        $0.queuedSending = "Odosiela sa…"
        $0.queuedRemove = "Odstrániť"
        $0.unsentTitle = "Neodoslané požiadavky"
        $0.unsentEnded = "Relácia skončila skôr, ako odišla."
        $0.unsentFailed = "Openbar ju nemohol odoslať."
        $0.unsentCopy = "Kopírovať"
        $0.unsentCopied = "Skopírované"
        $0.autoModeSetting = "Nechať relácie v automatickom režime bežať bez ostrova"
        $0.autoModeSettingHint = "Relácia spustená v režime svojho agenta bez pýtania nikdy nečaká na ostrove: Claude Code s bypass permissions, Codex s vypnutými schváleniami (yolo), Grok CLI v režime always-approve. Jej žiadosti prejdú hneď a vypíšu sa na jej stránke. Otázky k vám prichádzajú aj naďalej."
        $0.alwaysProceedSetting = "Vždy pokračovať"
        $0.alwaysProceedSettingHint = "Ostrov bez pýtania povolí každú žiadosť o povolenie od agentov, ktorých vyberiete, v akomkoľvek režime. Otázky k vám prichádzajú aj naďalej."
        $0.alwaysProceedConfirmTitleFormat = "Vždy pokračovať pre %@?"
        $0.alwaysProceedConfirmMessageFormat = "Ostrov povolí každý príkaz a zmenu súboru, o ktoré %@ požiada, v každej relácii a režime, bez toho, aby vám ich najprv ukázal. Patrí sem aj mazanie súborov a prístup k sieti. Otázky k vám prichádzajú aj naďalej a každá povolená žiadosť sa vypíše na stránke relácie."
        $0.alwaysProceedConfirm = "Vždy pokračovať"
        $0.cancel = "Zrušiť"
        $0.alwaysProceedOnWarning = "Zapnuté: žiadosti tohto agenta sa povoľujú bez pýtania."
        $0.waitingMinutesFormat = "čaká %d min"
        $0.waitingHoursMinutesFormat = "čaká %1$d h %2$d min"
        $0.diffNewFile = "Nový súbor"
        $0.diffDeletedFile = "Vymaže súbor"
        $0.diffReplacesFile = "Nahradí celý súbor"
        $0.diffNewCell = "Nová bunka"
        $0.diffDeletedCell = "Vymaže bunku"
        $0.diffEveryMatch = "Každý výskyt"
        $0.diffCellFormat = "Bunka %@"
        $0.diffPlacesFormat = "Miesta: %d"
        $0.diffMovesToFormat = "Presunie sa do %@"
        $0.diffMoreLinesOne = "… %d ďalší riadok"
        $0.diffMoreLinesFew = "… %d ďalšie riadky"
        $0.diffMoreLinesMany = "… %d ďalších riadkov"
        $0.diffHiddenLinesOne = "%d nezmenený riadok"
        $0.diffHiddenLinesFew = "%d nezmenené riadky"
        $0.diffHiddenLinesMany = "%d nezmenených riadkov"
        $0.diffShowLine = "Zobraziť riadok"
        $0.diffShowAllOne = "Zobraziť %d riadok"
        $0.diffShowAllFew = "Zobraziť všetky %d riadky"
        $0.diffShowAllMany = "Zobraziť všetkých %d riadkov"
        $0.diffShowBelowFormat = "Zobraziť ďalších %d riadkov nižšie"
        $0.diffShowAboveFormat = "Zobraziť ďalších %d riadkov vyššie"
        $0.diffCountsFormat = "Pridané: %1$d, odstránené: %2$d"
        $0.diffAdded = "Pridané"
        $0.diffRemoved = "Odstránené"
        $0.diffUnchanged = "Bez zmeny"
        $0.diffLineFormat = "%1$@, riadok %2$d"
        $0.answerInAgentFormat = "Na toto odpovedzte v %@."
        $0.onlyAgentAnswersFormat = "Na toto môže odpovedať len %@."
        $0.originHelpCowork = "Relácia Cowork v Claude Desktop"
        $0.originHelpDesktop = "Relácia na karte Code v Claude Desktop"
        $0.claudeDesktopCodeTab = "Relácie z karty Code"
        $0.claudeDesktopCodeTabHint = "Relácie z karty Code v Claude Desktop so štítkom Desktop. Prichádzajú cez hooky Claude Code, takže na povolenia môžete odpovedať na ostrove."
        $0.claudeDesktopCowork = "Čítať relácie Cowork"
        $0.claudeDesktopCoworkHint = "Číta súbory relácií, ktoré Claude Desktop ukladá pre Cowork, bez toho, aby ich menil, a zobrazuje relácie aktívne v posledných minútach. Cowork sa pýta a prijíma odpovede len v Claude Desktop."
        $0.replyInAgentFormat = "Odpovedať v %@"
        $0.agentHooksOutdated = "Vyžaduje aktualizáciu"
        $0.tryAgain = "Skúsiť znova"
        $0.agentOff = "Vypnuté"
        $0.agentTurningOff = "Vypína sa…"
        $0.agentConnected = "Pripojené"
        $0.agentConnectedNotFound = "Pripojené, na tomto Macu sa nenašiel"
        $0.agentUpdating = "Aktualizuje sa…"
        $0.agentConnecting = "Pripája sa…"
        $0.opensInTerminalFormat = "%@ sa otvorí v termináli s vaším prvým promptom."
        $0.agentHooksUnreadable = "Jeho nastavenia sa nepodarilo prečítať"
        $0.agentsTitle = "Ďalší agenti"
        $0.agentsHint = "Každý agent nainštalovaný na tomto Macu sa pripája samostatne: ostrov po vytvorení zálohy pridá jeho hooky alebo plugin vedľa vašich vlastných. Vypnutím agenta sa odstráni len to, čo pridal ostrov."
        $0.agentHintGemini = "Hooky v ~/.gemini/settings.json, vedľa vašich vlastných. Relácie ukazujú, čo beží a kedy Gemini CLI čaká na vás. Povoliť, Vždy a Zamietnuť stlačia klávesy jeho výzvy tam, kde ich jeho terminál prijíma (Gemini CLI 0.66 alebo novší); inde odpovedáte v Gemini CLI. Odpovede sa píšu do jeho terminálu."
        $0.agentHintCopilot = "Vlastný súbor hookov ostrova v ~/.copilot/hooks. Relácie ukazujú, čo beží a kedy Copilot CLI čaká na vás. Povoliť, Vždy a Zamietnuť stlačia klávesy jeho výzvy tam, kde ich jeho terminál prijíma (Copilot CLI 1.0.105 alebo novší); inde odpovedáte v Copilot CLI. Odpovede sa píšu do jeho terminálu."
        $0.agentHintOpenCode = "Vlastný plugin ostrova v ~/.config/opencode/plugins. Ukazuje, čo každá relácia robí, a z ostrova umožňuje povoliť alebo zamietnuť žiadosti OpenCode o povolenie a posielať odpovede."
        $0.agentHintCursor = "Hooky v ~/.cursor/hooks.json, vedľa vašich vlastných, pre agenta Cursor a cursor-agent. Schválenia ostávajú v aplikácii Cursor; Otvoriť vás tam prenesie."
        $0.agentHintPi = "Vlastné rozšírenie ostrova v ~/.pi/agent/extensions. Ukazuje, čo každá relácia robí, a posiela odpovede z ostrova; Pi sa na povolenia nepýta a na dialóg, ktorý otvorí iné rozšírenie, sa odpovedá v Pi."
        $0.agentHintVibe = "Hooky v ~/.vibe/hooks.toml, za vašimi vlastnými. Relácie ukazujú, čo beží a kedy Mistral Vibe čaká na vás. Pri reláciách spustených cez „Nová relácia“ sa na jeho schválenia a otázky odpovedá tu, cez server aplikácie Vibe; pri tých, ktoré spustíte sami, sa odpovedá v termináli a odpovede sa píšu tam."
        $0.agentHintDevin = "Hooky v ~/.config/devin/config.json, vedľa vašich vlastných. Relácie ukazujú, čo beží a kedy Devin CLI čaká na vás; na jeho žiadosti o povolenie odpovedáte v termináli a odpovede sa píšu tam."
        $0.agentHintGrok = "Hooky vo vlastnom súbore ostrova v ~/.grok/hooks. Relácie ukazujú, čo beží a kedy Grok CLI čaká na vás. Povoliť a Zamietnuť stlačia Enter alebo Ctrl-C v jeho výzve v Termináli, iTerm2, tmux, zellij, WezTerm alebo kitty; inde odpovedáte v Grok CLI. Na jeho otázky sa odpovedá tam a odpovede sa píšu do jeho terminálu."
        $0.agentHintZCode = "Hooky v ~/.zcode/cli/config.json, vedľa vašich vlastných, pre zcode a aplikáciu ZCode. Relácie ukazujú, čo beží a kedy ZCode čaká na vás. Povoliť, Zamietnuť a jeho otázky sa riešia tu alebo v ZCode, platí prvá odpoveď; odpovede sa píšu do terminálu relácie zcode."
        $0.agentHintQwen = "Hooky v ~/.qwen/settings.json, vedľa vašich vlastných, pre qwen. Relácie ukazujú, čo beží a kedy Qwen Code čaká na vás. Povoliť a Zamietnuť sa riešia na ostrove, ktorý žiadosť Qwen Code podrží, kým neodpoviete: ak chcete odpovedať radšej v Qwen Code, stlačte Otvoriť. Jeho otázky a plány sa tiež riešia na ostrove, klávesmi napísanými do jeho terminálu; odpovede sa píšu tiež tam."
        $0.agentInEditorFormat = "%@ v %@"
        $0.agentHintCline = "Do Cline sa nič nepridáva: ostrov číta relácie, ktoré Cline ukladá v ~/.cline, z VS Code (a editorov na ňom postavených) aj z cline. V CLI sa Schváliť, Zamietnuť a jeho otázky riešia na ostrove klávesmi napísanými do jeho terminálu alebo cez hub Cline; odpovede idú rovnakou cestou. Rozšírenie sa pýta vo vlastnom paneli, kam vás prenesie Otvoriť."
        $0.agentHintKimi = "Hooky v ~/.kimi-code/config.toml, vedľa vašich vlastných, pre kimi, kimi web a aplikáciu Kimi Code. Relácie ukazujú, čo beží a kedy Kimi Code čaká na vás. Povoliť, Vždy, Zamietnuť, jeho otázky a plány sa riešia na ostrove: klávesmi napísanými do jeho terminálu v Termináli, iTerm2, tmux, zellij, WezTerm alebo kitty a cez vlastný server Kimi v kimi web a v aplikácii. Odpovede idú rovnakou cestou. Kimi Code pre VS Code sa pýta vo vlastnom paneli, kam vás prenesie Otvoriť."
        $0.agentHintGoose = "Do Goose sa nič nepridáva: ostrov číta relácie, ktoré Goose ukladá v ~/.local/share/goose, z goose session, goose run, jeho desktopovej aplikácie a goose acp vo vašom editore. V CLI sa Povoliť, Vždy a Zamietnuť riešia na ostrove klávesmi napísanými do jeho terminálu a odpovede idú rovnakou cestou. Desktopová aplikácia a editory sa pýtajú vo vlastných oknách, kam vás prenesie Otvoriť."
        $0.agentHintOpenClaw = "Vlastný plugin ostrova v ~/.openclaw/extensions, zapnutý v openclaw.json vedľa vašich vlastných nastavení. Relácie z openclaw tui, Control UI a vašich chatovacích aplikácií ukazujú, čo beží a kedy OpenClaw čaká na vás. Povoliť, Vždy a Zamietnuť sa na ostrove riešia pri príkazoch, na ktoré sa OpenClaw pýta, keď zapnete jeho exec approvals, a odpovede idú priamo do relácie."
        $0.agentHintAider = "Do Aider sa nič nepridáva: ostrov nájde aider podľa jeho procesu a číta jeho históriu chatu a terminál. Na jeho otázky áno/nie sa odpovedá na ostrove klávesmi napísanými do jeho terminálu v Termináli, iTerm2, tmux, WezTerm alebo kitty, kde ostrov dokáže otázku prečítať z obrazovky; inde odpovedáte v Aider. Odpovede sa píšu tiež tam."
        $0.agentHintAmp = "Vlastný plugin ostrova v ~/.config/amp/plugins, pre amp a runnery, ktoré obsluhujú vaše vlákna Amp. Vlákna ukazujú, čo beží a kedy Amp čaká na vás. Amp sa predvolene na nič nepýta; na to, na čo sa pýtajú vaše vlastné pravidlá alebo pluginy, sa odpovedá v Amp, kam vás prenesie Otvoriť. Odpovede idú priamo do vlákna."
        $0.agentHintDeepSeek = "Vlastný plugin ostrova v ~/.dsh, ktorý načíta jeden riadok v ~/.dsh/cordis.patch.yml vedľa vašich vlastných, pre dsh web, aplikáciu DeepSeek Harness, dsh headless a dsh acp. Relácie ukazujú, čo beží a kedy DeepSeek Harness čaká na vás. Povoliť, Zamietnuť a jeho otázky sa riešia na ostrove alebo v jeho vlastnom okne, platí prvá odpoveď, a odpovede idú priamo do relácie. Zmena pluginu sa do už bežiaceho dsh dostane po jeho reštarte."
        $0.agentHintCodeBuddy = "Hooky v ~/.codebuddy/settings.json, vedľa vašich vlastných, pre codebuddy a CodeBuddy IDE. Relácie ukazujú, čo beží a kedy CodeBuddy čaká na vás. Povoliť a Zamietnuť sa riešia na ostrove, ktorý žiadosť CodeBuddy Code podrží, kým neodpoviete: ak chcete odpovedať radšej v CodeBuddy, stlačte Otvoriť. Jeho otázky a plány sa tiež riešia na ostrove, klávesmi v iTerm2, tmux, zellij, WezTerm, kitty alebo Alacritty; odpovede sa píšu do jeho terminálu. IDE sa pýta vo vlastnom okne."
        $0.agentHintCommandCode = "Vlastný mod ostrova v ~/.commandcode/mods, pre cmd, cmd -p a cmd acp. Relácie ukazujú, čo beží a kedy Command Code čaká na vás. Povoliť, Zamietnuť a jeho otázky sa riešia na ostrove, ktorý žiadosť Command Code podrží, kým neodpoviete: ak chcete odpovedať radšej v Command Code, stlačte Otvoriť. Na plán a bezpečnostné kontroly Command Code sa odpovedá v Command Code. Odpovede idú priamo do relácie. Už bežiaca relácia načíta mod po reštarte."
        $0.agentHintMiniMax = "Hooky v ~/.minimax/hooks.json, vedľa vašich vlastných, pre mcode. Relácie ukazujú, čo beží a kedy MiniMax čaká na vás. Povoliť a Zamietnuť sa dajú na ostrove použiť niekoľko sekúnd, presne tak dlho, ako MiniMax čaká na hook; potom sa MiniMax pýta vo svojom termináli, kde ostrov stále odpovedá klávesmi v iTerm2, tmux, zellij, WezTerm, kitty alebo Alacritty. Jeho otázky a plány sa riešia rovnako. Odpovede sa píšu do jeho terminálu."
        $0.agentHintMiMo = "Vlastný plugin ostrova v ~/.config/mimocode/plugins, pre mimo a aplikáciu Xiaomi MiMo, ktorej jadrom je MiMo Code. Relácie ukazujú, čo beží a kedy MiMo čaká na vás. Povoliť, Zamietnuť a jeho otázky sa riešia na ostrove alebo v MiMo, platí prvá odpoveď, a odpovede idú priamo do relácie. MiMo načítava pluginy pri spustení: po kliknutí na Nainštalovať raz reštartujte už bežiace mimo alebo Xiaomi MiMo."
        $0.agentHintOhMyPi = "Vlastné rozšírenie ostrova v ~/.omp/agent/extensions, pre omp. Relácie ukazujú, čo beží a kedy Oh My Pi čaká na vás. Povoliť, Zamietnuť, plány a jeho otázky sa riešia na ostrove alebo v Oh My Pi, platí prvá odpoveď; na formulár, ktorý ostrov nevie zobraziť, bezpečnostnú kontrolu alebo obmedzený priečinok sa odpovedá v Oh My Pi. Odpovede idú priamo do relácie. Už bežiaca relácia načíta rozšírenie po reštarte."
        $0.agentHintQoder = "Hooky v ~/.qoder/settings.json, vedľa vašich vlastných, pre qodercli a Qoder IDE. Relácie ukazujú, čo beží a kedy Qoder čaká na vás. Povoliť, Zamietnuť, Vždy, jeho otázky a plány sa riešia na ostrove alebo v Qoder, platí prvá odpoveď, a odpovede sa píšu do jeho terminálu. IDE sa pýta vo vlastnom okne. Pre Qoder CN alebo QoderWork pridajte na stránke Hooks ~/.qoder-cn alebo ~/.qoderwork."
        $0.agentHintKilo = "Vlastný plugin ostrova v ~/.config/kilo, pre kilo, Kilo Desktop a Kilo Code vo VS Code a JetBrains, ktoré vnútri spúšťajú kilo. Relácie ukazujú, čo beží a kedy Kilo čaká na vás. Povoliť, Zamietnuť, jeho otázky a plány sa riešia na ostrove alebo v Kilo, platí prvá odpoveď, a odpovede idú priamo do relácie. Kilo načítava pluginy pri spustení: po kliknutí na Nainštalovať raz reštartujte už bežiace kilo, Kilo Desktop alebo editor."
        $0.agentHintTrae = "Hooky v ~/.trae/hooks.json, vedľa vašich vlastných, pre TRAE IDE, jeho režim SOLO a okno Agent. Trae ich spúšťa, keď v Trae zapnete Settings › Hooks › Global. Relácie ukazujú, čo beží a kedy Trae čaká na vás; na jeho schválenia a otázky sa odpovedá v Trae. Pre TRAE CN pridajte na stránke Hooks ~/.trae-cn."
        $0.agentHintTraeCli = "Hooky v ~/.trae/cli/hooks.json, vedľa vašich vlastných, pre traecli. TRAE CLI vás raz požiada, aby ste novým hookom dôverovali: vyberte Trust all a pokračujte. Relácie ukazujú, čo beží a kedy TRAE CLI čaká na vás. Povoliť a Zamietnuť sa riešia na ostrove, ktorý žiadosť TRAE CLI podrží, kým neodpoviete; keď reláciu otvoríte, spýta sa v termináli. Jeho otázky a plány sa riešia tam a odpovede sa píšu doň."
        $0.agentHintKiro = "Vlastný súbor hookov ostrova v ~/.kiro/hooks, pre kiro-cli. Relácie ukazujú, čo beží a kedy Kiro CLI čaká na vás. Povoliť a Zamietnuť sa riešia na ostrove, ktorý žiadosť Kiro podrží, kým neodpoviete; keď reláciu otvoríte, Kiro sa spýta v termináli, kde mu ostrov stále môže odpovedať klávesmi v Termináli, iTerm2, tmux, zellij, WezTerm alebo kitty. Odpovede sa píšu tiež tam."
        $0.agentHintDroid = "Hooky v ~/.factory, vedľa vašich vlastných, pre droid. Relácie ukazujú, čo beží a kedy Factory Droid čaká na vás. Povoliť a Zamietnuť, jeho otázky a špecifikácie sa riešia na ostrove klávesmi napísanými do jeho terminálu v Termináli, iTerm2, tmux, zellij, WezTerm alebo kitty; inde odpovedáte vo Factory Droid. Odpovede sa píšu tiež tam."
        $0.agentHintHermes = "Hooky v ~/.hermes/config.yaml, vedľa vašich vlastných, pre hermes, jeho terminálové rozhranie a aplikáciu. Hermes vás raz požiada o povolenie každého nového hooku: v jeho termináli odpovedzte y alebo raz spustite hermes --accept-hooks. Dovtedy ich jeho aplikácia a brána preskakujú. Povoliť, Zamietnuť a jeho otázky sa riešia na ostrove, v jeho terminálovom rozhraní, v Ink UI a v aplikácii. Heslo pre sudo sa stále zadáva v Hermes. Chaty, na ktoré odpovedá na Telegrame, Discorde a podobne, sa nezobrazujú."
        $0.hermesOff = "Zapnutím sa hooky ostrova pridajú do ~/.hermes/config.yaml, vedľa vašich. Hermes sa potom pred spustením každého z nich raz opýta v termináli."
        $0.hermesWaitingFormat = "Hermes zatiaľ nepovolil niektoré hooky ostrova (počet: %d), preto ich preskakuje. Keď sa hermes opýta v termináli, odpovedzte y, alebo raz spustite hermes --accept-hooks."
        $0.hermesApproved = "Hermes spúšťa hooky ostrova. Na jeho žiadosti o povolenie a otázky môžete odpovedať na ostrove."
        $0.agentHintAntigravity = "Hooky v ~/.gemini/config/hooks.json, vedľa vašich vlastných, pre aplikáciu Antigravity, jej IDE a agy. Relácie ukazujú, čo jej agent spúšťa; schválenia ostávajú v Antigravity a Otvoriť vás tam prenesie."
        $0.stepProject = "Projekt"
        $0.stepAgent = "Agent"
        $0.stepOptions = "Možnosti"
        $0.stepPrompt = "Prompt"
        $0.stepsLabel = "Kroky"
        $0.stepLabelFormat = "Krok %1$d z %2$d: %3$@"
        $0.previousStep = "Späť"
        $0.nextStep = "Ďalej"
        $0.rememberedProject = "Spustí sa ako naposledy. Kliknutím prejdete na prompt."
        $0.safeCommands = "Bezpečné príkazy"
        $0.safeCommandsHelp = "Spúšťajú sa bez pýtania, len v tejto relácii. Na všetko ostatné sa stále pýta tu."
        $0.safeCountOne = "%d bezpečný príkaz"
        $0.safeCountFew = "%d bezpečné príkazy"
        $0.safeCountMany = "%d bezpečných príkazov"
        $0.addCommand = "Pridať príkaz"
        $0.removeCommand = "Odstrániť"
        $0.commandRefused = "Len jednoduché príkazy: bez úvodzoviek, ; | & > $ alebo *."
        $0.replyWarpMultiplexer = "Odpovede sa do Warpu dostanú, keď relácia beží v tmux alebo zellij"
        $0.unsureNotShownFormat = "Nedalo sa zistiť, či je karta %@ tejto relácie vpredu, preto sa nič nenapísalo"
        $0.unsureSeveralFormat = "Ako karta tejto relácie vyzerala viac ako jedna karta %@, preto sa nič nenapísalo"
        $0.unsureTakenFormat = "Na karte %@ tejto relácie beží pred ňou niečo iné, preto sa nič nenapísalo"
        $0.replyJetBrainsBridge = "Ak chcete odpovedať, nainštalujte most JetBrains"
        $0.replyJetBrainsRestartFormat = "Ak chcete odpovedať, reštartujte %@"
        $0.bridgeSettings = "Nastavenia"
        $0.jetbrainsTitle = "Most JetBrains"
        $0.jetbrainsNone = "Nenašli sa žiadne IDE JetBrains"
        $0.jetbrainsHint = "Otvoriť nájde okno projektu relácie v akomkoľvek IDE JetBrains. S pluginom mostu vyberie aj kartu terminálu a odpovede sa píšu do nej. IDE plugin načíta po reštarte."
        $0.installPlugin = "Nainštalovať plugin"
        $0.updatePlugin = "Aktualizovať plugin"
        $0.removeBridge = "Odstrániť"
        $0.jetbrainsRestartFormat = "Reštartujte %@, aby sa načítal"
        $0.jetbrainsRestartRemovedFormat = "Reštartujte %@, aby sa uvoľnil"
        $0.jetbrainsMissing = "Táto verzia Openbaru nemá most JetBrains."
        $0.recentShow = "Nedávne relácie"
        $0.recentBack = "Bežiace relácie"
        $0.recentSearch = "Hľadať"
        $0.recentResume = "Pokračovať"
        $0.recentBackground = "Pokračovať na pozadí"
        $0.recentFork = "Rozvetviť"
        $0.recentFolder = "Otvoriť priečinok"
        $0.recentCopy = "Kopírovať príkaz na pokračovanie"
        $0.recentCopied = "Skopírované"
        $0.recentHide = "Skryť"
        $0.recentHidden = "Skrytá"
        $0.recentUndo = "Vrátiť späť"
        $0.recentClear = "Vymazať nedávne"
        $0.recentClearConfirmFormat = "Vymazať %d"
        $0.recentEmptyTitle = "Nič nedávne"
        $0.recentEmptyDetail = "Relácie sa tu zobrazia, keď skončia."
        $0.recentNoMatches = "Žiadne zhody"
        $0.recentFinished = "Dokončená"
        $0.recentStopped = "Zastavená"
        $0.recentLimit = "Narazila na limit"
        $0.recentLimitResetsFormat = "Limit sa obnoví: %@"
        $0.recentWorktreeGone = "Worktree odstránený"
        $0.recentRecreate = "Vytvoriť znova"
        $0.recentMainFolder = "Hlavný priečinok"
        $0.recentFolderGone = "Priečinok už neexistuje"
        $0.recentFailed = "Nepodarilo sa"
        $0.recentMore = "Viac"
        $0.recentAskPlaceholder = "Čo má urobiť ďalej?"
        $0.recentSetting = "Nedávne relácie"
        $0.recentSettingHelp = "Ukončené relácie pripravené na pokračovanie. Skrytie ani vymazanie relácie sa nikdy nedotkne vlastných súborov agenta."
        $0.recentDays = "Uchovávať"
        $0.recentDaysOne = "%d deň"
        $0.recentDaysFew = "%d dni"
        $0.recentDaysMany = "%d dní"
        $0.running = "Beží"
        $0.runningStop = "Zastaviť"
        $0.runningStopHold = "Podržaním ho zastavíte aj s tým, čo spustil"
        $0.runningStopFailed = "Nepodarilo sa zastaviť. Podržaním to skúsite znova."
        $0.runningOpenPortFormat = "Otvoriť %@ v prehliadači"
        $0.runningCountFormat = "Beží: %d"
        $0.endedMark = "Ukončená"
        $0.endedReply = "Jej agent skončil; čo nechal bežať, je nižšie."
        $0.runningGuess = "Nie je pod agentom: priradené podľa priečinka a času spustenia relácie. Zastavte ho tam, kde beží."
        $0.asksYou = "Má otázku"
        $0.shortSummary = "Krátke zhrnutie"
        $0.shortSummaryCaption = "Jedna veta ku každému dokončenému kroku: čo sa urobilo a čo od vás relácia potrebuje."
        $0.shortSummaryFound = "Keď je k dispozícii"
        $0.shortSummaryAsk = "Požiadať agenta"
        $0.shortSummaryAskCaption = "Každý prompt požiada agenta aj o to, aby odpoveď ukončil jedným riadkom pre Openbar. Spotrebuje to trochu tokenov a riadok vidno aj v termináli."
        $0.shortSummaryPreviewsFormat = "Najprv zapnite „%@“."
    }
}
