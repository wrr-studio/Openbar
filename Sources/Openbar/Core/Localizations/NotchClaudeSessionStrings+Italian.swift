// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let it = NotchClaudeSessionStrings(
        title: "Sessioni",
        summary: "Sessioni in corso di Claude Code e Codex, e cosa ciascuna richiede da te.",
        settingsDescription: "Legge lo stato che Claude Code e Codex conservano per ogni sessione in corso su questo Mac. Prompt e risposte non vengono letti finché non attivi le anteprime, e non lasciano mai il tuo Mac.",
        emptyTitle: "Nessuna sessione in corso",
        emptyDetail: "Avvia Claude Code o Codex in un terminale o in un editor e comparirà qui.",
        generating: "Al lavoro",
        runningTool: "In esecuzione",
        waitingPermission: "Chiede l’autorizzazione",
        waitingInput: "Ha bisogno di te",
        finished: "Fatto",
        idle: "Inattiva",
        limited: "Limite raggiunto",
        resumesFormat: "riprende %@",
        limitsSetting: "Mostra i limiti del piano",
        limitsSettingHint: "Mostra un limite di Claude, Codex o Grok nell’isola chiusa quando si avvicina e indica quando riprende una sessione fermata dal limite. Con la sezione Agenti IA disattivata, l’isola continua comunque a leggere i limiti per questo.",
        allow: "Consenti",
        alwaysAllow: "Sempre",
        alwaysOn: "Sempre: attivo",
        alwaysOnHelp: "⌘T. Consente ogni richiesta di questa attività di Codex man mano che arriva. Si disattiva quando l’attività finisce.",
        alwaysOffHelp: "Consente ogni richiesta di questa attività di Codex. Fai clic per disattivarlo.",
        cancelAlways: "Annulla",
        cancelAlwaysHelp: "Non consentire più in automatico le richieste di questa attività.",
        deny: "Nega",
        plan: "Piano da approvare",
        approvePlan: "Approva",
        keepPlanning: "Continua a pianificare",
        planAuto: "Modalità automatica",
        planAutoHelp: "Approva il piano e passa alla modalità automatica, in cui un modello revisore controlla cosa fa Claude invece di chiederlo a te.",
        planAcceptEdits: "Accetta modifiche",
        planAcceptEditsHelp: "Approva il piano e lascia che Claude modifichi i file senza chiedere.",
        planBypass: "Bypass",
        planBypassHelp: "Approva il piano e attiva bypass permissions, così Claude non chiede nulla.",
        planManual: "Manuale",
        planManualHelp: "Approva il piano e fai in modo che Claude chieda prima di ogni modifica.",
        answerInTerminal: "Rispondi a questa nel terminale.",
        question: "Claude chiede",
        questionCodex: "Codex chiede",
        pickAny: "Scegli tutte quelle pertinenti",
        ownAnswer: "Oppure scrivi la tua risposta…",
        sendAnswer: "Rispondi",
        skip: "Salta",
        questionHint: "La tua risposta va direttamente a Claude. Invio manda ciò che hai scritto e ⌘N salta la domanda.",
        questionHintCodex: "La tua risposta va direttamente a Codex. Invio manda ciò che hai scritto e ⌘N salta la domanda.",
        open: "Apri",
        enlarge: "Ingrandisci",
        leftRunningFormat: "%d in esecuzione",
        showDetails: "Mostra dettagli",
        hideDetails: "Nascondi dettagli",
        rename: "Rinomina",
        renamePlaceholder: "Dai un nome a questa sessione",
        conversation: "Conversazione",
        noMessages: "Ancora nessun messaggio.",
        answer: "Riepilogo",
        showAllFormat: "Mostra tutto (%d)",
        showLess: "Mostra meno",
        shrink: "Riduci",
        smallerText: "Testo più piccolo",
        largerText: "Testo più grande",
        sendShortcut: "⌘↩ invia",
        pasteImages: "⌘V o trascina qui per aggiungere immagini",
        removeImage: "Rimuovi immagine",
        imageFormat: "Immagine %d",
        imageUnavailable: "Immagine non disponibile",
        send: "Invia",
        replyPlaceholder: "Rispondi a Claude…",
        replyPlaceholderCodex: "Rispondi a Codex…",
        replyUnavailable: "Le risposte non raggiungono ancora questa sessione",
        replyUnavailableFormat: "Le risposte non sono ancora disponibili in %@",
        replyKittyRemote: "Attiva il controllo remoto in kitty.conf per rispondere",
        openInFormat: "Apri in %@",
        replyWhileWaiting: "Prima rispondi alla richiesta",
        replyWhileDialog: "Prima chiudi la finestra di dialogo nel terminale",
        tasksFormat: "%1$d di %2$d attività",
        subagents: "Sottoagenti",
        moreSubagentsFormat: "%d in più",
        recentTools: "Recenti",
        lastReply: "Ultima risposta",
        previewsOff: "Attiva le anteprime nelle Impostazioni per vedere cosa ha scritto Claude.",
        previewsOffCodex: "Attiva le anteprime nelle Impostazioni per vedere cosa ha scritto Codex.",
        permissionNotice: "Chiede l’autorizzazione",
        inputNotice: "Ti aspetta",
        finishedNotice: "Fatto",
        finishedAfterFormat: "Fatto in %@",
        liveActivity: "Mostra le sessioni accanto alla fotocamera",
        autoExpand: "Apri l’isola quando una sessione ha bisogno di te",
        autoExpandHint: "Non sostituisce una pagina che hai già aperto.",
        waitingSound: "Suono quando una sessione aspetta",
        waitingSoundHint: "Riproduce un breve suono quando una sessione chiede un’autorizzazione, fa una domanda o aspetta che tu approvi un piano. Resta in silenzio quando un turno finisce e basta, quando l’isola mostra già la sessione e quando la scheda del terminale della sessione è in primo piano.",
        waitingSoundChoice: "Suono",
        playSound: "Riproduci",
        contentPreview: "Mostra anteprime",
        contentPreviewHint: "Mostra titoli, comandi, nomi di file e la conversazione. Restano in memoria e vengono cancellati quando disattivi questa opzione.",
        hooksTitle: "Hook di Claude Code",
        hooksHint: "Gli hook permettono all’isola di mostrare quale strumento è in esecuzione e di rispondere alle richieste di autorizzazione e alle domande di Claude. Vengono aggiunti al settings.json di ogni account Claude qui sotto, accanto ai tuoi hook, dopo averne fatto un backup. Se l’app non è aperta, Claude Code chiede nel terminale come al solito.",
        hooksInstalled: "Installato",
        hooksMissing: "Non installato",
        installHooks: "Installa hook",
        removeHooks: "Rimuovi hook",
        hooksFailedFormat: "Impossibile modificare le impostazioni: %@",
        shortcutsHint: "⌘Y consente e ⌘N nega, anche quando un’altra app è in primo piano.",
        shortcutsHintAlways: "⌘Y consente, ⌘T sceglie Sempre e ⌘N nega, anche quando un’altra app è in primo piano.",
        shortcutsHintPlanFormat: "⌘Y approva con %@ e ⌘N continua a pianificare, anche quando un’altra app è in primo piano.",
        commandCut: "Troppo lungo per mostrarlo qui. Apri il comando intero prima di consentirlo.",
        commandControls: "Contiene caratteri invisibili. Apri il comando intero per vederli prima di consentirlo.",
        commandIncomplete: "L’agente non ha inviato il comando intero, quindi non si può consentire da qui. Negalo o rispondi nell’agente.",
        commandTooLarge: "Troppo grande da aprire qui, quindi non si può consentire da qui. Negalo o rispondi nell’agente.",
        commandOpen: "Il comando intero. I caratteri invisibili appaiono come ⟦U+XXXX⟧.",
        showCommand: "Mostra tutto",
        hideCommand: "Nascondi",
        openingCommand: "Apertura…",
        commandOpenFailed: "Impossibile aprire il comando. Consenti resta disattivato.",
        shortcutsHintInspect: "⌘N nega. Consenti funziona dai pulsanti quando il comando intero è aperto.",
        shortcutsHintDenyOnly: "⌘N nega, anche quando un’altra app è in primo piano.",
        sendFailed: "Impossibile raggiungere quel terminale",
        sendWhileWaiting: "Ora aspetta una risposta a una richiesta. Prima rispondi a quella.",
        sendTypedAsked: "Ha iniziato a chiedere qualcosa prima. Le tue parole sono nel suo prompt, non inviate.",
        sendTypedNotSent: "Le tue parole sono nel suo prompt, ma non è stato possibile premere Invio.",
        bridgeTitle: "Estensione per editor",
        bridgeHint: "Le risposte alle sessioni nel terminale di VS Code, Cursor, Windsurf o Antigravity passano da una piccola estensione inclusa in questa app. Mostra un terminale o ci scrive solo quando lo chiedi tu.",
        codexHint: "Niente da installare. L’isola comunica con l’app server che Codex esegue mentre è aperto, quindi approvazioni e risposte vanno direttamente a Codex, senza passare dal terminale.",
        codexConnected: "Connesso",
        codexNotRunning: "Si avvia con Codex",
        codexNotFound: "Non trovato su questo Mac",
        installBridge: "Installa estensione",
        updateBridge: "Aggiorna estensione",
        settingsUnreadable: "Impossibile leggere settings.json, quindi non è stato toccato",
        settingsBusy: "Claude Code continuava a modificare settings.json",
        settingsNoBackup: "Impossibile conservare una copia di settings.json, quindi non è stato toccato",
        bridgeMissing: "L’estensione manca nell’app",
        editorMissingFormat: "%@ non è installato",
        bridgePackageFailed: "Impossibile creare il pacchetto dell’estensione",
        bridgeRefusedFormat: "%@ ha rifiutato l’estensione",
        bridgeNoEditors: "Nessun VS Code, Cursor, Windsurf o Antigravity su questo Mac",
        openFailed: "Impossibile trovare quella finestra",
        backgroundMark: "In background",
        backgroundHelp: "Gira in background, senza terminale. Apri ne collega uno.",
        backgroundStopped: "Interrotta",
        backgroundFailed: "Non riuscita",
        backgroundNeedsReply: "Attende una risposta",
        logs: "Log",
        logsTitle: "Output recente",
        logsEmpty: "Ancora nessun output",
        logsGone: "Una sessione interrotta non conserva l’output. Aprila per riprenderla.",
        stopSession: "Ferma",
        stopConfirm: "Fermare questa sessione? La conversazione viene conservata e Apri la riprende.",
        removeSession: "Rimuovi",
        removeConfirm: "Rimuovere definitivamente questa sessione? Claude Code la elimina, insieme al suo worktree quando è sicuro farlo.",
        keepSession: "Mantieni",
        replyEnded: "Apri questa sessione per continuarla",
        commandFailed: "Claude Code non è riuscito a farlo",
        newSession: "Nuova sessione",
        chooseFolder: "Cartella",
        browseFolder: "Sfoglia…",
        noRecentFolders: "Ancora nessun progetto recente",
        firstPrompt: "Primo prompt (facoltativo)",
        firstPromptRequired: "Primo prompt",
        runInBackground: "In background",
        runInTerminal: "Terminale",
        backgroundOffHelp: "Agent View è disattivato in Claude Code, quindi le sessioni possono partire solo in un terminale.",
        startSession: "Avvia",
        folderNotTrusted: "Claude Code non considera ancora attendibile questa cartella. Avvialo una volta in un terminale e rispondi sì.",
        folderInUse: "%@ sta usando questa cartella, quindi questa sessione avrà una sua copia.",
        folderInUseHelp: "La copia è un worktree git, così i due agenti non si modificano i file a vicenda. Le modifiche non committate restano nella cartella.",
        ownCopy: "Copia propria",
        folderShared: "Questa sessione condivide la cartella con %@.",
        shareFolder: "Condividi la cartella",
        separateFolder: "Usa una copia",
        worktreeFailed: "Impossibile creare un worktree",
        worktreeMark: "Worktree",
        openWorktree: "Apri cartella",
        copyBranch: "Copia branch",
        branchCopied: "Copiato",
        removeWorktree: "Rimuovi worktree",
        removeWorktreeConfirm: "Rimuovere questo worktree? Il suo branch resta, con tutti i commit che contiene.",
        worktreeUnsaved: "Questo worktree ha modifiche non salvate. Rimuoverlo comunque?",
        removeAnyway: "Rimuovi comunque",
        agentPicker: "Agente",
        modelPicker: "Modello",
        defaultModel: "Predefinito",
        effortPicker: "Impegno",
        defaultEffort: "Predefinito",
        backgroundNeedsPrompt: "In background, una sessione ha bisogno di un primo prompt.",
        codexNotStarted: "Il server in background di Codex non si è avviato. Prova con Terminale.",
        codexFailed: "Codex non è riuscito ad avviare la sessione",
        background: "In background",
        buddies: "Un compagno per ogni sessione",
        buddiesHint: "Ogni sessione e ogni sottoagente ha il suo compagno, vestito a caso: Clawd per Claude Code, un piccolo robot per Codex. Fai clic su uno di loro nella pagina della sua sessione per cambiargli vestito.",
        wardrobe: "Guardaroba",
        dressUp: "Cambia vestito",
        dressUpFormat: "Cambia il vestito di %@",
        surpriseMe: "Sorprendimi",
        ownOutfit: "Torna al vestito originale",
        goToSession: "Vai alla sessione",
        shellTitle: "Guscio",
        hatTitle: "Cappello",
        eyewearTitle: "Occhiali e maschere",
        extrasTitle: "Extra",
        nothing: "Niente",
        shells: [
            .amber: "Ambra",
            .clay: "Argilla",
            .coral: "Corallo",
            .iris: "Iris",
            .midnight: "Mezzanotte",
            .mint: "Menta",
            .moss: "Muschio",
            .orchid: "Orchidea",
            .rose: "Rosa",
            .sky: "Cielo",
            .teal: "Verde petrolio",
        ],
        hats: [
            .beanie: "Berretto di lana",
            .beret: "Basco",
            .bowEars: "Orecchie da topo con fiocco",
            .cap: "Cappellino",
            .chef: "Cappello da cuoco",
            .crown: "Corona",
            .doomHood: "Cappuccio del Dottor Destino",
            .lokiHorns: "Corna di Loki",
            .mouseEars: "Orecchie da topo",
            .party: "Cappello da festa",
            .propeller: "Cappello con elica",
            .sorcererHat: "Cappello da stregone",
            .santaHat: "Cappello di Babbo Natale",
            .pirateHat: "Cappello da pirata",
            .cowboyHat: "Cappello da cowboy",
            .graduationCap: "Tocco di laurea",
            .halo: "Aureola",
            .bunnyEars: "Orecchie da coniglio",
            .elfHat: "Cappello da elfo",
            .antlers: "Corna di renna",
            .earmuffs: "Paraorecchie",
            .treeHat: "Albero di Natale",
            .snowPile: "Mucchio di neve",
            .thorHelmet: "Elmo di Thor",
            .topHat: "Cilindro",
            .wonderTiara: "Diadema di Wonder Woman",
        ],
        eyewears: [
            .anaglyph: "Occhiali 3D",
            .batmanMask: "Maschera di Batman",
            .blackPantherMask: "Maschera di Black Panther",
            .captainMask: "Maschera di Capitan America",
            .daredevilMask: "Maschera di Daredevil",
            .deadpoolMask: "Maschera di Deadpool",
            .doomMask: "Maschera del Dottor Destino",
            .flashMask: "Maschera di Flash",
            .glasses: "Occhiali",
            .greenLanternMask: "Maschera di Lanterna Verde",
            .ironManMask: "Maschera di Iron Man",
            .monocle: "Monocolo",
            .robinMask: "Maschera di Robin",
            .heartGlasses: "Occhiali a cuore",
            .catEyeGlasses: "Occhiali cat-eye",
            .pixelShades: "Occhiali da sole pixel",
            .skiGoggles: "Maschera da sci",
            .eyePatch: "Benda sull’occhio",
            .redNose: "Naso rosso",
            .whiteBeard: "Barba bianca",
            .round: "Occhiali tondi",
            .shades: "Occhiali da sole",
            .spiderManMask: "Maschera di Spider-Man",
            .starLordMask: "Maschera di Star-Lord",
            .venomMask: "Maschera di Venom",
            .wolverineMask: "Maschera di Wolverine",
        ],
        extras: [
            .aquamanTrident: "Tridente di Aquaman",
            .batarang: "Batarang di Batman",
            .batmanCape: "Mantello di Batman",
            .bow: "Fiocco",
            .bowTie: "Papillon",
            .captainShield: "Scudo di Capitan America",
            .coffee: "Caffè",
            .doomCape: "Mantello del Dottor Destino",
            .fairyWand: "Bacchetta da fata",
            .flashEmblem: "Fulmine di Flash",
            .flower: "Fiore",
            .hawkeyeBow: "Arco di Occhio di Falco",
            .headphones: "Cuffie",
            .ironReactor: "Reattore ad arco di Iron Man",
            .lanternEmblem: "Emblema di Lanterna Verde",
            .lanternRing: "Anello di Lanterna Verde",
            .magicLamp: "Lampada magica",
            .balloon: "Palloncino",
            .iceCream: "Gelato",
            .candyCane: "Bastoncino di zucchero",
            .lollipop: "Lecca-lecca",
            .giftBox: "Regalo",
            .pizza: "Trancio di pizza",
            .stringLights: "Filo di lucine",
            .cocoa: "Cioccolata calda",
            .snowball: "Palla di neve",
            .sparkler: "Stellina scintillante",
            .mjolnir: "Thor / Mjolnir",
            .scarf: "Sciarpa",
            .strangeCape: "Mantello di Doctor Strange",
            .strangeSpell: "Incantesimo di Doctor Strange",
            .supermanCape: "Mantello di Superman",
            .supermanEmblem: "Emblema di Superman",
            .thorCape: "Mantello di Thor",
            .webShooter: "Ragnatela di Spider-Man",
            .wolverineClaws: "Artigli di Wolverine",
        ]
    ).with {
        $0.language = .it
        $0.progressStyle = "Avanzamento attività"
        $0.progressStyleHint = "Come appare l’elenco delle attività di una sessione nella sua riga."
        $0.progressRing = "Anello"
        $0.progressDots = "Punti"
        $0.progressBar = "Barra"
        $0.awayCard = "Mentre eri via"
        $0.awayCardHint = "Al ritorno dalla schermata di blocco o da una pausa, una scheda mostra cosa hanno fatto le tue sessioni."
        $0.awayMinutes = "Pausa dopo"
        $0.autoExpandOpeningHint = "Se è disattivato, le sessioni mostrano solo un avviso, compresa la scheda “Mentre eri via”. L’isola si apre quando ci fai clic."
        $0.contextUse = "Mostra l’uso del contesto"
        $0.contextUseHint = "Un piccolo anello su ogni sessione mostra quanto è piena la sua conversazione, e diventa ambra e poi rosso prima che l’agente la compatti."
        $0.contextLabel = "Contesto"
        $0.contextFullFormat = "Contesto pieno al %d%%"
        $0.contextSoonFormat = "%@ compatterà presto questa conversazione"
        $0.compactedAtFormat = "Compattata alle %@"
        $0.teamTitle = "Team"
        $0.teamTasksTitle = "Attività"
        $0.teamWorking = "Al lavoro"
        $0.teamIdle = "Inattivo"
        $0.teamWaiting = "Ha bisogno di te"
        $0.teamFailed = "Non riuscito"
        $0.teamShutDown = "Terminato"
        $0.teamTasksFormat = "Team · %1$d di %2$d attività"
        $0.teamMembersOne = "Team · %d compagno"
        $0.teamMembersFew = "Team · %d compagni"
        $0.teamMembersMany = "Team · %d compagni"
        $0.teamAsksFormat = "Chiede di usare %@"
        $0.teamFailedDetail = "Fermato da un errore"
        $0.teamShutDownDetail = "Ha lasciato il team"
        $0.teamFree = "In attesa di un’attività"
        $0.teamBusy = "Occupato"
        $0.teamAskerAfter = " chiede"
        $0.teamWantsToRunFormat = "%1$@ vuole eseguire %2$@"
        $0.teamAnswerInLead = "Rispondi nel terminale del leader."
        $0.teamReplyLeadOnly = "Per raggiungere un compagno dentro il leader, rispondi al leader."
        $0.teamReplyToFormat = "Rispondi a %@…"
        $0.teamOpenPaneFormat = "Apri il riquadro di %@"
        $0.teamReplyFailed = "Impossibile raggiungere il suo riquadro"
        $0.teamUnowned = "Ancora nessuno"
        $0.teamSend = "Invia"
        $0.hooksTeamEvents = "Ascolta anche i team di agenti: TeammateIdle, TaskCreated e TaskCompleted. Openbar li lascia passare tutti."
        $0.stop = "Ferma"
        $0.stopHold = "Tieni premuto per fermare questo turno"
        $0.stoppedByYou = "Fermata da te"
        $0.compact = "Compatta"
        $0.compactInstructions = "Cosa tenere nel riepilogo (facoltativo)"
        $0.stopFailed = "Impossibile raggiungerla. Fallo nel suo terminale."
        $0.stopInTerminal = "Fermala nel suo terminale"
        $0.quietMenu = "Silenzia o nascondi"
        $0.quietMute = "Silenzia"
        $0.quietUnmute = "Riattiva"
        $0.quietHide = "Nascondi"
        $0.quietUnhide = "Mostra di nuovo"
        $0.quietMuteFolder = "Silenzia questa cartella"
        $0.quietUnmuteFolder = "Riattiva questa cartella"
        $0.quietHideFolder = "Nascondi questa cartella"
        $0.quietUnhideFolder = "Non nascondere più questa cartella"
        $0.quietMuted = "Silenziata"
        $0.quietMutedByFolder = "Silenziata con la sua cartella"
        $0.quietHidden = "Nascosta"
        $0.quietShowHidden = "Mostra"
        $0.quietHideAgain = "Nascondi di nuovo"
        $0.quietHiddenCountFormat = "Nascoste: %d"
        $0.noticeFromFormat = "Avviso da %@"
        $0.questionFromFormat = "Domanda da %@"
        $0.noticeNow = "ora"
        $0.noticeDismiss = "Ignora"
        $0.noticeYes = "Sì"
        $0.noticeNo = "No"
        $0.noticeLeftFormat = "%@ rimanenti"
        $0.cliTitle = "Strumento da riga di comando"
        $0.cliCaption = "Script e agenti possono pubblicare avvisi e fare domande qui con openbar notify, openbar ask e openbar mcp."
        $0.cliInstall = "Installa"
        $0.cliUninstall = "Disinstalla"
        $0.cliNotInstalled = "Non installato"
        $0.cliInstalledFormat = "Installato in %@"
        $0.cliOccupiedFormat = "In %@ c’è già qualcos’altro"
        $0.cliCancelled = "Annullato"
        $0.cliFailedFormat = "Impossibile completare: %@"
        $0.cliMissing = "Questa copia di Openbar non include lo strumento da riga di comando."
        $0.cliDocs = "Come funziona"
        $0.quietFolders = "Cartelle silenziate e nascoste"
        $0.quietFoldersCaption = "Una cartella include le sue sottocartelle e i worktree git. Le sessioni silenziate restano nell’elenco senza suoni, isola o promemoria. Quelle nascoste escono dall’elenco e le loro richieste di autorizzazione vanno al terminale."
        $0.quietFoldersEmpty = "Ancora nessuna cartella. Usa Silenzia questa cartella nel menu di una sessione, oppure aggiungine una qui sotto."
        $0.quietAddFolder = "Aggiungi cartella…"
        $0.quietRemove = "Rimuovi cartella"
        $0.quietHours = "Ore di silenzio"
        $0.quietHoursCaption = "Nessun suono e l’isola non si apre da sola. Le sessioni continuano ad aggiornarsi nell’elenco e i promemoria aspettano."
        $0.quietFrom = "Dalle"
        $0.quietTo = "Alle"
        $0.quietDays = "Giorni"
        $0.quietAsksThrough = "Lascia passare le richieste di autorizzazione"
        $0.quietAsksThroughCaption = "Un agente bloccato in attesa di te apre comunque l’isola. I turni finiti e le domande restano in silenzio."
        $0.quietFocus = "Anche quando Full immersion è attiva"
        $0.quietFocusCaption = "Usa lo stesso rilevamento dei promemoria. Senza Accessibilità, conta solo l’orario."
        $0.detachedAttach = "Collega"
        $0.detachedMark = "scollegata"
        $0.detachedHelpFormat = "Nessun terminale mostra questa sessione di %@. Collega la apre in una nuova finestra."
        $0.attachFailed = "Impossibile aprire un terminale"
        $0.inMultiplexerFormat = "In un riquadro di %@"
        $0.awayWaiting = "ti aspetta"
        $0.awayError = "si è fermata per un errore"
        $0.awayLimited = "ha raggiunto un limite"
        $0.awayFinished = "ha finito"
        $0.awayWorking = "sta ancora lavorando"
        $0.awayClose = "Chiudi"
        $0.minutesFormat = "%d min"
        $0.hoursMinutesFormat = "%1$d h %2$d min"
        $0.awayFilesFormat = "File modificati: %d"
        $0.handoff = "Consegne"
        $0.handoffWholeSession = "Tutta la sessione"
        $0.handoffNothingChecked = "Nessuna verifica"
        $0.handoffTurnChanges = "Modifiche di questo turno"
        $0.handoffBack = "Indietro"
        $0.handoffOpenTask = "Un’attività ancora da fare"
        $0.handoffPassed = "senza errori"
        $0.handoffFailed = "con errori"
        $0.handoffUnknown = "con esito sconosciuto"
        $0.handoffRunning = "in corso"
        $0.handoffFilesOne = "%d file"
        $0.handoffFilesFew = "%d file"
        $0.handoffFilesMany = "%d file"
        $0.handoffOpenFormat = "%d da fare"
        $0.checkTests = "Test"
        $0.checkBuild = "Build"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Controllo tipi"
        $0.checkFormat = "Formattazione"
        $0.handoffCheckFailedFormat = "%@ con errori"
        $0.groupSessions = "Raggruppa sessioni"
        $0.groupNone = "Un solo elenco"
        $0.groupByProject = "Per progetto"
        $0.groupByAgent = "Per agente"
        $0.groupingSetting = "Raggruppa l’elenco"
        $0.groupingSettingHint = "Le sessioni dello stesso progetto, o dello stesso agente, stanno insieme sotto un’intestazione che puoi comprimere."
        $0.groupFolded = "Compresso"
        $0.groupOpen = "Espanso"
        $0.groupOpenHint = "Mostra le sue sessioni."
        $0.groupFoldHint = "Nasconde le sue sessioni."
        $0.groupCountFormat = "Sessioni: %d"
        $0.groupWaitingFormat = "In attesa di te: %d"
        $0.remindersSetting = "Ricordamelo"
        $0.remindersSettingHint = "Quando una sessione aspetta e nessuno reagisce, l’isola si riapre su di essa e riproduce il suo suono. Non mentre la scheda del suo terminale è in primo piano o lo schermo è bloccato."
        $0.remindPermission = "Autorizzazione senza risposta"
        $0.remindQuestion = "Domanda senza risposta"
        $0.remindFinished = "Turno finito che nessuno ha guardato"
        $0.remindAfter = "Ricorda dopo"
        $0.remindEvery = "Ricorda di nuovo"
        $0.remindOnce = "Una volta"
        $0.remindEveryFormat = "Ogni %d min"
        $0.remindDuringFocus = "Anche durante Full immersion"
        $0.remindDuringFocusHint = "Ricorda anche mentre è attiva Full immersion o Non disturbare. Altrimenti il promemoria aspetta che finisca."
        $0.reminderStill = "Ancora in attesa"
        $0.reminderTitleFormat = "Sessioni in attesa: %d"
        $0.placementSetting = "Mostra le sessioni in"
        $0.placementSettingHint = "Le sessioni compaiono nell’isola, in un pannello sotto la loro icona nella barra dei menu, o in entrambi. La barra dei menu funziona anche con l’isola disattivata."
        $0.placementIsland = "Isola"
        $0.placementMenuBar = "Barra dei menu"
        $0.placementBoth = "Entrambe"
        $0.menuBarOpens = "Apri il pannello quando una sessione ha bisogno di te"
        $0.menuBarOpensHint = "Solo quando sei sulla scrivania o in Openbar, come fa l’isola. Altrimenti l’icona pulsa e la richiesta aspetta."
        $0.menuBarItemName = "Sessioni di Openbar"
        $0.menuBarWaitingNone = "Niente ti aspetta"
        $0.menuBarWaitingOne = "%d sessione ti aspetta"
        $0.menuBarWaitingFew = "%d sessioni ti aspettano"
        $0.menuBarWaitingMany = "%d sessioni ti aspettano"
        $0.menuBarOpenSessions = "Apri Sessioni"
        $0.menuBarOpenAsk = "Apri"
        $0.menuBarSettings = "Impostazioni Sessioni…"
        $0.menuBarAsksAction = "Mostra le richieste in attesa"
        $0.menuBarAnnouncementFormat = "%@ ha bisogno di te"
        $0.queueTitleFormat = "In attesa: %d"
        $0.allowAll = "Consenti tutto"
        $0.allowAllHelp = "Consente le richieste che sembrano sicure. Le altre restano qui per te."
        $0.batchApprovals = "Approvazioni in blocco recenti"
        $0.batchApprovalsHint = "Ogni richiesta che Consenti tutto ha lasciato passare nella coda, dalla più recente, con il comando intero o i percorsi dei file. Le richieste che hai consentito una per una non sono elencate. Le ultime 500 restano su questo Mac."
        $0.batchApprovalsEmpty = "Ancora nulla è passato da Consenti tutto."
        $0.batchApprovalsClear = "Cancella"
        $0.batchApprovalsCountFormat = "Consentite: %d"
        $0.queueHeldBackFormat = "Restano a te: %d"
        $0.queueReview = "Rivedi"
        $0.queueOpenHelp = "Apri questa richiesta nella pagina della sua sessione"
        $0.riskUnassessed = "Non ancora controllato"
        $0.riskRule = "Le tue impostazioni chiedono prima"
        $0.riskDeletes = "Elimina file"
        $0.riskOutside = "Fuori dal progetto"
        $0.riskNetwork = "Usa la rete"
        $0.riskSystem = "Modifica il sistema"
        $0.riskRunsCode = "Esegue codice che compila"
        $0.riskUnfamiliar = "Strumento sconosciuto"
        $0.autoMark = "auto"
        $0.autoMarkHelpCodex = "Qui Codex gira con le approvazioni disattivate. L’isola lascia passare le sue richieste di autorizzazione e ti porta comunque le sue domande."
        $0.autoMarkHelpClaude = "Qui Claude Code gira con bypass permissions. L’isola lascia passare le sue richieste di autorizzazione e ti porta comunque le sue domande."
        $0.letThroughTitle = "Lasciate passare"
        $0.letThroughAlways = "Procedi sempre"
        $0.moreLetThroughFormat = "%d in più"
        $0.rulesTitle = "Regole"
        $0.rulesCaption = "Consenti, chiedi o nega ciò che un agente chiede, prima che compaia una scheda. Nega prevale su Consenti, e un comando concatenato o reindirizzato non corrisponde mai a Consenti. Le regole restano in Openbar e non cambiano le impostazioni di nessun agente."
        $0.rulesEmpty = "Ancora nessuna regola."
        $0.ruleNew = "Nuova regola"
        $0.ruleAdd = "Aggiungi regola"
        $0.ruleRemove = "Rimuovi regola"
        $0.ruleFolder = "Cartella"
        $0.ruleAgents = "Agenti"
        $0.ruleAllProjects = "Tutti i progetti"
        $0.ruleAllAgents = "Tutti gli agenti"
        $0.ruleOutside = "Solo fuori dal progetto"
        $0.ruleRefused = "Solo parole semplici: niente ; | & > < $, virgolette o parentesi."
        $0.ruleActionLabel = "Azione"
        $0.ruleWhat = "Corrisponde a"
        $0.makeRule = "Crea una regola…"
        $0.byRuleTitle = "Per regola"
        $0.ruleAllow = "Consenti"
        $0.ruleAsk = "Chiedi"
        $0.ruleDeny = "Nega"
        $0.ruleCommand = "Comando"
        $0.ruleEdit = "Modifica di file"
        $0.ruleTool = "Strumento"
        $0.rulePatternCommand = "Prime parole, come npm test"
        $0.rulePatternEdit = "File o cartella, come src o *.env"
        $0.rulePatternTool = "Nome dello strumento, come WebFetch"
        $0.allowedByRuleFormat = "Consentito da una regola: %@"
        $0.deniedByRuleFormat = "Negato da una regola: %@"
        $0.continueAtFormat = "Continua alle %@"
        $0.continueTitle = "Continua dopo il limite"
        $0.continueSwitch = "Continua da sola"
        $0.continueInFormat = "Continua tra %@"
        $0.continueSending = "Continuazione…"
        $0.continuedFormat = "Continuata alle %@."
        $0.continuedLateFormat = "Continuata in ritardo, alle %@: il computer era in stop al ripristino."
        $0.continueGaveUp = "Ha raggiunto di nuovo il limite subito, quindi Openbar ha smesso di provare."
        $0.continueFailed = "Openbar non è riuscito a scrivere nella sessione."
        $0.continueAfterLimitSetting = "Continua quando il limite si ripristina"
        $0.continueAfterLimitCaption = "Quando una sessione si ferma al limite del piano, Openbar vi scrive una risposta un minuto dopo il ripristino."
        $0.continueAfterLimitOff = "Disattivato"
        $0.continueAfterLimitAsk = "Chiedi per ogni sessione"
        $0.continueAfterLimitAlways = "Sempre"
        $0.continueAfterLimitText = "Risposta"
        $0.continueAfterLimitTextCaption = "Ciò che Openbar scrive nella sessione."
        $0.laterStartNow = "Avvia ora"
        $0.laterStartAt = "Avvia alle…"
        $0.laterToday = "Oggi"
        $0.laterTomorrow = "Domani"
        $0.laterLimitReset = "Quando si azzera il mio limite"
        $0.laterHour = "Ora"
        $0.laterMinute = "Minuto"
        $0.laterScheduleFormat = "Avvia alle %@"
        $0.laterCancel = "Annulla"
        $0.laterPast = "Quell’ora è già passata."
        $0.laterFull = "Openbar non può tenere altre sessioni pianificate."
        $0.scheduledTitle = "Pianificate"
        $0.scheduledInFormat = "tra %@"
        $0.scheduledAtResetFormat = "All’azzeramento del limite, %@"
        $0.scheduledMissedFormat = "Persa alle %@"
        $0.scheduledMissedHelp = "Openbar era chiuso o il computer in stop a quell’ora."
        $0.scheduledFailedFormat = "Non avviata: %@"
        $0.scheduledStarting = "Avvio…"
        $0.scheduledNoPrompt = "Nessun primo prompt"
        $0.scheduledEdit = "Modifica"
        $0.scheduledSkip = "Salta"
        $0.scheduledSave = "Salva"
        $0.scheduledCountFormat = "%@ pianificate"
        $0.worktreeCopyFiles = "File copiati"
        $0.worktreeCopyFilesHelp = "Ogni nuovo worktree di questo repository riceve una copia di questi file ignorati."
        $0.worktreeCopyFilesNone = "I file ignorati come .env restano fuori dal worktree se non li aggiungi."
        $0.worktreeCopyFilesNoMatch = "Nessun file ignorato corrisponde a questi pattern."
        $0.worktreeCopyShared = "Da .worktreeinclude nel repository"
        $0.worktreeCopyAdd = "Aggiungi un file o un pattern"
        $0.worktreeCopyRemoveFormat = "Non copiare più %@"
        $0.worktreeCopyRefused = "Usa un percorso o un pattern all’interno del repository."
        $0.worktreeSetupCommand = "Comando di preparazione"
        $0.worktreeSetupCommandHelp = "Viene eseguito in ogni nuovo worktree prima che parta l’agente."
        $0.worktreeSetupFromFormat = "Suggerito da %@"
        $0.worktreeSetupClaudeHook = "Qui un hook WorktreeCreate crea i worktree di Claude Code, quindi queste impostazioni non valgono."
        $0.worktreeSettingUpTitle = "Preparazione"
        $0.worktreeSettingUpFormat = "Preparazione: %@"
        $0.worktreeSetupFailedCodeFormat = "Preparazione non riuscita, codice %@"
        $0.worktreeSetupFailed = "Preparazione interrotta"
        $0.worktreeSetupNotRun = "Impossibile avviare il comando di preparazione"
        $0.worktreeSetupInterrupted = "Openbar è stato chiuso durante la preparazione"
        $0.worktreeSetupCopyFailed = "Alcuni file non sono stati copiati"
        $0.worktreeSetupStartAnyway = "Avvia comunque"
        $0.worktreeSetupTryAgain = "Riprova"
        $0.worktreeSetupCopiedFormat = "Copiati: %@"
        $0.worktreeSetupMissedFormat = "Non copiati: %@"
        $0.worktreeSetupOutput = "Output della preparazione"
        $0.sendWhenDone = "Invia quando ha finito"
        $0.queuedTitle = "Parte quando ha finito"
        $0.queuedSending = "Invio…"
        $0.queuedRemove = "Rimuovi"
        $0.unsentTitle = "Prompt non inviati"
        $0.unsentEnded = "La sua sessione è finita prima dell’invio."
        $0.unsentFailed = "Openbar non è riuscito a inviarlo."
        $0.unsentCopy = "Copia"
        $0.unsentCopied = "Copiato"
        $0.autoModeSetting = "Lascia girare senza l’isola le sessioni in modalità automatica"
        $0.autoModeSettingHint = "Una sessione avviata nella modalità senza richieste del suo agente non aspetta mai l’isola: Claude Code con bypass permissions, Codex con le approvazioni disattivate (yolo), Grok CLI in always-approve. Le sue richieste procedono subito e vengono elencate nella sua pagina. Le domande arrivano comunque a te."
        $0.alwaysProceedSetting = "Procedi sempre"
        $0.alwaysProceedSettingHint = "L’isola consente ogni richiesta di autorizzazione degli agenti che scegli, in qualsiasi modalità, senza chiedere. Le domande arrivano comunque a te."
        $0.alwaysProceedConfirmTitleFormat = "Procedere sempre per %@?"
        $0.alwaysProceedConfirmMessageFormat = "L’isola consentirà ogni comando e ogni modifica ai file che %@ chiede, in ogni sessione e modalità, senza mostrarteli prima. Questo include eliminare file e accedere alla rete. Le domande arrivano comunque a te, e ogni richiesta consentita viene elencata nella pagina della sessione."
        $0.alwaysProceedConfirm = "Procedi sempre"
        $0.cancel = "Annulla"
        $0.alwaysProceedOnWarning = "Attivo: le richieste di questo agente vengono consentite senza chiedere."
        $0.waitingMinutesFormat = "in attesa da %d min"
        $0.waitingHoursMinutesFormat = "in attesa da %1$d h %2$d min"
        $0.diffNewFile = "Nuovo file"
        $0.diffDeletedFile = "Elimina il file"
        $0.diffReplacesFile = "Sostituisce l’intero file"
        $0.diffNewCell = "Nuova cella"
        $0.diffDeletedCell = "Elimina la cella"
        $0.diffEveryMatch = "Ogni occorrenza"
        $0.diffCellFormat = "Cella %@"
        $0.diffPlacesFormat = "Punti: %d"
        $0.diffMovesToFormat = "Spostato in %@"
        $0.diffMoreLinesOne = "… %d altra riga"
        $0.diffMoreLinesFew = "… altre %d righe"
        $0.diffMoreLinesMany = "… altre %d righe"
        $0.diffHiddenLinesOne = "%d riga invariata"
        $0.diffHiddenLinesFew = "%d righe invariate"
        $0.diffHiddenLinesMany = "%d righe invariate"
        $0.diffShowLine = "Mostra la riga"
        $0.diffShowAllOne = "Mostra %d riga"
        $0.diffShowAllFew = "Mostra tutte le %d righe"
        $0.diffShowAllMany = "Mostra tutte le %d righe"
        $0.diffShowBelowFormat = "Mostra altre %d righe sotto"
        $0.diffShowAboveFormat = "Mostra altre %d righe sopra"
        $0.diffCountsFormat = "Righe aggiunte: %1$d, rimosse: %2$d"
        $0.diffAdded = "Aggiunta"
        $0.diffRemoved = "Rimossa"
        $0.diffUnchanged = "Invariata"
        $0.diffLineFormat = "%1$@, riga %2$d"
        $0.answerInAgentFormat = "Rispondi a questa in %@."
        $0.onlyAgentAnswersFormat = "A questa può rispondere solo %@."
        $0.originHelpCowork = "Una sessione Cowork in Claude Desktop"
        $0.originHelpDesktop = "Una sessione nella scheda Code di Claude Desktop"
        $0.claudeDesktopCodeTab = "Sessioni della scheda Code"
        $0.claudeDesktopCodeTabHint = "Sessioni della scheda Code di Claude Desktop, con l’etichetta Desktop. Arrivano tramite gli hook di Claude Code, quindi puoi rispondere alle autorizzazioni nell’isola."
        $0.claudeDesktopCowork = "Leggi le sessioni Cowork"
        $0.claudeDesktopCoworkHint = "Legge, senza modificarli, i file di sessione che Claude Desktop conserva per Cowork, per elencare le sessioni attive negli ultimi minuti. Cowork chiede e riceve risposte solo in Claude Desktop."
        $0.replyInAgentFormat = "Rispondi in %@"
        $0.agentHooksOutdated = "Serve un aggiornamento"
        $0.tryAgain = "Riprova"
        $0.agentOff = "Disattivato"
        $0.agentTurningOff = "Disattivazione…"
        $0.agentConnected = "Connesso"
        $0.agentConnectedNotFound = "Connesso, non trovato su questo Mac"
        $0.agentUpdating = "Aggiornamento…"
        $0.agentConnecting = "Connessione…"
        $0.opensInTerminalFormat = "%@ si apre in un terminale, con il tuo primo prompt."
        $0.agentHooksUnreadable = "Impossibile leggere le sue impostazioni"
        $0.agentsTitle = "Altri agenti"
        $0.agentsHint = "Ogni agente installato su questo Mac viene collegato per conto suo: l’isola aggiunge i suoi hook o il suo plugin accanto ai tuoi, dopo un backup. Disattivare un agente rimuove solo ciò che l’isola ha aggiunto."
        $0.agentHintGemini = "Hook in ~/.gemini/settings.json, accanto ai tuoi. Le sessioni mostrano cosa è in esecuzione e quando Gemini CLI ti aspetta. Consenti, Sempre e Nega premono i tasti della sua richiesta dove il suo terminale li accetta (Gemini CLI 0.66 o successivo); altrove rispondi in Gemini CLI. Le risposte vengono digitate nel suo terminale."
        $0.agentHintCopilot = "Un file di hook proprio dell’isola in ~/.copilot/hooks. Le sessioni mostrano cosa è in esecuzione e quando Copilot CLI ti aspetta. Consenti, Sempre e Nega premono i tasti della sua richiesta dove il suo terminale li accetta (Copilot CLI 1.0.105 o successivo); altrove rispondi in Copilot CLI. Le risposte vengono digitate nel suo terminale."
        $0.agentHintOpenCode = "Un plugin proprio dell’isola in ~/.config/opencode/plugins. Mostra cosa fa ogni sessione e ti permette di consentire o negare le richieste di autorizzazione di OpenCode e di inviare risposte dall’isola."
        $0.agentHintCursor = "Hook in ~/.cursor/hooks.json, accanto ai tuoi, per l’agente di Cursor e cursor-agent. Le approvazioni restano in Cursor; Apri ti porta lì."
        $0.agentHintPi = "Un’estensione propria dell’isola in ~/.pi/agent/extensions. Mostra cosa fa ogni sessione e invia risposte dall’isola; Pi non chiede autorizzazioni, e a una finestra di dialogo aperta da un’altra estensione si risponde in Pi."
        $0.agentHintVibe = "Hook in ~/.vibe/hooks.toml, dopo i tuoi. Le sessioni mostrano cosa è in esecuzione e quando Mistral Vibe ti aspetta. Per quelle avviate con Nuova sessione, alle sue approvazioni e domande rispondi qui, tramite l’app server di Vibe; per quelle che avvii tu rispondi nel terminale, dove vengono digitate anche le risposte."
        $0.agentHintDevin = "Hook in ~/.config/devin/config.json, accanto ai tuoi. Le sessioni mostrano cosa è in esecuzione e quando Devin CLI ti aspetta; alle sue richieste di autorizzazione rispondi nel terminale, dove vengono digitate anche le risposte."
        $0.agentHintGrok = "Hook in un file proprio dell’isola in ~/.grok/hooks. Le sessioni mostrano cosa è in esecuzione e quando Grok CLI ti aspetta. Consenti e Nega premono Invio o Ctrl-C alla sua richiesta in Terminale, iTerm2, tmux, zellij, WezTerm o kitty; altrove rispondi in Grok CLI. Alle sue domande si risponde lì, e le risposte vengono digitate nel suo terminale."
        $0.agentHintZCode = "Hook in ~/.zcode/cli/config.json, accanto ai tuoi, per zcode e l’app ZCode. Le sessioni mostrano cosa è in esecuzione e quando ZCode ti aspetta. Consenti, Nega e le sue domande si gestiscono qui o in ZCode, dove rispondi prima; le risposte vengono digitate nel terminale di una sessione zcode."
        $0.agentHintQwen = "Hook in ~/.qwen/settings.json, accanto ai tuoi, per qwen. Le sessioni mostrano cosa è in esecuzione e quando Qwen Code ti aspetta. Consenti e Nega si gestiscono nell’isola, che trattiene la richiesta di Qwen Code finché non rispondi: premi Apri per rispondere invece in Qwen Code. Anche le sue domande e i suoi piani si gestiscono nell’isola, tramite tasti digitati nel suo terminale; anche le risposte vengono digitate lì."
        $0.agentInEditorFormat = "%@ in %@"
        $0.agentHintCline = "A Cline non viene aggiunto nulla: l’isola legge le sessioni che Cline conserva in ~/.cline, da VS Code (e dagli editor basati su di esso) e da cline. Nella CLI, Approva, Nega e le sue domande si gestiscono nell’isola tramite tasti digitati nel suo terminale, oppure tramite l’hub di Cline; le risposte seguono la stessa strada. L’estensione chiede nel proprio pannello, dove ti porta Apri."
        $0.agentHintKimi = "Hook in ~/.kimi-code/config.toml, accanto ai tuoi, per kimi, kimi web e l’app Kimi Code. Le sessioni mostrano cosa è in esecuzione e quando Kimi Code ti aspetta. Consenti, Sempre, Nega, le sue domande e i suoi piani si gestiscono nell’isola: tramite tasti digitati nel suo terminale in Terminale, iTerm2, tmux, zellij, WezTerm o kitty, e tramite il server di Kimi in kimi web e nell’app. Le risposte seguono la stessa strada. Kimi Code per VS Code chiede nel proprio pannello, dove ti porta Apri."
        $0.agentHintGoose = "A Goose non viene aggiunto nulla: l’isola legge le sessioni che Goose conserva in ~/.local/share/goose, da goose session, goose run, la sua app desktop e goose acp nel tuo editor. Nella CLI, Consenti, Sempre e Nega si gestiscono nell’isola tramite tasti digitati nel suo terminale, e le risposte seguono la stessa strada. L’app desktop e gli editor chiedono nelle proprie finestre, dove ti porta Apri."
        $0.agentHintOpenClaw = "Un plugin proprio dell’isola in ~/.openclaw/extensions, attivato in openclaw.json accanto alle tue impostazioni. Le sessioni da openclaw tui, dalla Control UI e dalle tue app di chat mostrano cosa è in esecuzione e quando OpenClaw ti aspetta. Consenti, Sempre e Nega si gestiscono nell’isola per i comandi su cui OpenClaw chiede conferma, dopo che attivi le sue approvazioni exec, e le risposte arrivano direttamente nella sessione."
        $0.agentHintAider = "Ad Aider non viene aggiunto nulla: l’isola trova aider dal suo processo e legge la cronologia della chat e il suo terminale. Alle sue domande sì/no si risponde nell’isola tramite tasti digitati nel suo terminale in Terminale, iTerm2, tmux, WezTerm o kitty, dove l’isola può leggere la domanda sullo schermo; altrove rispondi in Aider. Anche le risposte vengono digitate lì."
        $0.agentHintAmp = "Un plugin proprio dell’isola in ~/.config/amp/plugins, per amp e i runner che servono i tuoi thread di Amp. I thread mostrano cosa è in esecuzione e quando Amp ti aspetta. Per impostazione predefinita Amp non chiede nulla; a ciò che chiedono le tue regole o i tuoi plugin si risponde in Amp, dove ti porta Apri. Le risposte arrivano direttamente nel thread."
        $0.agentHintDeepSeek = "Un plugin proprio dell’isola in ~/.dsh, caricato da una riga in ~/.dsh/cordis.patch.yml accanto alle tue, per dsh web, l’app DeepSeek Harness, dsh headless e dsh acp. Le sessioni mostrano cosa è in esecuzione e quando DeepSeek Harness ti aspetta. Consenti, Nega e le sue domande si gestiscono nell’isola o nella sua finestra, dove rispondi prima, e le risposte arrivano direttamente nella sessione. Una modifica al plugin raggiunge un dsh già in esecuzione quando si riavvia."
        $0.agentHintCodeBuddy = "Hook in ~/.codebuddy/settings.json, accanto ai tuoi, per codebuddy e l’IDE CodeBuddy. Le sessioni mostrano cosa è in esecuzione e quando CodeBuddy ti aspetta. Consenti e Nega si gestiscono nell’isola, che trattiene la richiesta di CodeBuddy Code finché non rispondi: premi Apri per rispondere invece in CodeBuddy. Anche le sue domande e i suoi piani si gestiscono nell’isola, tramite tasti in iTerm2, tmux, zellij, WezTerm, kitty o Alacritty; le risposte vengono digitate nel suo terminale. L’IDE chiede nella propria finestra."
        $0.agentHintCommandCode = "Una mod propria dell’isola in ~/.commandcode/mods, per cmd, cmd -p e cmd acp. Le sessioni mostrano cosa è in esecuzione e quando Command Code ti aspetta. Consenti, Nega e le sue domande si gestiscono nell’isola, che trattiene la richiesta di Command Code finché non rispondi: premi Apri per rispondere invece in Command Code. A un piano e ai controlli di sicurezza di Command Code si risponde in Command Code. Le risposte arrivano direttamente nella sessione. Una sessione già in esecuzione carica la mod quando si riavvia."
        $0.agentHintMiniMax = "Hook in ~/.minimax/hooks.json, accanto ai tuoi, per mcode. Le sessioni mostrano cosa è in esecuzione e quando MiniMax ti aspetta. Consenti e Nega si gestiscono nell’isola per qualche secondo, cioè quanto MiniMax aspetta un hook; dopo, MiniMax chiede nel suo terminale, dove l’isola risponde ancora tramite tasti in iTerm2, tmux, zellij, WezTerm, kitty o Alacritty. Le sue domande e i suoi piani si gestiscono allo stesso modo. Le risposte vengono digitate nel suo terminale."
        $0.agentHintMiMo = "Un plugin proprio dell’isola in ~/.config/mimocode/plugins, per mimo e l’app Xiaomi MiMo, il cui motore è MiMo Code. Le sessioni mostrano cosa è in esecuzione e quando MiMo ti aspetta. Consenti, Nega e le sue domande si gestiscono nell’isola o in MiMo, dove rispondi prima, e le risposte arrivano direttamente nella sessione. MiMo carica i plugin all’avvio: dopo Installa, riavvia una volta un mimo o uno Xiaomi MiMo già in esecuzione."
        $0.agentHintOhMyPi = "Un’estensione propria dell’isola in ~/.omp/agent/extensions, per omp. Le sessioni mostrano cosa è in esecuzione e quando Oh My Pi ti aspetta. Consenti, Nega, i piani e le sue domande si gestiscono nell’isola o in Oh My Pi, dove rispondi prima; a un modulo che l’isola non può mostrare, a un controllo di sicurezza o a una cartella con restrizioni si risponde in Oh My Pi. Le risposte arrivano direttamente nella sessione. Una sessione già in esecuzione carica l’estensione quando si riavvia."
        $0.agentHintQoder = "Hook in ~/.qoder/settings.json, accanto ai tuoi, per qodercli e l’IDE Qoder. Le sessioni mostrano cosa è in esecuzione e quando Qoder ti aspetta. Consenti, Nega, Sempre, le sue domande e i suoi piani si gestiscono nell’isola o in Qoder, dove rispondi prima, e le risposte vengono digitate nel suo terminale. L’IDE chiede nella propria finestra. Aggiungi ~/.qoder-cn o ~/.qoderwork nella pagina Hooks per Qoder CN o QoderWork."
        $0.agentHintKilo = "Un plugin proprio dell’isola in ~/.config/kilo, per kilo, Kilo Desktop e Kilo Code in VS Code e JetBrains, che eseguono kilo al loro interno. Le sessioni mostrano cosa è in esecuzione e quando Kilo ti aspetta. Consenti, Nega, le sue domande e i suoi piani si gestiscono nell’isola o in Kilo, dove rispondi prima, e le risposte arrivano direttamente nella sessione. Kilo carica i plugin all’avvio: dopo Installa, riavvia una volta kilo, Kilo Desktop o l’editor se sono già in esecuzione."
        $0.agentHintTrae = "Hook in ~/.trae/hooks.json, accanto ai tuoi, per l’IDE TRAE, la sua modalità SOLO e la sua finestra Agent. Trae li esegue dopo che attivi Settings › Hooks › Global in Trae. Le sessioni mostrano cosa è in esecuzione e quando Trae ti aspetta; alle sue approvazioni e domande si risponde in Trae. Aggiungi ~/.trae-cn nella pagina Hooks per TRAE CN."
        $0.agentHintTraeCli = "Hook in ~/.trae/cli/hooks.json, accanto ai tuoi, per traecli. TRAE CLI ti chiede una volta di considerare attendibili i nuovi hook: scegli Trust all e continua. Le sessioni mostrano cosa è in esecuzione e quando TRAE CLI ti aspetta. Consenti e Nega si gestiscono nell’isola, che trattiene la richiesta di TRAE CLI finché non rispondi; se apri la sessione, chiede nel suo terminale. Alle sue domande e ai suoi piani si risponde lì, dove vengono digitate anche le risposte."
        $0.agentHintKiro = "Un file di hook proprio dell’isola in ~/.kiro/hooks, per kiro-cli. Le sessioni mostrano cosa è in esecuzione e quando Kiro CLI ti aspetta. Consenti e Nega si gestiscono nell’isola, che trattiene la richiesta di Kiro finché non rispondi; se apri la sessione, Kiro chiede nel suo terminale, dove l’isola può ancora rispondere tramite tasti in Terminale, iTerm2, tmux, zellij, WezTerm o kitty. Anche le risposte vengono digitate lì."
        $0.agentHintDroid = "Hook in ~/.factory, accanto ai tuoi, per droid. Le sessioni mostrano cosa è in esecuzione e quando Factory Droid ti aspetta. Consenti e Nega, le sue domande e le sue specifiche si gestiscono nell’isola tramite tasti digitati nel suo terminale in Terminale, iTerm2, tmux, zellij, WezTerm o kitty; altrove rispondi in Factory Droid. Anche le risposte vengono digitate lì."
        $0.agentHintHermes = "Hook in ~/.hermes/config.yaml, accanto ai tuoi, per hermes, la sua interfaccia da terminale e la sua app. Hermes ti chiede una volta di consentire ogni nuovo hook: rispondi y nel suo terminale, oppure esegui una volta hermes --accept-hooks. Fino ad allora la sua app e il suo gateway li saltano. Consenti, Nega e le sue domande si gestiscono nell’isola per la sua interfaccia da terminale, la sua Ink UI e la sua app. Una password sudo va comunque digitata in Hermes. Le chat a cui risponde su Telegram, Discord e simili non sono elencate."
        $0.hermesOff = "Attivandolo, gli hook dell’isola vengono aggiunti a ~/.hermes/config.yaml, accanto ai tuoi. Hermes poi chiede una volta, nel suo terminale, prima di eseguire ciascuno di essi."
        $0.hermesWaitingFormat = "Hermes non ha ancora consentito %d degli hook dell’isola, quindi li salta. Rispondi y quando hermes chiede in un terminale, oppure esegui una volta hermes --accept-hooks."
        $0.hermesApproved = "Hermes esegue gli hook dell’isola. Puoi rispondere alle sue richieste di autorizzazione e alle sue domande nell’isola."
        $0.agentHintAntigravity = "Hook in ~/.gemini/config/hooks.json, accanto ai tuoi, per l’app di Antigravity, il suo IDE e agy. Le sessioni mostrano cosa esegue il suo agente; le approvazioni restano in Antigravity, e Apri ti porta lì."
        $0.stepProject = "Progetto"
        $0.stepAgent = "Agente"
        $0.stepOptions = "Opzioni"
        $0.stepPrompt = "Prompt"
        $0.stepsLabel = "Passaggi"
        $0.stepLabelFormat = "Passaggio %1$d di %2$d: %3$@"
        $0.previousStep = "Indietro"
        $0.nextStep = "Avanti"
        $0.rememberedProject = "Parte come l’ultima volta. Fai clic per andare al prompt."
        $0.safeCommands = "Comandi sicuri"
        $0.safeCommandsHelp = "Vengono eseguiti senza chiedere, solo in questa sessione. Tutto il resto chiede ancora qui."
        $0.safeCountOne = "%d comando sicuro"
        $0.safeCountFew = "%d comandi sicuri"
        $0.safeCountMany = "%d comandi sicuri"
        $0.addCommand = "Aggiungi un comando"
        $0.removeCommand = "Rimuovi"
        $0.commandRefused = "Solo comandi semplici: niente virgolette, ; | & > $ o *."
        $0.replyWarpMultiplexer = "Le risposte raggiungono Warp quando la sessione gira dentro tmux o zellij"
        $0.unsureNotShownFormat = "Impossibile capire se la scheda di %@ di questa sessione è in primo piano, quindi non è stato digitato nulla"
        $0.unsureSeveralFormat = "Più di una scheda di %@ sembrava quella di questa sessione, quindi non è stato digitato nulla"
        $0.unsureTakenFormat = "Qualcos’altro è in esecuzione davanti a questa sessione nella sua scheda di %@, quindi non è stato digitato nulla"
        $0.replyJetBrainsBridge = "Installa il ponte JetBrains per rispondere"
        $0.replyJetBrainsRestartFormat = "Riavvia %@ per rispondere"
        $0.bridgeSettings = "Impostazioni"
        $0.jetbrainsTitle = "Ponte JetBrains"
        $0.jetbrainsNone = "Nessun IDE JetBrains trovato"
        $0.jetbrainsHint = "Apri trova la finestra del progetto di una sessione in qualsiasi IDE JetBrains. Con il plugin ponte seleziona anche la scheda del terminale, e le risposte vengono digitate lì. L’IDE carica il plugin quando si riavvia."
        $0.installPlugin = "Installa plugin"
        $0.updatePlugin = "Aggiorna plugin"
        $0.removeBridge = "Rimuovi"
        $0.jetbrainsRestartFormat = "Riavvia %@ per caricarlo"
        $0.jetbrainsRestartRemovedFormat = "Riavvia %@ per scaricarlo"
        $0.jetbrainsMissing = "Questa build di Openbar non include il ponte JetBrains."
        $0.recentShow = "Sessioni recenti"
        $0.recentBack = "Sessioni in corso"
        $0.recentSearch = "Cerca"
        $0.recentResume = "Riprendi"
        $0.recentBackground = "Riprendi in background"
        $0.recentFork = "Fork"
        $0.recentFolder = "Apri cartella"
        $0.recentCopy = "Copia comando per riprendere"
        $0.recentCopied = "Copiato"
        $0.recentHide = "Nascondi"
        $0.recentHidden = "Nascosta"
        $0.recentUndo = "Annulla"
        $0.recentClear = "Cancella recenti"
        $0.recentClearConfirmFormat = "Cancella %d"
        $0.recentEmptyTitle = "Niente di recente"
        $0.recentEmptyDetail = "Le sessioni compaiono qui quando terminano."
        $0.recentNoMatches = "Nessun risultato"
        $0.recentFinished = "Terminata"
        $0.recentStopped = "Interrotta"
        $0.recentLimit = "Limite raggiunto"
        $0.recentLimitResetsFormat = "Il limite si rinnova: %@"
        $0.recentWorktreeGone = "Worktree rimosso"
        $0.recentRecreate = "Ricrea"
        $0.recentMainFolder = "Cartella principale"
        $0.recentFolderGone = "La cartella non esiste più"
        $0.recentFailed = "Non ha funzionato"
        $0.recentMore = "Altro"
        $0.recentAskPlaceholder = "Cosa deve fare adesso?"
        $0.recentSetting = "Sessioni recenti"
        $0.recentSettingHelp = "Sessioni terminate, pronte da riprendere. Nascondere o cancellare una sessione non tocca mai i file dell’agente."
        $0.recentDays = "Conserva per"
        $0.recentDaysOne = "%d giorno"
        $0.recentDaysFew = "%d giorni"
        $0.recentDaysMany = "%d giorni"
        $0.running = "In esecuzione"
        $0.runningStop = "Interrompi"
        $0.runningStopHold = "Tieni premuto per interromperlo insieme a ciò che ha avviato"
        $0.runningStopFailed = "Impossibile interromperlo. Tieni premuto per riprovare."
        $0.runningOpenPortFormat = "Apri %@ nel browser"
        $0.runningCountFormat = "%d in esecuzione"
        $0.endedMark = "Terminata"
        $0.endedReply = "Il suo agente è uscito; ciò che ha lasciato in esecuzione è qui sotto."
        $0.runningGuess = "Non sotto il suo agente: associato tramite cartella e ora di avvio della sessione. Interrompilo dove è in esecuzione."
        $0.asksYou = "Ha una domanda"
        $0.shortSummary = "Breve riepilogo"
        $0.shortSummaryCaption = "Una frase per ogni turno finito: cosa è stato fatto e cosa serve alla sessione da te."
        $0.shortSummaryFound = "Quando c’è"
        $0.shortSummaryAsk = "Chiedi all’agente"
        $0.shortSummaryAskCaption = "Ogni prompt chiede anche all’agente di chiudere la risposta con una riga per Openbar. Consuma alcuni token e la riga si vede anche nel terminale."
        $0.shortSummaryPreviewsFormat = "Attiva prima “%@”."
    }
}
