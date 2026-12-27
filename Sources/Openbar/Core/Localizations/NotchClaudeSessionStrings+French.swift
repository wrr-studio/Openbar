// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let fr = NotchClaudeSessionStrings(
        title: "Sessions",
        summary: "Sessions Claude Code et Codex en cours, et ce dont chacune a besoin de votre part.",
        settingsDescription: "Lit l’état que Claude Code et Codex conservent pour chaque session en cours sur ce Mac. Les prompts et les réponses ne sont pas lus tant que vous n’activez pas les aperçus, et ils ne quittent jamais votre Mac.",
        emptyTitle: "Aucune session en cours",
        emptyDetail: "Lancez Claude Code ou Codex dans un terminal ou un éditeur, et la session apparaîtra ici.",
        generating: "Au travail",
        runningTool: "En cours d’exécution",
        waitingPermission: "Nécessite une autorisation",
        waitingInput: "A besoin de vous",
        finished: "Terminé",
        idle: "Inactif",
        limited: "Limite atteinte",
        resumesFormat: "reprend à %@",
        limitsSetting: "Afficher les limites du forfait",
        limitsSettingHint: "Affiche une limite Claude, Codex ou Grok sur l’île fermée quand elle approche, et indique quand une session arrêtée par sa limite reprend. Même avec la section Agents IA désactivée, l’île continue de lire les limites pour cela.",
        allow: "Autoriser",
        alwaysAllow: "Toujours",
        alwaysOn: "Toujours\u{00A0}: ACTIVÉ",
        alwaysOnHelp: "⌘T. Autorise chaque demande de cette tâche Codex à mesure qu’elle arrive. Se désactive à la fin de la tâche.",
        alwaysOffHelp: "Toutes les demandes de cette tâche Codex sont autorisées. Cliquez pour désactiver.",
        cancelAlways: "Annuler",
        cancelAlwaysHelp: "Ne plus autoriser automatiquement les demandes de cette tâche.",
        deny: "Refuser",
        plan: "Plan à approuver",
        approvePlan: "Approuver",
        keepPlanning: "Continuer à planifier",
        planAuto: "Mode auto",
        planAutoHelp: "Approuve le plan et passe en mode auto, où un modèle de contrôle vérifie ce que fait Claude au lieu de vous demander.",
        planAcceptEdits: "Accepter les modifications",
        planAcceptEditsHelp: "Approuve le plan et laisse Claude modifier les fichiers sans demander.",
        planBypass: "Bypass",
        planBypassHelp: "Approuve le plan et passe en bypass permissions\u{00A0}: Claude ne demande plus rien.",
        planManual: "Manuel",
        planManualHelp: "Approuve le plan, et Claude demande avant chaque modification.",
        answerInTerminal: "Répondez à celle-ci dans le terminal.",
        question: "Claude demande",
        questionCodex: "Codex demande",
        pickAny: "Plusieurs choix possibles",
        ownAnswer: "Ou écrivez votre propre réponse…",
        sendAnswer: "Répondre",
        skip: "Passer",
        questionHint: "Votre réponse va directement à Claude. Retour envoie ce que vous avez écrit, et ⌘N passe la question.",
        questionHintCodex: "Votre réponse va directement à Codex. Retour envoie ce que vous avez écrit, et ⌘N passe la question.",
        open: "Ouvrir",
        enlarge: "Agrandir",
        leftRunningFormat: "%d processus en marche",
        showDetails: "Afficher les détails",
        hideDetails: "Masquer les détails",
        rename: "Renommer",
        renamePlaceholder: "Nommez cette session",
        conversation: "Conversation",
        noMessages: "Rien n’a encore été dit.",
        answer: "Résumé",
        showAllFormat: "Tout afficher (%d)",
        showLess: "Afficher moins",
        shrink: "Réduire",
        smallerText: "Texte plus petit",
        largerText: "Texte plus grand",
        sendShortcut: "⌘↩ pour envoyer",
        pasteImages: "⌘V ou glisser-déposer pour ajouter des images",
        removeImage: "Retirer l’image",
        imageFormat: "Image %d",
        imageUnavailable: "Image indisponible",
        send: "Envoyer",
        replyPlaceholder: "Répondre à Claude…",
        replyPlaceholderCodex: "Répondre à Codex…",
        replyUnavailable: "Les réponses ne peuvent pas encore atteindre cette session",
        replyUnavailableFormat: "Les réponses ne sont pas encore disponibles dans %@",
        replyKittyRemote: "Activez le contrôle à distance dans kitty.conf pour répondre",
        openInFormat: "Ouvrir dans %@",
        replyWhileWaiting: "Répondez d’abord à la demande",
        replyWhileDialog: "Fermez d’abord la boîte de dialogue dans le terminal",
        tasksFormat: "Tâches\u{00A0}: %1$d sur %2$d",
        subagents: "Sous-agents",
        moreSubagentsFormat: "%d de plus",
        recentTools: "Récents",
        lastReply: "Dernière réponse",
        previewsOff: "Activez les aperçus dans les Réglages pour voir ce qu’a écrit Claude.",
        previewsOffCodex: "Activez les aperçus dans les Réglages pour voir ce qu’a écrit Codex.",
        permissionNotice: "Nécessite une autorisation",
        inputNotice: "Vous attend",
        finishedNotice: "Terminé",
        finishedAfterFormat: "Terminé en %@",
        liveActivity: "Afficher les sessions à côté de la caméra",
        autoExpand: "Ouvrir l’île quand une session a besoin de vous",
        autoExpandHint: "Elle ne remplace pas une page que vous avez déjà ouverte.",
        waitingSound: "Son quand une session attend",
        waitingSoundHint: "Joue un son court quand une session demande une autorisation, pose une question ou attend que vous approuviez un plan. Aucun son quand un tour se termine simplement, quand l’île affiche déjà la session ou quand l’onglet de terminal de la session est au premier plan.",
        waitingSoundChoice: "Son",
        playSound: "Lire",
        contentPreview: "Afficher les aperçus",
        contentPreviewHint: "Affiche les titres, les commandes, les noms de fichiers et la conversation. Ils restent en mémoire et sont effacés quand vous désactivez cette option.",
        hooksTitle: "Hooks de Claude Code",
        hooksHint: "Les hooks permettent à l’île d’afficher l’outil en cours, de répondre aux demandes d’autorisation et aux questions de Claude. Ils sont ajoutés au settings.json de chaque compte Claude ci-dessous, à côté de vos propres hooks, après une sauvegarde. Quand l’app n’est pas ouverte, Claude Code demande dans le terminal comme d’habitude.",
        hooksInstalled: "Installé",
        hooksMissing: "Non installé",
        installHooks: "Installer les hooks",
        removeHooks: "Retirer les hooks",
        hooksFailedFormat: "Impossible de modifier les réglages\u{00A0}: %@",
        shortcutsHint: "⌘Y autorise et ⌘N refuse, même quand une autre app est au premier plan.",
        shortcutsHintAlways: "⌘Y autorise, ⌘T choisit Toujours et ⌘N refuse, même quand une autre app est au premier plan.",
        shortcutsHintPlanFormat: "⌘Y approuve avec «\u{00A0}%@\u{00A0}» et ⌘N continue à planifier, même quand une autre app est au premier plan.",
        commandCut: "Trop longue pour être affichée ici. Ouvrez la commande entière avant de l’autoriser.",
        commandControls: "Contient des caractères invisibles. Ouvrez la commande entière pour les voir avant de l’autoriser.",
        commandIncomplete: "L’agent n’a pas envoyé la commande entière, elle ne peut donc pas être autorisée ici. Refusez-la ou répondez dans l’agent.",
        commandTooLarge: "Trop volumineuse pour être ouverte ici, elle ne peut donc pas être autorisée ici. Refusez-la ou répondez dans l’agent.",
        commandOpen: "La commande entière. Les caractères invisibles s’affichent sous la forme ⟦U+XXXX⟧.",
        showCommand: "Tout afficher",
        hideCommand: "Masquer",
        openingCommand: "Ouverture…",
        commandOpenFailed: "Impossible d’ouvrir la commande. Autoriser reste désactivé.",
        shortcutsHintInspect: "⌘N refuse. Autoriser fonctionne depuis les boutons une fois la commande entière ouverte.",
        shortcutsHintDenyOnly: "⌘N refuse, même quand une autre app est au premier plan.",
        sendFailed: "Impossible d’atteindre ce terminal",
        sendWhileWaiting: "Une demande attend votre réponse. Répondez-y d’abord.",
        sendTypedAsked: "Elle a d’abord demandé quelque chose. Vos mots sont dans sa saisie, non envoyés.",
        sendTypedNotSent: "Vos mots sont dans sa saisie, mais Retour n’a pas pu être pressé.",
        bridgeTitle: "Extension d’éditeur",
        bridgeHint: "Les réponses aux sessions dans le terminal de VS Code, Cursor, Windsurf ou Antigravity passent par une petite extension incluse dans cette app. Elle n’affiche un terminal ou n’y tape que si vous le demandez.",
        codexHint: "Rien à installer. L’île communique avec le serveur d’app que Codex lance quand il est ouvert\u{00A0}: les approbations et les réponses vont donc à Codex lui-même, sans passer par le terminal.",
        codexConnected: "Connecté",
        codexNotRunning: "Démarre avec Codex",
        codexNotFound: "Introuvable sur ce Mac",
        installBridge: "Installer l’extension",
        updateBridge: "Mettre à jour l’extension",
        settingsUnreadable: "settings.json est illisible, il n’a donc pas été modifié",
        settingsBusy: "Claude Code modifiait sans cesse settings.json",
        settingsNoBackup: "Impossible de garder une copie de settings.json, il n’a donc pas été modifié",
        bridgeMissing: "L’extension est absente de l’app",
        editorMissingFormat: "%@ n’est pas installé",
        bridgePackageFailed: "Impossible de créer le paquet de l’extension",
        bridgeRefusedFormat: "%@ a refusé l’extension",
        bridgeNoEditors: "Ni VS Code, ni Cursor, ni Windsurf, ni Antigravity sur ce Mac",
        openFailed: "Impossible de trouver cette fenêtre",
        backgroundMark: "Arrière-plan",
        backgroundHelp: "S’exécute en arrière-plan, sans terminal. Ouvrir en rattache un.",
        backgroundStopped: "Arrêté",
        backgroundFailed: "Échec",
        backgroundNeedsReply: "Attend une réponse",
        logs: "Journaux",
        logsTitle: "Sortie récente",
        logsEmpty: "Rien d’affiché pour l’instant",
        logsGone: "Une session arrêtée ne garde aucune sortie. Ouvrez-la pour la reprendre.",
        stopSession: "Arrêter",
        stopConfirm: "Arrêter cette session\u{00A0}? Sa conversation est conservée, et Ouvrir la reprend.",
        removeSession: "Supprimer",
        removeConfirm: "Supprimer définitivement cette session\u{00A0}? Claude Code la supprime, ainsi que son worktree si c’est sans risque.",
        keepSession: "Conserver",
        replyEnded: "Ouvrez cette session pour la poursuivre",
        commandFailed: "Claude Code n’a pas pu le faire",
        newSession: "Nouvelle session",
        chooseFolder: "Dossier",
        browseFolder: "Parcourir…",
        noRecentFolders: "Aucun projet récent pour l’instant",
        firstPrompt: "Premier prompt (facultatif)",
        firstPromptRequired: "Premier prompt",
        runInBackground: "Arrière-plan",
        runInTerminal: "Terminal",
        backgroundOffHelp: "Agent View est désactivé dans Claude Code, les sessions ne peuvent donc démarrer que dans un terminal.",
        startSession: "Démarrer",
        folderNotTrusted: "Claude Code ne fait pas encore confiance à ce dossier. Lancez-le une fois dans un terminal et répondez oui.",
        ownWorktree: "Worktree dédié",
        ownWorktreeHelp: "Lance la session dans son propre worktree git, pour que les sessions d’un même projet ne modifient pas les fichiers les unes des autres.",
        worktreeNamePlaceholder: "Nom du worktree",
        worktreeNotRepo: "Ce n’est pas un dépôt git, la session s’exécute donc dans le dossier.",
        worktreeFromHead: "Les modifications non validées restent ici. Le worktree part du dernier commit.",
        worktreeFailed: "Impossible de créer un worktree",
        worktreeMark: "Worktree",
        openWorktree: "Ouvrir le dossier",
        copyBranch: "Copier la branche",
        branchCopied: "Copié",
        removeWorktree: "Supprimer le worktree",
        removeWorktreeConfirm: "Supprimer ce worktree\u{00A0}? Sa branche est conservée, avec tous ses commits.",
        worktreeUnsaved: "Ce worktree contient des modifications non enregistrées. Supprimer quand même\u{00A0}?",
        removeAnyway: "Supprimer quand même",
        agentPicker: "Agent",
        modelPicker: "Modèle",
        defaultModel: "Par défaut",
        effortPicker: "Effort",
        defaultEffort: "Par défaut",
        backgroundNeedsPrompt: "En arrière-plan, une session a besoin d’un premier prompt.",
        codexNotStarted: "Le serveur d’arrière-plan de Codex n’a pas démarré. Essayez Terminal.",
        codexFailed: "Codex n’a pas pu démarrer la session",
        background: "En arrière-plan",
        buddies: "Un compagnon pour chaque session",
        buddiesHint: "Chaque session et chaque sous-agent reçoit son propre compagnon, habillé au hasard\u{00A0}: Clawd pour Claude Code, un petit robot pour Codex. Cliquez sur l’un d’eux dans la page de sa session pour changer sa tenue.",
        wardrobe: "Garde-robe",
        dressUp: "Changer de tenue",
        dressUpFormat: "Changer la tenue de %@",
        surpriseMe: "Surprenez-moi",
        ownOutfit: "Revenir à la tenue d’origine",
        goToSession: "Y aller",
        shellTitle: "Carapace",
        hatTitle: "Chapeau",
        eyewearTitle: "Lunettes et masques",
        extrasTitle: "Accessoires",
        nothing: "Aucun",
        shells: [
            .amber: "Ambre",
            .clay: "Argile",
            .coral: "Corail",
            .iris: "Iris",
            .midnight: "Minuit",
            .mint: "Menthe",
            .moss: "Mousse",
            .orchid: "Orchidée",
            .rose: "Rose",
            .sky: "Ciel",
            .teal: "Bleu canard",
        ],
        hats: [
            .beanie: "Bonnet",
            .beret: "Béret",
            .bowEars: "Oreilles de souris avec nœud",
            .cap: "Casquette",
            .chef: "Toque de chef",
            .crown: "Couronne",
            .doomHood: "Capuche du Docteur Fatalis",
            .lokiHorns: "Cornes de Loki",
            .mouseEars: "Oreilles de souris",
            .party: "Chapeau de fête",
            .propeller: "Casquette à hélice",
            .sorcererHat: "Chapeau de sorcier",
            .santaHat: "Bonnet de père Noël",
            .pirateHat: "Chapeau de pirate",
            .cowboyHat: "Chapeau de cowboy",
            .graduationCap: "Mortier de diplômé",
            .halo: "Auréole",
            .bunnyEars: "Oreilles de lapin",
            .elfHat: "Bonnet d’elfe",
            .antlers: "Bois de renne",
            .earmuffs: "Cache-oreilles",
            .treeHat: "Sapin de Noël",
            .snowPile: "Tas de neige",
            .thorHelmet: "Casque de Thor",
            .topHat: "Haut-de-forme",
            .wonderTiara: "Tiare de Wonder Woman",
        ],
        eyewears: [
            .anaglyph: "Lunettes 3D",
            .batmanMask: "Masque de Batman",
            .blackPantherMask: "Masque de Black Panther",
            .captainMask: "Masque de Captain America",
            .daredevilMask: "Masque de Daredevil",
            .deadpoolMask: "Masque de Deadpool",
            .doomMask: "Masque du Docteur Fatalis",
            .flashMask: "Masque de Flash",
            .glasses: "Lunettes",
            .greenLanternMask: "Masque de Green Lantern",
            .ironManMask: "Masque d’Iron Man",
            .monocle: "Monocle",
            .robinMask: "Masque de Robin",
            .heartGlasses: "Lunettes cœur",
            .catEyeGlasses: "Lunettes œil-de-chat",
            .pixelShades: "Lunettes de soleil pixel",
            .skiGoggles: "Masque de ski",
            .eyePatch: "Cache-œil",
            .redNose: "Nez rouge",
            .whiteBeard: "Barbe blanche",
            .round: "Lunettes rondes",
            .shades: "Lunettes de soleil",
            .spiderManMask: "Masque de Spider-Man",
            .starLordMask: "Masque de Star-Lord",
            .venomMask: "Masque de Venom",
            .wolverineMask: "Masque de Wolverine",
        ],
        extras: [
            .aquamanTrident: "Trident d’Aquaman",
            .batarang: "Batarang de Batman",
            .batmanCape: "Cape de Batman",
            .bow: "Nœud",
            .bowTie: "Nœud papillon",
            .captainShield: "Bouclier de Captain America",
            .coffee: "Café",
            .doomCape: "Cape du Docteur Fatalis",
            .fairyWand: "Baguette de fée",
            .flashEmblem: "Éclair de Flash",
            .flower: "Fleur",
            .hawkeyeBow: "Arc de Hawkeye",
            .headphones: "Écouteurs",
            .ironReactor: "Réacteur Arc d’Iron Man",
            .lanternEmblem: "Emblème de Green Lantern",
            .lanternRing: "Anneau de Green Lantern",
            .magicLamp: "Lampe magique",
            .balloon: "Ballon",
            .iceCream: "Glace",
            .candyCane: "Sucre d’orge",
            .lollipop: "Sucette",
            .giftBox: "Cadeau",
            .pizza: "Part de pizza",
            .stringLights: "Guirlande lumineuse",
            .cocoa: "Chocolat chaud",
            .snowball: "Boule de neige",
            .sparkler: "Cierge magique",
            .mjolnir: "Thor / Mjolnir",
            .scarf: "Écharpe",
            .strangeCape: "Cape de Doctor Strange",
            .strangeSpell: "Sort de Doctor Strange",
            .supermanCape: "Cape de Superman",
            .supermanEmblem: "Emblème de Superman",
            .thorCape: "Cape de Thor",
            .webShooter: "Toile de Spider-Man",
            .wolverineClaws: "Griffes de Wolverine",
        ]
    ).with {
        $0.language = .fr
        $0.progressStyle = "Progression des tâches"
        $0.progressStyleHint = "Comment la liste de tâches d’une session s’affiche sur sa ligne."
        $0.progressRing = "Anneau"
        $0.progressDots = "Points"
        $0.progressBar = "Barre"
        $0.awayCard = "Pendant votre absence"
        $0.awayCardHint = "Au retour de l’écran de verrouillage ou d’une pause, une carte montre ce que vos sessions ont fait."
        $0.awayMinutes = "Pause après"
        $0.autoExpandOpeningHint = "Quand cette option est désactivée, les sessions n’affichent qu’un avis, carte «\u{00A0}Pendant votre absence\u{00A0}» comprise. L’île s’ouvre quand vous cliquez dessus."
        $0.contextUse = "Afficher l’utilisation du contexte"
        $0.contextUseHint = "Un petit anneau sur chaque session indique à quel point sa conversation est pleine, et passe à l’orange puis au rouge avant que l’agent ne la compacte."
        $0.contextLabel = "Contexte"
        $0.contextFullFormat = "Contexte rempli à %d\u{00A0}%%"
        $0.contextSoonFormat = "%@ va bientôt compacter cette conversation"
        $0.compactedAtFormat = "Compactée à %@"
        $0.teamTitle = "Équipe"
        $0.teamTasksTitle = "Tâches"
        $0.teamWorking = "Au travail"
        $0.teamIdle = "Inactif"
        $0.teamWaiting = "A besoin de vous"
        $0.teamFailed = "Échec"
        $0.teamShutDown = "Arrêté"
        $0.teamTasksFormat = "Équipe · tâches\u{00A0}: %1$d sur %2$d"
        $0.teamMembersOne = "Équipe · %d coéquipier"
        $0.teamMembersFew = "Équipe · %d coéquipiers"
        $0.teamMembersMany = "Équipe · %d coéquipiers"
        $0.teamAsksFormat = "Demande à utiliser %@"
        $0.teamFailedDetail = "Arrêté sur une erreur"
        $0.teamShutDownDetail = "A quitté l’équipe"
        $0.teamFree = "Attend une tâche"
        $0.teamBusy = "Occupé"
        $0.teamAskerAfter = " demande"
        $0.teamWantsToRunFormat = "%1$@ veut exécuter %2$@"
        $0.teamAnswerInLead = "Répondez dans le terminal du chef d’équipe."
        $0.teamReplyLeadOnly = "Pour joindre un coéquipier qui tourne dans le chef d’équipe, répondez au chef d’équipe."
        $0.teamReplyToFormat = "Répondre à %@…"
        $0.teamOpenPaneFormat = "Ouvrir le volet de %@"
        $0.teamReplyFailed = "Impossible d’atteindre son volet"
        $0.teamUnowned = "Personne pour l’instant"
        $0.teamSend = "Envoyer"
        $0.hooksTeamEvents = "Écoute aussi les équipes d’agents\u{00A0}: TeammateIdle, TaskCreated et TaskCompleted. Openbar laisse passer chacun d’eux."
        $0.stop = "Arrêter"
        $0.stopHold = "Maintenez pour arrêter ce tour"
        $0.stoppedByYou = "Arrêté par vous"
        $0.compact = "Compacter"
        $0.compactInstructions = "Ce qu’il faut garder dans le résumé (facultatif)"
        $0.stopFailed = "Impossible de l’atteindre. Faites-le dans son terminal."
        $0.stopInTerminal = "Arrêtez-le dans son terminal"
        $0.quietMenu = "Mettre en sourdine ou masquer"
        $0.quietMute = "Mettre en sourdine"
        $0.quietUnmute = "Réactiver le son"
        $0.quietHide = "Masquer"
        $0.quietUnhide = "Afficher à nouveau"
        $0.quietMuteFolder = "Mettre ce dossier en sourdine"
        $0.quietUnmuteFolder = "Réactiver le son de ce dossier"
        $0.quietHideFolder = "Masquer ce dossier"
        $0.quietUnhideFolder = "Ne plus masquer ce dossier"
        $0.quietMuted = "En sourdine"
        $0.quietMutedByFolder = "En sourdine avec son dossier"
        $0.quietHidden = "Masqué"
        $0.quietShowHidden = "Afficher"
        $0.quietHideAgain = "Masquer à nouveau"
        $0.quietHiddenCountFormat = "Masquées\u{00A0}: %d"
        $0.noticeFromFormat = "Avis de %@"
        $0.questionFromFormat = "Question de %@"
        $0.noticeNow = "maintenant"
        $0.noticeDismiss = "Ignorer"
        $0.noticeYes = "Oui"
        $0.noticeNo = "Non"
        $0.noticeLeftFormat = "Reste %@"
        $0.cliTitle = "Outil en ligne de commande"
        $0.cliCaption = "Les scripts et les agents peuvent publier des avis et poser des questions ici avec openbar notify, openbar ask et openbar mcp."
        $0.cliInstall = "Installer"
        $0.cliUninstall = "Désinstaller"
        $0.cliNotInstalled = "Non installé"
        $0.cliInstalledFormat = "Installé dans %@"
        $0.cliOccupiedFormat = "Autre chose se trouve déjà dans %@"
        $0.cliCancelled = "Annulé"
        $0.cliFailedFormat = "Opération impossible\u{00A0}: %@"
        $0.cliMissing = "Cette copie de Openbar n’a pas d’outil en ligne de commande."
        $0.cliDocs = "Comment ça marche"
        $0.quietFolders = "Dossiers en sourdine et masqués"
        $0.quietFoldersCaption = "Un dossier couvre ses sous-dossiers et ses worktrees git. Les sessions en sourdine restent dans la liste, sans sons, sans île ni rappels. Les sessions masquées quittent la liste, et leurs demandes d’autorisation vont au terminal."
        $0.quietFoldersEmpty = "Aucun dossier pour l’instant. Utilisez «\u{00A0}Mettre ce dossier en sourdine\u{00A0}» dans le menu d’une session, ou ajoutez-en un ci-dessous."
        $0.quietAddFolder = "Ajouter un dossier…"
        $0.quietRemove = "Retirer le dossier"
        $0.quietHours = "Heures calmes"
        $0.quietHoursCaption = "Aucun son, et l’île ne s’ouvre pas d’elle-même. Les sessions continuent de se mettre à jour dans la liste, et les rappels attendent."
        $0.quietFrom = "De"
        $0.quietTo = "À"
        $0.quietDays = "Jours"
        $0.quietAsksThrough = "Laisser passer les demandes d’autorisation"
        $0.quietAsksThroughCaption = "Un agent bloqué qui vous attend ouvre quand même l’île. Les tours terminés et les questions restent silencieux."
        $0.quietFocus = "Aussi quand un mode Concentration est actif"
        $0.quietFocusCaption = "Utilise la même détection que les rappels. Sans Accessibilité, seul l’horaire compte."
        $0.detachedAttach = "Rattacher"
        $0.detachedMark = "détachée"
        $0.detachedHelpFormat = "Aucun terminal n’affiche cette session %@. Rattacher l’ouvre dans une nouvelle fenêtre."
        $0.attachFailed = "Impossible d’ouvrir un terminal"
        $0.inMultiplexerFormat = "Dans un volet %@"
        $0.awayWaiting = "en attente de votre réponse"
        $0.awayError = "en erreur"
        $0.awayLimited = "limite atteinte"
        $0.awayFinished = "terminé"
        $0.awayWorking = "toujours au travail"
        $0.awayClose = "Fermer"
        $0.minutesFormat = "%d min"
        $0.hoursMinutesFormat = "%1$d h %2$d min"
        $0.awayFilesFormat = "Fichiers modifiés\u{00A0}: %d"
        $0.handoff = "Passation"
        $0.handoffWholeSession = "Toute la session"
        $0.handoffNothingChecked = "Rien de vérifié"
        $0.handoffTurnChanges = "Modifications de ce tour"
        $0.handoffBack = "Retour"
        $0.handoffOpenTask = "Une tâche pas encore terminée"
        $0.handoffPassed = "sans erreur"
        $0.handoffFailed = "en échec"
        $0.handoffUnknown = "lancé, résultat inconnu"
        $0.handoffRunning = "en cours"
        $0.handoffFilesOne = "%d fichier"
        $0.handoffFilesFew = "%d fichiers"
        $0.handoffFilesMany = "%d fichiers"
        $0.handoffOpenFormat = "%d en suspens"
        $0.checkTests = "Tests"
        $0.checkBuild = "Build"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Typage"
        $0.checkFormat = "Formatage"
        $0.handoffCheckFailedFormat = "%@ en échec"
        $0.groupSessions = "Grouper les sessions"
        $0.groupNone = "Une seule liste"
        $0.groupByProject = "Par projet"
        $0.groupByAgent = "Par agent"
        $0.groupingSetting = "Grouper la liste"
        $0.groupingSettingHint = "Les sessions d’un même projet, ou d’un même agent, se rangent sous un en-tête que vous pouvez replier."
        $0.groupFolded = "Replié"
        $0.groupOpen = "Déplié"
        $0.groupOpenHint = "Affiche ses sessions."
        $0.groupFoldHint = "Masque ses sessions."
        $0.groupCountFormat = "Sessions\u{00A0}: %d"
        $0.groupWaitingFormat = "Vous attendent\u{00A0}: %d"
        $0.remindersSetting = "Me rappeler"
        $0.remindersSettingHint = "Quand une session attend sans que personne ne réagisse, l’île s’ouvre de nouveau sur elle et rejoue son son. Jamais quand son propre onglet de terminal est au premier plan ou que l’écran est verrouillé."
        $0.remindPermission = "Autorisation sans réponse"
        $0.remindQuestion = "Question sans réponse"
        $0.remindFinished = "Tour terminé que personne n’a regardé"
        $0.remindAfter = "Rappeler après"
        $0.remindEvery = "Rappeler de nouveau"
        $0.remindOnce = "Une fois"
        $0.remindEveryFormat = "Toutes les %d min"
        $0.remindDuringFocus = "Aussi pendant un mode Concentration"
        $0.remindDuringFocusHint = "Rappelle même quand un mode Concentration ou Ne pas déranger est actif. Sinon, le rappel attend qu’il se termine."
        $0.reminderStill = "Toujours en attente"
        $0.reminderTitleFormat = "Sessions en attente\u{00A0}: %d"
        $0.placementSetting = "Afficher les sessions dans"
        $0.placementSettingHint = "Les sessions s’affichent dans l’île, dans un panneau sous leur propre icône de la barre des menus, ou dans les deux. La barre des menus fonctionne même quand l’île est désactivée."
        $0.placementIsland = "Île"
        $0.placementMenuBar = "Barre des menus"
        $0.placementBoth = "Les deux"
        $0.menuBarOpens = "Ouvrir le panneau quand une session a besoin de vous"
        $0.menuBarOpensHint = "Seulement quand vous êtes sur le bureau ou dans Openbar, comme pour l’île. Sinon, l’icône pulse et la demande attend."
        $0.menuBarItemName = "Sessions Openbar"
        $0.menuBarWaitingNone = "Rien ne vous attend"
        $0.menuBarWaitingOne = "%d session vous attend"
        $0.menuBarWaitingFew = "%d sessions vous attendent"
        $0.menuBarWaitingMany = "%d sessions vous attendent"
        $0.menuBarOpenSessions = "Ouvrir les sessions"
        $0.menuBarOpenAsk = "Ouvrir"
        $0.menuBarSettings = "Réglages des sessions…"
        $0.menuBarAsksAction = "Afficher les demandes en attente"
        $0.menuBarAnnouncementFormat = "%@ a besoin de vous"
        $0.queueTitleFormat = "En attente\u{00A0}: %d"
        $0.allowAll = "Tout autoriser"
        $0.allowAllHelp = "Autorise les demandes qui semblent sûres. Les autres restent ici pour vous."
        $0.batchApprovals = "Autorisations groupées récentes"
        $0.batchApprovalsHint = "Chaque demande que «\u{00A0}Tout autoriser\u{00A0}» a laissée passer dans la file, de la plus récente à la plus ancienne, avec sa commande entière ou ses chemins de fichiers. Les demandes autorisées une par une n’y figurent pas. Les 500 dernières restent sur ce Mac."
        $0.batchApprovalsEmpty = "Rien n’est encore passé par «\u{00A0}Tout autoriser\u{00A0}»."
        $0.batchApprovalsClear = "Effacer"
        $0.batchApprovalsCountFormat = "Autorisées\u{00A0}: %d"
        $0.queueHeldBackFormat = "Restent pour vous\u{00A0}: %d"
        $0.queueReview = "Examiner"
        $0.queueOpenHelp = "Ouvrir cette demande sur la page de sa session"
        $0.riskUnassessed = "Pas encore vérifié"
        $0.riskRule = "Vos réglages demandent confirmation"
        $0.riskDeletes = "Supprime des fichiers"
        $0.riskOutside = "Hors du projet"
        $0.riskNetwork = "Utilise le réseau"
        $0.riskSystem = "Modifie le système"
        $0.riskRunsCode = "Exécute du code qu’il compile"
        $0.riskUnfamiliar = "Outil inconnu"
        $0.autoMark = "auto"
        $0.autoMarkHelpCodex = "Ici, Codex tourne avec les approbations désactivées. L’île laisse passer ses demandes d’autorisation et vous apporte toujours ses questions."
        $0.autoMarkHelpClaude = "Ici, Claude Code tourne avec bypass permissions. L’île laisse passer ses demandes d’autorisation et vous apporte toujours ses questions."
        $0.letThroughTitle = "Laissées passer"
        $0.letThroughAlways = "Toujours continuer"
        $0.moreLetThroughFormat = "%d de plus"
        $0.rulesTitle = "Règles"
        $0.rulesCaption = "Autorisez, demandez ou refusez ce que demande un agent, avant qu’une carte s’affiche. Refuser l’emporte sur Autoriser, et une commande enchaînée ou redirigée ne correspond jamais à Autoriser. Les règles restent dans Openbar et ne modifient les réglages d’aucun agent."
        $0.rulesEmpty = "Aucune règle pour l’instant."
        $0.ruleNew = "Nouvelle règle"
        $0.ruleAdd = "Ajouter une règle"
        $0.ruleRemove = "Supprimer la règle"
        $0.ruleFolder = "Dossier"
        $0.ruleAgents = "Agents"
        $0.ruleAllProjects = "Tous les projets"
        $0.ruleAllAgents = "Tous les agents"
        $0.ruleOutside = "Hors du projet uniquement"
        $0.ruleRefused = "Mots simples uniquement\u{00A0}: pas de\u{00A0}; | & > < $, de guillemets ni de parenthèses."
        $0.ruleActionLabel = "Action"
        $0.ruleWhat = "Correspond à"
        $0.makeRule = "Créer une règle…"
        $0.byRuleTitle = "Par règle"
        $0.ruleAllow = "Autoriser"
        $0.ruleAsk = "Demander"
        $0.ruleDeny = "Refuser"
        $0.ruleCommand = "Commande"
        $0.ruleEdit = "Modification de fichier"
        $0.ruleTool = "Outil"
        $0.rulePatternCommand = "Premiers mots, comme npm test"
        $0.rulePatternEdit = "Fichier ou dossier, comme src ou *.env"
        $0.rulePatternTool = "Nom de l’outil, comme WebFetch"
        $0.allowedByRuleFormat = "Autorisé par une règle\u{00A0}: %@"
        $0.deniedByRuleFormat = "Refusé par une règle\u{00A0}: %@"
        $0.continueAtFormat = "Reprendre à %@"
        $0.continueTitle = "Reprendre après la limite"
        $0.continueSwitch = "Reprendre seule"
        $0.continueInFormat = "Reprise dans %@"
        $0.continueSending = "Reprise…"
        $0.continuedFormat = "Reprise à %@."
        $0.continuedLateFormat = "Reprise en retard, à %@\u{00A0}: l’ordinateur était en veille à la réinitialisation."
        $0.continueGaveUp = "La limite a été atteinte de nouveau aussitôt, Openbar n’essaie plus."
        $0.continueFailed = "Openbar n’a pas pu écrire dans la session."
        $0.continueAfterLimitSetting = "Reprendre quand la limite se réinitialise"
        $0.continueAfterLimitCaption = "Quand une session s’arrête à la limite du forfait, Openbar y tape une réponse une minute après la réinitialisation."
        $0.continueAfterLimitOff = "Désactivé"
        $0.continueAfterLimitAsk = "Demander pour chaque session"
        $0.continueAfterLimitAlways = "Toujours"
        $0.continueAfterLimitText = "Réponse"
        $0.continueAfterLimitTextCaption = "Ce qu’Openbar tape dans la session."
        $0.laterStartNow = "Démarrer maintenant"
        $0.laterStartAt = "Démarrer à…"
        $0.laterToday = "Aujourd’hui"
        $0.laterTomorrow = "Demain"
        $0.laterLimitReset = "Quand ma limite se réinitialise"
        $0.laterHour = "Heure"
        $0.laterMinute = "Minute"
        $0.laterScheduleFormat = "Démarrer à %@"
        $0.laterCancel = "Annuler"
        $0.laterPast = "Cette heure est déjà passée."
        $0.laterFull = "Openbar ne peut pas garder plus de sessions planifiées."
        $0.scheduledTitle = "Planifiées"
        $0.scheduledInFormat = "dans %@"
        $0.scheduledAtResetFormat = "À la réinitialisation de la limite, %@"
        $0.scheduledMissedFormat = "Manquée à %@"
        $0.scheduledMissedHelp = "Openbar était fermé ou l’ordinateur en veille à cette heure-là."
        $0.scheduledFailedFormat = "Pas démarrée\u{00A0}: %@"
        $0.scheduledStarting = "Démarrage…"
        $0.scheduledNoPrompt = "Pas de premier prompt"
        $0.scheduledEdit = "Modifier"
        $0.scheduledSkip = "Passer"
        $0.scheduledSave = "Enregistrer"
        $0.scheduledCountFormat = "%@ planifiées"
        $0.worktreeCopyFiles = "Fichiers copiés"
        $0.worktreeCopyFilesHelp = "Chaque nouveau worktree de ce dépôt reçoit une copie de ces fichiers ignorés."
        $0.worktreeCopyFilesNone = "Les fichiers ignorés comme .env ne vont pas dans le worktree si vous ne les ajoutez pas."
        $0.worktreeCopyFilesNoMatch = "Aucun fichier ignoré ne correspond à ces motifs."
        $0.worktreeCopyShared = "Depuis .worktreeinclude dans le dépôt"
        $0.worktreeCopyAdd = "Ajouter un fichier ou un motif"
        $0.worktreeCopyRemoveFormat = "Ne plus copier %@"
        $0.worktreeCopyRefused = "Utilisez un chemin ou un motif à l’intérieur du dépôt."
        $0.worktreeSetupCommand = "Commande de préparation"
        $0.worktreeSetupCommandHelp = "S’exécute dans chaque nouveau worktree avant le démarrage de l’agent."
        $0.worktreeSetupFromFormat = "Suggéré par %@"
        $0.worktreeSetupClaudeHook = "Un hook WorktreeCreate crée ici les worktrees de Claude Code, ces réglages ne s’appliquent donc pas."
        $0.worktreeSettingUpTitle = "Préparation"
        $0.worktreeSettingUpFormat = "Préparation : %@"
        $0.worktreeSetupFailedCodeFormat = "Échec de la préparation, code %@"
        $0.worktreeSetupFailed = "Préparation interrompue"
        $0.worktreeSetupNotRun = "Impossible de lancer la commande de préparation"
        $0.worktreeSetupInterrupted = "Openbar a quitté pendant la préparation"
        $0.worktreeSetupCopyFailed = "Certains fichiers n’ont pas pu être copiés"
        $0.worktreeSetupStartAnyway = "Démarrer quand même"
        $0.worktreeSetupTryAgain = "Réessayer"
        $0.worktreeSetupCopiedFormat = "Copiés : %@"
        $0.worktreeSetupMissedFormat = "Non copiés : %@"
        $0.worktreeSetupOutput = "Sortie de la préparation"
        $0.sendWhenDone = "Envoyer une fois fini"
        $0.queuedTitle = "Part quand elle a fini"
        $0.queuedSending = "Envoi…"
        $0.queuedRemove = "Retirer"
        $0.unsentTitle = "Prompts non envoyés"
        $0.unsentEnded = "Sa session s’est terminée avant l’envoi."
        $0.unsentFailed = "Openbar n’a pas pu l’envoyer."
        $0.unsentCopy = "Copier"
        $0.unsentCopied = "Copié"
        $0.autoModeSetting = "Laisser les sessions en mode auto tourner sans l’île"
        $0.autoModeSettingHint = "Une session lancée dans le mode sans confirmation de son agent n’attend jamais sur l’île\u{00A0}: Claude Code avec bypass permissions, Codex avec les approbations désactivées (yolo), Grok CLI en always-approve. Ses demandes passent aussitôt et sont listées sur sa page. Les questions vous parviennent toujours."
        $0.alwaysProceedSetting = "Toujours continuer"
        $0.alwaysProceedSettingHint = "L’île autorise chaque demande d’autorisation des agents que vous choisissez, dans n’importe quel mode, sans demander. Les questions vous parviennent toujours."
        $0.alwaysProceedConfirmTitleFormat = "Toujours continuer pour %@\u{00A0}?"
        $0.alwaysProceedConfirmMessageFormat = "L’île autorisera chaque commande et chaque modification de fichier que %@ demande, dans toutes les sessions et tous les modes, sans vous les montrer d’abord. Cela inclut la suppression de fichiers et l’accès au réseau. Les questions vous parviennent toujours, et chaque demande autorisée est listée sur la page de la session."
        $0.alwaysProceedConfirm = "Toujours continuer"
        $0.cancel = "Annuler"
        $0.alwaysProceedOnWarning = "Activé\u{00A0}: les demandes de cet agent sont autorisées sans confirmation."
        $0.waitingMinutesFormat = "en attente depuis %d min"
        $0.waitingHoursMinutesFormat = "en attente depuis %1$d h %2$d min"
        $0.diffNewFile = "Nouveau fichier"
        $0.diffDeletedFile = "Supprime le fichier"
        $0.diffReplacesFile = "Remplace tout le fichier"
        $0.diffNewCell = "Nouvelle cellule"
        $0.diffDeletedCell = "Supprime la cellule"
        $0.diffEveryMatch = "Toutes les occurrences"
        $0.diffCellFormat = "Cellule %@"
        $0.diffPlacesFormat = "Occurrences\u{00A0}: %d"
        $0.diffMovesToFormat = "Déplacement vers %@"
        $0.diffMoreLinesOne = "… %d ligne de plus"
        $0.diffMoreLinesFew = "… %d lignes de plus"
        $0.diffMoreLinesMany = "… %d lignes de plus"
        $0.diffHiddenLinesOne = "%d ligne inchangée"
        $0.diffHiddenLinesFew = "%d lignes inchangées"
        $0.diffHiddenLinesMany = "%d lignes inchangées"
        $0.diffShowLine = "Afficher la ligne"
        $0.diffShowAllOne = "Afficher %d ligne"
        $0.diffShowAllFew = "Afficher les %d lignes"
        $0.diffShowAllMany = "Afficher les %d lignes"
        $0.diffShowBelowFormat = "Afficher %d lignes de plus en dessous"
        $0.diffShowAboveFormat = "Afficher %d lignes de plus au-dessus"
        $0.diffCountsFormat = "Ajoutées\u{00A0}: %1$d, supprimées\u{00A0}: %2$d"
        $0.diffAdded = "Ajoutée"
        $0.diffRemoved = "Supprimée"
        $0.diffUnchanged = "Inchangée"
        $0.diffLineFormat = "%1$@, ligne %2$d"
        $0.answerInAgentFormat = "Répondez à celle-ci dans %@."
        $0.onlyAgentAnswersFormat = "Seul %@ peut répondre à celle-ci."
        $0.originHelpCowork = "Une session Cowork dans Claude Desktop"
        $0.originHelpDesktop = "Une session de l’onglet Code de Claude Desktop"
        $0.claudeDesktopCodeTab = "Sessions de l’onglet Code"
        $0.claudeDesktopCodeTabHint = "Les sessions de l’onglet Code de Claude Desktop, avec l’étiquette Desktop. Elles arrivent par les hooks de Claude Code, vous pouvez donc répondre aux autorisations dans l’île."
        $0.claudeDesktopCowork = "Lire les sessions Cowork"
        $0.claudeDesktopCoworkHint = "Lit, sans les modifier, les fichiers de session que Claude Desktop garde pour Cowork, afin de lister les sessions actives ces dernières minutes. Cowork pose ses questions et reçoit les réponses dans Claude Desktop uniquement."
        $0.replyInAgentFormat = "Répondre dans %@"
        $0.agentHooksOutdated = "Nécessite une mise à jour"
        $0.tryAgain = "Réessayer"
        $0.agentOff = "Désactivé"
        $0.agentTurningOff = "Désactivation…"
        $0.agentConnected = "Connecté"
        $0.agentConnectedNotFound = "Connecté, introuvable sur ce Mac"
        $0.agentUpdating = "Mise à jour…"
        $0.agentConnecting = "Connexion…"
        $0.opensInTerminalFormat = "%@ s’ouvre dans un terminal, avec votre premier prompt."
        $0.agentHooksUnreadable = "Ses réglages n’ont pas pu être lus"
        $0.agentsTitle = "Autres agents"
        $0.agentsHint = "Chaque agent installé sur ce Mac se connecte séparément\u{00A0}: l’île ajoute ses hooks ou son plugin à côté des vôtres, après une sauvegarde. Désactiver un agent ne retire que ce que l’île a ajouté."
        $0.agentHintGemini = "Hooks dans ~/.gemini/settings.json, à côté des vôtres. Les sessions montrent ce qui s’exécute et quand Gemini CLI vous attend. Autoriser, Toujours et Refuser appuient sur les touches de sa demande là où son terminal les accepte (Gemini CLI 0.66 ou ultérieur)\u{00A0}; ailleurs, vous répondez dans Gemini CLI. Les réponses sont tapées dans son terminal."
        $0.agentHintCopilot = "Un fichier de hooks propre à l’île dans ~/.copilot/hooks. Les sessions montrent ce qui s’exécute et quand Copilot CLI vous attend. Autoriser, Toujours et Refuser appuient sur les touches de sa demande là où son terminal les accepte (Copilot CLI 1.0.105 ou ultérieur)\u{00A0}; ailleurs, vous répondez dans Copilot CLI. Les réponses sont tapées dans son terminal."
        $0.agentHintOpenCode = "Un plugin propre à l’île dans ~/.config/opencode/plugins. Il montre ce que fait chaque session, et vous permet d’autoriser ou de refuser les demandes d’autorisation d’OpenCode et d’envoyer des réponses depuis l’île."
        $0.agentHintCursor = "Hooks dans ~/.cursor/hooks.json, à côté des vôtres, pour l’agent de Cursor et cursor-agent. Les approbations restent dans Cursor\u{00A0}; Ouvrir vous y emmène."
        $0.agentHintPi = "Une extension propre à l’île dans ~/.pi/agent/extensions. Elle montre ce que fait chaque session et envoie des réponses depuis l’île\u{00A0}; Pi ne demande aucune autorisation, et vous répondez dans Pi à une boîte de dialogue ouverte par une autre extension."
        $0.agentHintVibe = "Hooks dans ~/.vibe/hooks.toml, après les vôtres. Les sessions montrent ce qui s’exécute et quand Mistral Vibe vous attend. Pour celles lancées avec «\u{00A0}Nouvelle session\u{00A0}», vous répondez ici à ses approbations et à ses questions, via le serveur d’app de Vibe\u{00A0}; pour celles que vous lancez vous-même, vous répondez dans le terminal, et les réponses y sont tapées."
        $0.agentHintDevin = "Hooks dans ~/.config/devin/config.json, à côté des vôtres. Les sessions montrent ce qui s’exécute et quand Devin CLI vous attend\u{00A0}; vous répondez à ses demandes d’autorisation dans le terminal, et les réponses y sont tapées."
        $0.agentHintGrok = "Hooks dans un fichier propre à l’île dans ~/.grok/hooks. Les sessions montrent ce qui s’exécute et quand Grok CLI vous attend. Autoriser et Refuser appuient sur Retour ou Ctrl-C à sa demande dans Terminal, iTerm2, tmux, zellij, WezTerm ou kitty\u{00A0}; ailleurs, vous répondez dans Grok CLI. Vous répondez à ses questions dans Grok CLI, et les réponses sont tapées dans son terminal."
        $0.agentHintZCode = "Hooks dans ~/.zcode/cli/config.json, à côté des vôtres, pour zcode et l’app ZCode. Les sessions montrent ce qui s’exécute et quand ZCode vous attend. Autoriser, Refuser et ses questions passent par ici ou par ZCode, là où vous répondez en premier\u{00A0}; les réponses sont tapées dans le terminal d’une session zcode."
        $0.agentHintQwen = "Hooks dans ~/.qwen/settings.json, à côté des vôtres, pour qwen. Les sessions montrent ce qui s’exécute et quand Qwen Code vous attend. Autoriser et Refuser passent par l’île, qui retient la demande de Qwen Code jusqu’à votre réponse\u{00A0}: appuyez sur Ouvrir pour répondre plutôt dans Qwen Code. Ses questions et ses plans passent aussi par l’île, grâce à des touches tapées dans son terminal\u{00A0}; les réponses y sont tapées également."
        $0.agentInEditorFormat = "%@ dans %@"
        $0.agentHintCline = "Rien n’est ajouté à Cline\u{00A0}: l’île lit les sessions que Cline garde dans ~/.cline, depuis VS Code (et les éditeurs basés dessus) et depuis cline. Dans la CLI, Approuver, Refuser et ses questions passent par l’île, grâce à des touches tapées dans son terminal ou via le hub de Cline\u{00A0}; les réponses suivent le même chemin. L’extension demande dans son propre panneau, où Ouvrir vous emmène."
        $0.agentHintKimi = "Hooks dans ~/.kimi-code/config.toml, à côté des vôtres, pour kimi, kimi web et l’app Kimi Code. Les sessions montrent ce qui s’exécute et quand Kimi Code vous attend. Autoriser, Toujours, Refuser, ses questions et ses plans passent par l’île\u{00A0}: grâce à des touches tapées dans son terminal dans Terminal, iTerm2, tmux, zellij, WezTerm ou kitty, et via le propre serveur de Kimi dans kimi web et l’app. Les réponses suivent le même chemin. Kimi Code pour VS Code demande dans son propre panneau, où Ouvrir vous emmène."
        $0.agentHintGoose = "Rien n’est ajouté à Goose\u{00A0}: l’île lit les sessions que Goose garde dans ~/.local/share/goose, depuis goose session, goose run, son app de bureau et goose acp dans votre éditeur. Dans la CLI, Autoriser, Toujours et Refuser passent par l’île, grâce à des touches tapées dans son terminal, et les réponses suivent le même chemin. L’app de bureau et les éditeurs demandent dans leurs propres fenêtres, où Ouvrir vous emmène."
        $0.agentHintOpenClaw = "Un plugin propre à l’île dans ~/.openclaw/extensions, activé dans openclaw.json à côté de vos propres réglages. Les sessions d’openclaw tui, de la Control UI et de vos apps de discussion montrent ce qui s’exécute et quand OpenClaw vous attend. Autoriser, Toujours et Refuser passent par l’île pour les commandes sur lesquelles OpenClaw vous interroge une fois ses exec approvals activées, et les réponses vont directement dans la session."
        $0.agentHintAider = "Rien n’est ajouté à Aider\u{00A0}: l’île trouve aider par son processus et lit son historique de discussion et son terminal. Ses questions oui/non passent par l’île, grâce à des touches tapées dans son terminal dans Terminal, iTerm2, tmux, WezTerm ou kitty, où l’île peut lire la question à l’écran\u{00A0}; ailleurs, vous répondez dans Aider. Les réponses y sont aussi tapées."
        $0.agentHintAmp = "Un plugin propre à l’île dans ~/.config/amp/plugins, pour amp et les runners qui servent vos fils Amp. Les fils montrent ce qui s’exécute et quand Amp vous attend. Par défaut, Amp ne demande rien\u{00A0}; vous répondez dans Amp à ce que demandent vos propres règles ou plugins, et Ouvrir vous y emmène. Les réponses vont directement dans le fil."
        $0.agentHintDeepSeek = "Un plugin propre à l’île dans ~/.dsh, chargé par une ligne de ~/.dsh/cordis.patch.yml à côté des vôtres, pour dsh web, l’app DeepSeek Harness, dsh headless et dsh acp. Les sessions montrent ce qui s’exécute et quand DeepSeek Harness vous attend. Autoriser, Refuser et ses questions passent par l’île ou par sa propre fenêtre, là où vous répondez en premier, et les réponses vont directement dans la session. Un dsh déjà lancé ne voit une modification du plugin qu’après avoir redémarré."
        $0.agentHintCodeBuddy = "Hooks dans ~/.codebuddy/settings.json, à côté des vôtres, pour codebuddy et l’IDE CodeBuddy. Les sessions montrent ce qui s’exécute et quand CodeBuddy vous attend. Autoriser et Refuser passent par l’île, qui retient la demande de CodeBuddy Code jusqu’à votre réponse\u{00A0}: appuyez sur Ouvrir pour répondre plutôt dans CodeBuddy. Ses questions et ses plans passent aussi par l’île, grâce à des touches dans iTerm2, tmux, zellij, WezTerm, kitty ou Alacritty\u{00A0}; les réponses sont tapées dans son terminal. L’IDE demande dans sa propre fenêtre."
        $0.agentHintCommandCode = "Un mod propre à l’île dans ~/.commandcode/mods, pour cmd, cmd -p et cmd acp. Les sessions montrent ce qui s’exécute et quand Command Code vous attend. Autoriser, Refuser et ses questions passent par l’île, qui retient la demande de Command Code jusqu’à votre réponse\u{00A0}: appuyez sur Ouvrir pour répondre plutôt dans Command Code. Vous répondez à un plan et aux contrôles de sécurité de Command Code dans Command Code. Les réponses vont directement dans la session. Une session déjà lancée ne prend en compte le mod qu’après avoir redémarré."
        $0.agentHintMiniMax = "Hooks dans ~/.minimax/hooks.json, à côté des vôtres, pour mcode. Les sessions montrent ce qui s’exécute et quand MiniMax vous attend. Autoriser et Refuser passent par l’île pendant quelques secondes, le temps que MiniMax attend un hook\u{00A0}; ensuite, MiniMax demande dans son terminal, où l’île répond encore grâce à des touches dans iTerm2, tmux, zellij, WezTerm, kitty ou Alacritty. Ses questions et ses plans suivent le même chemin. Les réponses sont tapées dans son terminal."
        $0.agentHintMiMo = "Un plugin propre à l’île dans ~/.config/mimocode/plugins, pour mimo et l’app Xiaomi MiMo, dont le moteur est MiMo Code. Les sessions montrent ce qui s’exécute et quand MiMo vous attend. Autoriser, Refuser et ses questions passent par l’île ou par MiMo, là où vous répondez en premier, et les réponses vont directement dans la session. MiMo charge les plugins au démarrage\u{00A0}: après Installer, redémarrez une fois un mimo ou un Xiaomi MiMo déjà lancé."
        $0.agentHintOhMyPi = "Une extension propre à l’île dans ~/.omp/agent/extensions, pour omp. Les sessions montrent ce qui s’exécute et quand Oh My Pi vous attend. Autoriser, Refuser, les plans et ses questions passent par l’île ou par Oh My Pi, là où vous répondez en premier\u{00A0}; vous répondez dans Oh My Pi à un formulaire que l’île ne peut pas afficher, à un contrôle de sécurité ou à un dossier restreint. Les réponses vont directement dans la session. Une session déjà lancée ne prend en compte l’extension qu’après avoir redémarré."
        $0.agentHintQoder = "Hooks dans ~/.qoder/settings.json, à côté des vôtres, pour qodercli et l’IDE Qoder. Les sessions montrent ce qui s’exécute et quand Qoder vous attend. Autoriser, Refuser, Toujours, ses questions et ses plans passent par l’île ou par Qoder, là où vous répondez en premier, et les réponses sont tapées dans son terminal. L’IDE demande dans sa propre fenêtre. Ajoutez ~/.qoder-cn ou ~/.qoderwork sur la page Hooks pour Qoder CN ou QoderWork."
        $0.agentHintKilo = "Un plugin propre à l’île dans ~/.config/kilo, pour kilo, Kilo Desktop et Kilo Code dans VS Code et JetBrains, qui exécutent kilo en interne. Les sessions montrent ce qui s’exécute et quand Kilo vous attend. Autoriser, Refuser, ses questions et ses plans passent par l’île ou par Kilo, là où vous répondez en premier, et les réponses vont directement dans la session. Kilo charge les plugins au démarrage\u{00A0}: après Installer, redémarrez une fois kilo, Kilo Desktop ou l’éditeur s’ils sont déjà lancés."
        $0.agentHintTrae = "Hooks dans ~/.trae/hooks.json, à côté des vôtres, pour l’IDE TRAE, son mode SOLO et sa fenêtre Agent. Trae les exécute une fois que vous activez Settings › Hooks › Global dans Trae. Les sessions montrent ce qui s’exécute et quand Trae vous attend\u{00A0}; vous répondez à ses approbations et à ses questions dans Trae. Ajoutez ~/.trae-cn sur la page Hooks pour TRAE CN."
        $0.agentHintTraeCli = "Hooks dans ~/.trae/cli/hooks.json, à côté des vôtres, pour traecli. TRAE CLI vous demande une fois de faire confiance aux nouveaux hooks\u{00A0}: choisissez Trust all et continuez. Les sessions montrent ce qui s’exécute et quand TRAE CLI vous attend. Autoriser et Refuser passent par l’île, qui retient la demande de TRAE CLI jusqu’à votre réponse\u{00A0}; ouvrez la session, et il demande dans son terminal. Vous y répondez à ses questions et à ses plans, et les réponses y sont tapées."
        $0.agentHintKiro = "Un fichier de hooks propre à l’île dans ~/.kiro/hooks, pour kiro-cli. Les sessions montrent ce qui s’exécute et quand Kiro CLI vous attend. Autoriser et Refuser passent par l’île, qui retient la demande de Kiro jusqu’à votre réponse\u{00A0}; ouvrez la session, et Kiro demande dans son terminal, où l’île peut encore répondre grâce à des touches dans Terminal, iTerm2, tmux, zellij, WezTerm ou kitty. Les réponses y sont aussi tapées."
        $0.agentHintDroid = "Hooks dans ~/.factory, à côté des vôtres, pour droid. Les sessions montrent ce qui s’exécute et quand Factory Droid vous attend. Autoriser et Refuser, ses questions et ses specs passent par l’île, grâce à des touches tapées dans son terminal dans Terminal, iTerm2, tmux, zellij, WezTerm ou kitty\u{00A0}; ailleurs, vous répondez dans Factory Droid. Les réponses y sont aussi tapées."
        $0.agentHintHermes = "Hooks dans ~/.hermes/config.yaml, à côté des vôtres, pour hermes, son interface terminal et son app. Hermes vous demande une fois d’autoriser chaque nouveau hook\u{00A0}: répondez «\u{00A0}y\u{00A0}» dans son terminal, ou lancez une fois hermes --accept-hooks. D’ici là, son app et sa passerelle les ignorent. Autoriser, Refuser et ses questions passent par l’île, pour son interface terminal, son interface Ink et son app. Un mot de passe sudo se tape toujours dans Hermes. Les discussions auxquelles il répond sur Telegram, Discord et autres ne sont pas listées."
        $0.hermesOff = "Activer cette option ajoute les hooks de l’île à ~/.hermes/config.yaml, à côté des vôtres. Hermes demande ensuite une fois, dans son terminal, avant d’exécuter chacun d’eux."
        $0.hermesWaitingFormat = "Hermes n’a pas encore autorisé %d des hooks de l’île, il les ignore donc. Répondez «\u{00A0}y\u{00A0}» quand hermes demande dans un terminal, ou lancez une fois hermes --accept-hooks."
        $0.hermesApproved = "Hermes exécute les hooks de l’île. Vous pouvez répondre à ses demandes d’autorisation et à ses questions dans l’île."
        $0.agentHintAntigravity = "Hooks dans ~/.gemini/config/hooks.json, à côté des vôtres, pour l’app Antigravity, son IDE et agy. Les sessions montrent ce que son agent exécute\u{00A0}; les approbations restent dans Antigravity, et Ouvrir vous y emmène."
        $0.stepProject = "Projet"
        $0.stepAgent = "Agent"
        $0.stepOptions = "Options"
        $0.stepPrompt = "Prompt"
        $0.stepsLabel = "Étapes"
        $0.stepLabelFormat = "Étape %1$d sur %2$d\u{00A0}: %3$@"
        $0.previousStep = "Retour"
        $0.nextStep = "Suivant"
        $0.rememberedProject = "Démarre comme la dernière fois. Cliquez pour aller au prompt."
        $0.safeCommands = "Commandes sûres"
        $0.safeCommandsHelp = "S’exécutent sans demander, dans cette session uniquement. Tout le reste demande toujours ici."
        $0.safeCountOne = "%d commande sûre"
        $0.safeCountFew = "%d commandes sûres"
        $0.safeCountMany = "%d commandes sûres"
        $0.addCommand = "Ajouter une commande"
        $0.removeCommand = "Retirer"
        $0.commandRefused = "Commandes simples uniquement\u{00A0}: sans guillemets,\u{00A0}; | & > $ ni *."
        $0.replyWarpMultiplexer = "Les réponses atteignent Warp quand la session tourne dans tmux ou zellij"
        $0.unsureNotShownFormat = "Impossible de savoir si l’onglet %@ de cette session est au premier plan, rien n’a donc été tapé"
        $0.unsureSeveralFormat = "Plusieurs onglets %@ ressemblaient à celui de cette session, rien n’a donc été tapé"
        $0.unsureTakenFormat = "Autre chose tourne devant cette session dans son onglet %@, rien n’a donc été tapé"
        $0.replyJetBrainsBridge = "Installez le pont JetBrains pour répondre"
        $0.replyJetBrainsRestartFormat = "Redémarrez %@ pour répondre"
        $0.bridgeSettings = "Réglages"
        $0.jetbrainsTitle = "Pont JetBrains"
        $0.jetbrainsNone = "Aucun IDE JetBrains trouvé"
        $0.jetbrainsHint = "Ouvrir trouve la fenêtre du projet d’une session dans n’importe quel IDE JetBrains. Avec le plugin de pont, il sélectionne aussi l’onglet du terminal, et les réponses y sont tapées. L’IDE charge le plugin à son redémarrage."
        $0.installPlugin = "Installer le plugin"
        $0.updatePlugin = "Mettre à jour le plugin"
        $0.removeBridge = "Retirer"
        $0.jetbrainsRestartFormat = "Redémarrez %@ pour le charger"
        $0.jetbrainsRestartRemovedFormat = "Redémarrez %@ pour le décharger"
        $0.jetbrainsMissing = "Cette version de Openbar n’a pas de pont JetBrains."
        $0.recentShow = "Sessions récentes"
        $0.recentBack = "Sessions en cours"
        $0.recentSearch = "Rechercher"
        $0.recentResume = "Reprendre"
        $0.recentBackground = "Reprendre en arrière-plan"
        $0.recentFork = "Dupliquer"
        $0.recentFolder = "Ouvrir le dossier"
        $0.recentCopy = "Copier la commande de reprise"
        $0.recentCopied = "Copié"
        $0.recentHide = "Masquer"
        $0.recentHidden = "Session masquée"
        $0.recentUndo = "Annuler"
        $0.recentClear = "Vider la liste"
        $0.recentClearConfirmFormat = "Effacer (%d)"
        $0.recentEmptyTitle = "Rien de récent"
        $0.recentEmptyDetail = "Les sessions apparaissent ici quand elles se terminent."
        $0.recentNoMatches = "Aucun résultat"
        $0.recentFinished = "Terminé"
        $0.recentStopped = "Arrêté"
        $0.recentLimit = "Limite atteinte"
        $0.recentLimitResetsFormat = "Limite réinitialisée à %@"
        $0.recentWorktreeGone = "Worktree supprimé"
        $0.recentRecreate = "Recréer"
        $0.recentMainFolder = "Dossier principal"
        $0.recentFolderGone = "Le dossier n’existe plus"
        $0.recentFailed = "Échec"
        $0.recentMore = "Plus"
        $0.recentAskPlaceholder = "Que doit-il faire ensuite\u{00A0}?"
        $0.recentSetting = "Sessions récentes"
        $0.recentSettingHelp = "Les sessions terminées, prêtes à être reprises. Masquer ou effacer une session ne touche jamais aux fichiers de l’agent."
        $0.recentDays = "Conserver"
        $0.recentDaysOne = "%d jour"
        $0.recentDaysFew = "%d jours"
        $0.recentDaysMany = "%d jours"
        $0.running = "En cours"
        $0.runningStop = "Arrêter"
        $0.runningStopHold = "Maintenir pour l’arrêter avec ce qu’il a lancé"
        $0.runningStopFailed = "Impossible de l’arrêter. Maintenez pour réessayer."
        $0.runningOpenPortFormat = "Ouvrir %@ dans le navigateur"
        $0.runningCountFormat = "%d en cours"
        $0.endedMark = "Terminée"
        $0.endedReply = "Son agent s’est arrêté\u{00A0}; ce qu’il a laissé tourner est ci-dessous."
        $0.runningGuess = "Pas sous son agent\u{00A0}: associé par le dossier et l’heure de début de la session. Arrêtez-le là où il tourne."
        $0.asksYou = "A une question"
        $0.shortSummary = "Résumé court"
        $0.shortSummaryCaption = "Une phrase pour chaque tour terminé : ce qui a été fait et ce que la session attend de vous."
        $0.shortSummaryFound = "Quand il y en a un"
        $0.shortSummaryAsk = "Demander à l’agent"
        $0.shortSummaryAskCaption = "Chaque prompt demande aussi à l’agent de finir sa réponse par une ligne pour Openbar. Cela consomme quelques tokens, et la ligne apparaît aussi dans le terminal."
        $0.shortSummaryPreviewsFormat = "Activez d’abord « %@ »."
    }
}
