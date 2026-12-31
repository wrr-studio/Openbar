// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let ptBR = NotchClaudeSessionStrings(
        title: "Sessões",
        summary: "Sessões do Claude Code e do Codex em execução e o que cada uma precisa de você.",
        settingsDescription: "Lê o estado que o Claude Code e o Codex guardam de cada sessão em execução neste Mac. Prompts e respostas não são lidos, a menos que você ative as prévias, e nunca saem do seu Mac.",
        emptyTitle: "Nenhuma sessão em andamento",
        emptyDetail: "Inicie o Claude Code ou o Codex em um terminal ou editor e a sessão aparece aqui.",
        generating: "Trabalhando",
        runningTool: "Em execução",
        waitingPermission: "Precisa de permissão",
        waitingInput: "Precisa de você",
        finished: "Concluída",
        idle: "Ociosa",
        limited: "Limite atingido",
        resumesFormat: "retoma %@",
        limitsSetting: "Mostrar limites do plano",
        limitsSettingHint: "Mostra um limite do Claude, do Codex ou do Grok na faixa quando ele está perto e diz quando continua uma sessão que parou no limite. Com a seção de IA desligada, a ilha continua lendo os limites para isso.",
        allow: "Permitir",
        alwaysAllow: "Sempre",
        alwaysOn: "Sempre: LIGADO",
        alwaysOnHelp: "⌘T. Permite cada pedido desta tarefa do Codex assim que ele chega. Desliga quando a tarefa termina.",
        alwaysOffHelp: "Permitindo cada pedido desta tarefa do Codex. Clique para desligar.",
        cancelAlways: "Cancelar",
        cancelAlwaysHelp: "Parar de permitir automaticamente os pedidos desta tarefa.",
        deny: "Negar",
        plan: "Plano para aprovar",
        approvePlan: "Aprovar",
        keepPlanning: "Continuar planejando",
        planAuto: "Modo automático",
        planAutoHelp: "Aprova o plano e muda para o modo automático, em que um modelo revisor avalia o que o Claude faz em vez de perguntar a você.",
        planAcceptEdits: "Aceitar edições",
        planAcceptEditsHelp: "Aprova o plano e deixa o Claude editar arquivos sem perguntar.",
        planBypass: "Bypass",
        planBypassHelp: "Aprova o plano e ativa bypass permissions, então o Claude não pede nada.",
        planManual: "Manual",
        planManualHelp: "Aprova o plano e faz o Claude perguntar antes de cada edição.",
        answerInTerminal: "Responda esta no terminal.",
        question: "Claude pergunta",
        questionCodex: "Codex pergunta",
        pickAny: "Escolha as que se aplicam",
        ownAnswer: "Ou escreva sua própria resposta…",
        sendAnswer: "Responder",
        skip: "Pular",
        questionHint: "Sua resposta vai direto para o Claude. Return envia o que você escreveu, e ⌘N pula a pergunta.",
        questionHintCodex: "Sua resposta vai direto para o Codex. Return envia o que você escreveu, e ⌘N pula a pergunta.",
        open: "Abrir",
        enlarge: "Ampliar",
        leftRunningFormat: "%d ainda em execução",
        showDetails: "Mostrar detalhes",
        hideDetails: "Ocultar detalhes",
        rename: "Renomear",
        renamePlaceholder: "Nomear esta sessão",
        conversation: "Conversa",
        noMessages: "Nada foi dito ainda.",
        answer: "Resumo",
        showAllFormat: "Mostrar todos os %d",
        showLess: "Mostrar menos",
        shrink: "Reduzir",
        smallerText: "Texto menor",
        largerText: "Texto maior",
        sendShortcut: "⌘↩ envia",
        pasteImages: "⌘V ou arraste para adicionar imagens",
        removeImage: "Remover imagem",
        imageFormat: "Imagem %d",
        imageUnavailable: "Imagem indisponível",
        send: "Enviar",
        replyPlaceholder: "Responder ao Claude…",
        replyPlaceholderCodex: "Responder ao Codex…",
        replyUnavailable: "As respostas ainda não chegam a esta sessão",
        replyUnavailableFormat: "As respostas ainda não funcionam no %@",
        replyKittyRemote: "Ative o controle remoto no kitty.conf para responder",
        openInFormat: "Abrir no %@",
        replyWhileWaiting: "Responda ao prompt primeiro",
        replyWhileDialog: "Feche o diálogo no terminal primeiro",
        tasksFormat: "%1$d de %2$d tarefas",
        subagents: "Subagentes",
        moreSubagentsFormat: "mais %d",
        recentTools: "Recentes",
        lastReply: "Última resposta",
        previewsOff: "Ative as prévias nos Ajustes para ver o que o Claude escreveu.",
        previewsOffCodex: "Ative as prévias nos Ajustes para ver o que o Codex escreveu.",
        permissionNotice: "Precisa de permissão",
        inputNotice: "Esperando por você",
        finishedNotice: "Concluída",
        finishedAfterFormat: "Concluída após %@",
        liveActivity: "Mostrar sessões ao lado da câmera",
        autoExpand: "Abrir a ilha quando uma sessão precisar de você",
        autoExpandHint: "Ela não substitui uma página que você já tenha aberto.",
        waitingSound: "Som quando uma sessão espera",
        waitingSoundHint: "Toca um som curto quando uma sessão pede permissão, faz uma pergunta ou espera você aprovar um plano. Fica em silêncio quando um turno simplesmente termina, quando a ilha já mostra a sessão e quando a aba do terminal da própria sessão está na frente.",
        waitingSoundChoice: "Som",
        playSound: "Reproduzir",
        contentPreview: "Mostrar prévias",
        contentPreviewHint: "Mostra títulos, comandos, nomes de arquivos e a conversa. Eles ficam na memória e são apagados quando você desativa esta opção.",
        hooksTitle: "Hooks do Claude Code",
        hooksHint: "Os hooks permitem que a ilha mostre qual ferramenta está rodando, responda a pedidos de permissão e responda às perguntas do Claude. Eles são adicionados ao settings.json de cada conta do Claude abaixo, ao lado dos seus próprios hooks, depois de um backup. Sem o app aberto, o Claude Code pergunta no terminal como sempre.",
        hooksInstalled: "Instalados",
        hooksMissing: "Não instalados",
        installHooks: "Instalar hooks",
        removeHooks: "Remover hooks",
        hooksFailedFormat: "Não foi possível alterar as configurações: %@",
        shortcutsHint: "⌘Y permite e ⌘N nega, mesmo com outro app na frente.",
        shortcutsHintAlways: "⌘Y permite, ⌘T escolhe Sempre e ⌘N nega, mesmo com outro app na frente.",
        shortcutsHintPlanFormat: "⌘Y aprova com %@ e ⌘N continua planejando, mesmo com outro app na frente.",
        commandCut: "Longo demais para mostrar aqui. Abra o comando inteiro antes de permitir.",
        commandControls: "Tem caracteres invisíveis. Abra o comando inteiro para vê-los antes de permitir.",
        commandIncomplete: "O agente não enviou o comando inteiro, então ele não pode ser permitido aqui. Negue ou responda no agente.",
        commandTooLarge: "Grande demais para abrir aqui, então não pode ser permitido aqui. Negue ou responda no agente.",
        commandOpen: "O comando inteiro. Caracteres invisíveis aparecem como ⟦U+XXXX⟧.",
        showCommand: "Mostrar tudo",
        hideCommand: "Ocultar",
        openingCommand: "Abrindo…",
        commandOpenFailed: "Não foi possível abrir o comando. Permitir continua desativado.",
        shortcutsHintInspect: "⌘N nega. Permitir funciona pelos botões quando o comando inteiro estiver aberto.",
        shortcutsHintDenyOnly: "⌘N nega, mesmo com outro app na frente.",
        sendFailed: "Não foi possível alcançar esse terminal",
        sendWhileWaiting: "Está esperando em um prompt agora. Responda a ele primeiro.",
        sendTypedAsked: "Ela começou a perguntar algo antes. Suas palavras estão no prompt, sem envio.",
        sendTypedNotSent: "Suas palavras estão no prompt, mas não deu para pressionar Return.",
        bridgeTitle: "Extensão do editor",
        bridgeHint: "As respostas para sessões no terminal do VS Code, Cursor, Windsurf ou Antigravity passam por uma pequena extensão incluída neste app. Ela só mostra um terminal ou digita nele quando você pede.",
        codexHint: "Nada para instalar. A ilha conversa com o servidor de app que o Codex roda enquanto está aberto, então aprovações e respostas vão para o próprio Codex, não pelo terminal.",
        codexConnected: "Conectado",
        codexNotRunning: "Inicia com o Codex",
        codexNotFound: "Não encontrado neste Mac",
        installBridge: "Instalar extensão",
        updateBridge: "Atualizar extensão",
        settingsUnreadable: "Não foi possível ler o settings.json, então ele não foi alterado",
        settingsBusy: "O Claude Code não parava de alterar o settings.json",
        settingsNoBackup: "Não foi possível guardar uma cópia do settings.json, então ele não foi alterado",
        bridgeMissing: "A extensão não está no app",
        editorMissingFormat: "%@ não está instalado",
        bridgePackageFailed: "Não foi possível empacotar a extensão",
        bridgeRefusedFormat: "%@ recusou a extensão",
        bridgeNoEditors: "Nenhum VS Code, Cursor, Windsurf ou Antigravity neste Mac",
        openFailed: "Não foi possível encontrar essa janela",
        backgroundMark: "Segundo plano",
        backgroundHelp: "Roda em segundo plano, sem terminal. Abrir conecta um.",
        backgroundStopped: "Parada",
        backgroundFailed: "Falhou",
        backgroundNeedsReply: "Precisa de resposta",
        logs: "Logs",
        logsTitle: "Saída recente",
        logsEmpty: "Nada impresso ainda",
        logsGone: "Uma sessão parada não guarda saída. Abra-a para trazê-la de volta.",
        stopSession: "Parar",
        stopConfirm: "Parar esta sessão? A conversa é mantida, e Abrir a traz de volta.",
        removeSession: "Remover",
        removeConfirm: "Remover esta sessão de vez? O Claude Code a apaga, e também a worktree quando for seguro.",
        keepSession: "Manter",
        replyEnded: "Abra esta sessão para continuá-la",
        commandFailed: "O Claude Code não conseguiu fazer isso",
        newSession: "Nova sessão",
        chooseFolder: "Pasta",
        browseFolder: "Procurar…",
        noRecentFolders: "Nenhum projeto recente ainda",
        firstPrompt: "Primeiro prompt (opcional)",
        firstPromptRequired: "Primeiro prompt",
        runInBackground: "Segundo plano",
        runInTerminal: "Terminal",
        backgroundOffHelp: "O Agent View está desligado no Claude Code, então as sessões só podem começar em um terminal.",
        startSession: "Iniciar",
        folderNotTrusted: "O Claude Code ainda não confia nesta pasta. Inicie-o nela uma vez em um terminal e responda sim.",
        folderInUse: "%@ está usando esta pasta, então esta sessão terá sua própria cópia.",
        folderInUseHelp: "A cópia é uma worktree do git, assim os dois agentes não alteram os arquivos um do outro. Alterações sem commit ficam na pasta.",
        ownCopy: "Cópia própria",
        folderShared: "Esta sessão divide a pasta com %@.",
        shareFolder: "Dividir a pasta",
        separateFolder: "Usar uma cópia",
        worktreeFailed: "Não foi possível criar uma worktree",
        worktreeMark: "Worktree",
        openWorktree: "Abrir pasta",
        copyBranch: "Copiar branch",
        branchCopied: "Copiado",
        removeWorktree: "Remover worktree",
        removeWorktreeConfirm: "Remover esta worktree? A branch dela continua, com os commits que tiver.",
        worktreeUnsaved: "Esta worktree tem mudanças não salvas. Remover mesmo assim?",
        removeAnyway: "Remover mesmo assim",
        agentPicker: "Agente",
        modelPicker: "Modelo",
        defaultModel: "Padrão",
        effortPicker: "Esforço",
        defaultEffort: "Padrão",
        backgroundNeedsPrompt: "Em segundo plano, uma sessão precisa de um primeiro prompt.",
        codexNotStarted: "O servidor em segundo plano do Codex não iniciou. Tente no Terminal.",
        codexFailed: "O Codex não conseguiu iniciar a sessão",
        background: "Em segundo plano",
        buddies: "Um companheiro para cada sessão",
        buddiesHint: "Cada sessão e subagente ganha seu próprio companheiro, vestido ao acaso: o Clawd para o Claude Code, um robozinho para o Codex. Clique em um na página da sessão para trocar a roupa.",
        wardrobe: "Guarda-roupa",
        dressUp: "Trocar roupa",
        dressUpFormat: "Trocar a roupa de %@",
        surpriseMe: "Me surpreenda",
        ownOutfit: "Voltar à roupa original",
        goToSession: "Ir para a sessão",
        shellTitle: "Carapaça",
        hatTitle: "Chapéu",
        eyewearTitle: "Óculos e máscaras",
        extrasTitle: "Acessórios",
        nothing: "Nenhum",
        shells: [
            .amber: "Âmbar",
            .clay: "Argila",
            .coral: "Coral",
            .iris: "Íris",
            .midnight: "Meia-noite",
            .mint: "Menta",
            .moss: "Musgo",
            .orchid: "Orquídea",
            .rose: "Rosa",
            .sky: "Céu",
            .teal: "Verde-azulado",
        ],
        hats: [
            .beanie: "Gorro",
            .beret: "Boina",
            .bowEars: "Orelhas de rato com laço",
            .cap: "Boné",
            .chef: "Chapéu de chef",
            .crown: "Coroa",
            .doomHood: "Capuz do Doutor Destino",
            .lokiHorns: "Chifres do Loki",
            .mouseEars: "Orelhas de rato",
            .party: "Chapéu de festa",
            .propeller: "Boné com hélice",
            .sorcererHat: "Chapéu de feiticeiro",
            .santaHat: "Gorro de Papai Noel",
            .pirateHat: "Chapéu de pirata",
            .cowboyHat: "Chapéu de caubói",
            .graduationCap: "Capelo",
            .halo: "Auréola",
            .bunnyEars: "Orelhas de coelho",
            .elfHat: "Gorro de duende",
            .antlers: "Chifres de rena",
            .earmuffs: "Protetores de orelha",
            .treeHat: "Árvore de Natal",
            .snowPile: "Monte de neve",
            .thorHelmet: "Capacete do Thor",
            .topHat: "Cartola",
            .wonderTiara: "Tiara da Mulher-Maravilha",
        ],
        eyewears: [
            .anaglyph: "Óculos 3D",
            .batmanMask: "Máscara do Batman",
            .blackPantherMask: "Máscara do Pantera Negra",
            .captainMask: "Máscara do Capitão América",
            .daredevilMask: "Máscara do Demolidor",
            .deadpoolMask: "Máscara do Deadpool",
            .doomMask: "Máscara do Doutor Destino",
            .flashMask: "Máscara do Flash",
            .glasses: "Óculos",
            .greenLanternMask: "Máscara do Lanterna Verde",
            .ironManMask: "Máscara do Homem de Ferro",
            .monocle: "Monóculo",
            .robinMask: "Máscara do Robin",
            .heartGlasses: "Óculos de coração",
            .catEyeGlasses: "Óculos gatinho",
            .pixelShades: "Óculos de sol pixelados",
            .skiGoggles: "Óculos de esqui",
            .eyePatch: "Tapa-olho",
            .redNose: "Nariz vermelho",
            .whiteBeard: "Barba branca",
            .round: "Óculos redondos",
            .shades: "Óculos de sol",
            .spiderManMask: "Máscara do Homem-Aranha",
            .starLordMask: "Máscara do Senhor das Estrelas",
            .venomMask: "Máscara do Venom",
            .wolverineMask: "Máscara do Wolverine",
        ],
        extras: [
            .aquamanTrident: "Tridente do Aquaman",
            .batarang: "Batarangue do Batman",
            .batmanCape: "Capa do Batman",
            .bow: "Laço",
            .bowTie: "Gravata-borboleta",
            .captainShield: "Escudo do Capitão América",
            .coffee: "Café",
            .doomCape: "Capa do Doutor Destino",
            .fairyWand: "Varinha de fada",
            .flashEmblem: "Raio do Flash",
            .flower: "Flor",
            .hawkeyeBow: "Arco do Gavião Arqueiro",
            .headphones: "Fones de ouvido",
            .ironReactor: "Reator arc do Homem de Ferro",
            .lanternEmblem: "Emblema do Lanterna Verde",
            .lanternRing: "Anel do Lanterna Verde",
            .magicLamp: "Lâmpada mágica",
            .balloon: "Balão",
            .iceCream: "Sorvete",
            .candyCane: "Bengala doce",
            .lollipop: "Pirulito",
            .giftBox: "Presente",
            .pizza: "Fatia de pizza",
            .stringLights: "Cordão de luzes",
            .cocoa: "Chocolate quente",
            .snowball: "Bola de neve",
            .sparkler: "Vela estrelinha",
            .mjolnir: "Thor / Mjolnir",
            .scarf: "Cachecol",
            .strangeCape: "Manto do Doutor Estranho",
            .strangeSpell: "Feitiço do Doutor Estranho",
            .supermanCape: "Capa do Superman",
            .supermanEmblem: "Emblema do Superman",
            .thorCape: "Capa do Thor",
            .webShooter: "Teia do Homem-Aranha",
            .wolverineClaws: "Garras do Wolverine",
        ]
    ).with {
        $0.language = .ptBR
        $0.progressStyle = "Progresso das tarefas"
        $0.progressStyleHint = "Como a lista de tarefas de uma sessão aparece na linha dela."
        $0.progressRing = "Anel"
        $0.progressDots = "Pontos"
        $0.progressBar = "Barra"
        $0.awayCard = "Enquanto você estava fora"
        $0.awayCardHint = "Ao voltar da tela de bloqueio ou de uma pausa, um cartão mostra o que suas sessões fizeram."
        $0.awayMinutes = "Pausa após"
        $0.autoExpandOpeningHint = "Com esta opção desligada, as sessões só mostram um aviso, incluindo o cartão “Enquanto você estava fora”. A ilha abre quando você clica nela."
        $0.contextUse = "Mostrar o uso do contexto"
        $0.contextUseHint = "Um pequeno anel em cada sessão mostra o quanto a conversa está cheia e fica âmbar e depois vermelho antes de o agente compactá-la."
        $0.contextLabel = "Contexto"
        $0.contextFullFormat = "Contexto %d%% cheio"
        $0.contextSoonFormat = "%@ vai compactar esta conversa em breve"
        $0.compactedAtFormat = "Compactada às %@"
        $0.teamTitle = "Equipe"
        $0.teamTasksTitle = "Tarefas"
        $0.teamWorking = "Trabalhando"
        $0.teamIdle = "Ocioso"
        $0.teamWaiting = "Precisa de você"
        $0.teamFailed = "Falhou"
        $0.teamShutDown = "Encerrado"
        $0.teamTasksFormat = "Equipe · %1$d de %2$d tarefas"
        $0.teamMembersOne = "Equipe · %d colega"
        $0.teamMembersFew = "Equipe · %d colegas"
        $0.teamMembersMany = "Equipe · %d colegas"
        $0.teamAsksFormat = "Pede para usar %@"
        $0.teamFailedDetail = "Parou por um erro"
        $0.teamShutDownDetail = "Saiu da equipe"
        $0.teamFree = "Esperando uma tarefa"
        $0.teamBusy = "Ocupado"
        $0.teamAskerAfter = " pergunta"
        $0.teamWantsToRunFormat = "%1$@ quer executar %2$@"
        $0.teamAnswerInLead = "Responda no terminal do líder."
        $0.teamReplyLeadOnly = "Para falar com um colega dentro do líder, responda ao líder."
        $0.teamReplyToFormat = "Responder a %@…"
        $0.teamOpenPaneFormat = "Abrir o painel de %@"
        $0.teamReplyFailed = "Não foi possível alcançar o painel"
        $0.teamUnowned = "Ninguém ainda"
        $0.teamSend = "Enviar"
        $0.hooksTeamEvents = "Também escuta equipes de agentes: TeammateIdle, TaskCreated e TaskCompleted. O Openbar deixa cada um passar."
        $0.stop = "Parar"
        $0.stopHold = "Segure para parar este turno"
        $0.stoppedByYou = "Parada por você"
        $0.compact = "Compactar"
        $0.compactInstructions = "O que manter no resumo (opcional)"
        $0.stopFailed = "Não foi possível alcançar a sessão. Faça isso no terminal dela."
        $0.stopInTerminal = "Pare no terminal da sessão"
        $0.quietMenu = "Silenciar ou ocultar"
        $0.quietMute = "Silenciar"
        $0.quietUnmute = "Reativar som"
        $0.quietHide = "Ocultar"
        $0.quietUnhide = "Mostrar de novo"
        $0.quietMuteFolder = "Silenciar esta pasta"
        $0.quietUnmuteFolder = "Reativar som desta pasta"
        $0.quietHideFolder = "Ocultar esta pasta"
        $0.quietUnhideFolder = "Parar de ocultar esta pasta"
        $0.quietMuted = "Silenciada"
        $0.quietMutedByFolder = "Silenciada com a pasta"
        $0.quietHidden = "Oculta"
        $0.quietShowHidden = "Mostrar"
        $0.quietHideAgain = "Ocultar de novo"
        $0.quietHiddenCountFormat = "Ocultas: %d"
        $0.noticeFromFormat = "Aviso de %@"
        $0.questionFromFormat = "Pergunta de %@"
        $0.noticeNow = "agora"
        $0.noticeDismiss = "Dispensar"
        $0.noticeYes = "Sim"
        $0.noticeNo = "Não"
        $0.noticeLeftFormat = "Restam %@"
        $0.cliTitle = "Ferramenta de linha de comando"
        $0.cliCaption = "Scripts e agentes podem publicar avisos e fazer perguntas aqui com openbar notify, openbar ask e openbar mcp."
        $0.cliInstall = "Instalar"
        $0.cliUninstall = "Desinstalar"
        $0.cliNotInstalled = "Não instalada"
        $0.cliInstalledFormat = "Instalada em %@"
        $0.cliOccupiedFormat = "Já existe outra coisa em %@"
        $0.cliCancelled = "Cancelado"
        $0.cliFailedFormat = "Não foi possível concluir: %@"
        $0.cliMissing = "Esta cópia do Openbar não tem a ferramenta de linha de comando."
        $0.cliDocs = "Como funciona"
        $0.quietFolders = "Pastas silenciadas e ocultas"
        $0.quietFoldersCaption = "Uma pasta vale também para as subpastas e as worktrees do git dela. Sessões silenciadas ficam na lista sem sons, ilha ou lembretes. As ocultas saem da lista, e os pedidos de permissão delas vão para o terminal."
        $0.quietFoldersEmpty = "Nenhuma pasta ainda. Use Silenciar esta pasta no menu de uma sessão ou adicione uma abaixo."
        $0.quietAddFolder = "Adicionar pasta…"
        $0.quietRemove = "Remover pasta"
        $0.quietHours = "Horário de silêncio"
        $0.quietHoursCaption = "Sem sons, e a ilha não abre sozinha. As sessões continuam atualizando na lista, e os lembretes esperam."
        $0.quietFrom = "De"
        $0.quietTo = "Até"
        $0.quietDays = "Dias"
        $0.quietAsksThrough = "Deixar passar pedidos de permissão"
        $0.quietAsksThroughCaption = "Um agente bloqueado esperando por você ainda abre a ilha. Turnos concluídos e perguntas continuam em silêncio."
        $0.quietFocus = "Também com o Foco ativado"
        $0.quietFocusCaption = "Usa a mesma detecção dos lembretes. Sem Acessibilidade, só o horário conta."
        $0.detachedAttach = "Anexar"
        $0.detachedMark = "desanexada"
        $0.detachedHelpFormat = "Nenhum terminal mostra esta sessão do %@. Anexar a abre em uma nova janela."
        $0.attachFailed = "Não foi possível abrir um terminal"
        $0.inMultiplexerFormat = "Em um painel do %@"
        $0.awayWaiting = "esperando por você"
        $0.awayError = "parou por um erro"
        $0.awayLimited = "atingiu um limite"
        $0.awayFinished = "terminou"
        $0.awayWorking = "ainda trabalhando"
        $0.awayClose = "Fechar"
        $0.minutesFormat = "%d min"
        $0.hoursMinutesFormat = "%1$dh %2$dmin"
        $0.awayFilesFormat = "Arquivos alterados: %d"
        $0.handoff = "Entrega"
        $0.handoffWholeSession = "Sessão inteira"
        $0.handoffNothingChecked = "Nada verificado"
        $0.handoffTurnChanges = "Mudanças neste turno"
        $0.handoffBack = "Voltar"
        $0.handoffOpenTask = "Uma tarefa ainda não concluída"
        $0.handoffPassed = "com sucesso"
        $0.handoffFailed = "com falha"
        $0.handoffUnknown = "sem resultado conhecido"
        $0.handoffRunning = "em execução"
        $0.handoffFilesOne = "%d arquivo"
        $0.handoffFilesFew = "%d arquivos"
        $0.handoffFilesMany = "%d arquivos"
        $0.handoffOpenFormat = "%d em aberto"
        $0.checkTests = "Testes"
        $0.checkBuild = "Build"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Tipos"
        $0.checkFormat = "Formatação"
        $0.handoffCheckFailedFormat = "%@ com falha"
        $0.groupSessions = "Agrupar sessões"
        $0.groupNone = "Lista única"
        $0.groupByProject = "Por projeto"
        $0.groupByAgent = "Por agente"
        $0.groupingSetting = "Agrupar a lista"
        $0.groupingSettingHint = "As sessões de um projeto ou de um agente ficam juntas sob um cabeçalho que você pode recolher."
        $0.groupFolded = "Recolhido"
        $0.groupOpen = "Aberto"
        $0.groupOpenHint = "Mostra as sessões do grupo."
        $0.groupFoldHint = "Oculta as sessões do grupo."
        $0.groupCountFormat = "Sessões: %d"
        $0.groupWaitingFormat = "Esperando você: %d"
        $0.remindersSetting = "Lembrar-me"
        $0.remindersSettingHint = "Quando uma sessão espera e ninguém reage, a ilha abre nela de novo e toca o som dela. Não enquanto a aba do terminal dela estiver na frente ou a tela estiver bloqueada."
        $0.remindPermission = "Permissão sem resposta"
        $0.remindQuestion = "Pergunta sem resposta"
        $0.remindFinished = "Turno concluído que ninguém viu"
        $0.remindAfter = "Lembrar após"
        $0.remindEvery = "Lembrar de novo"
        $0.remindOnce = "Uma vez"
        $0.remindEveryFormat = "A cada %d min"
        $0.remindDuringFocus = "Também durante o Foco"
        $0.remindDuringFocusHint = "Lembra mesmo com o Foco ou o Não Perturbe ativado. Caso contrário, o lembrete espera até ele terminar."
        $0.reminderStill = "Ainda aguardando"
        $0.reminderTitleFormat = "Sessões aguardando: %d"
        $0.placementSetting = "Mostrar sessões em"
        $0.placementSettingHint = "As sessões aparecem na ilha, em um painel sob o próprio ícone na barra de menus ou nos dois. A barra de menus funciona mesmo com a ilha desligada."
        $0.placementIsland = "Ilha"
        $0.placementMenuBar = "Barra de menus"
        $0.placementBoth = "Ambas"
        $0.menuBarOpens = "Abrir o painel quando uma sessão precisar de você"
        $0.menuBarOpensHint = "Só quando você estiver na área de trabalho ou no Openbar, como faz a ilha. Caso contrário, o ícone pulsa e o pedido espera."
        $0.menuBarItemName = "Sessões do Openbar"
        $0.menuBarWaitingNone = "Nada está esperando por você"
        $0.menuBarWaitingOne = "%d sessão está esperando por você"
        $0.menuBarWaitingFew = "%d sessões estão esperando por você"
        $0.menuBarWaitingMany = "%d sessões estão esperando por você"
        $0.menuBarOpenSessions = "Abrir Sessões"
        $0.menuBarOpenAsk = "Abrir"
        $0.menuBarSettings = "Ajustes de Sessões…"
        $0.menuBarAsksAction = "Mostrar pedidos em espera"
        $0.menuBarAnnouncementFormat = "%@ precisa de você"
        $0.queueTitleFormat = "%d aguardando"
        $0.allowAll = "Permitir todos"
        $0.allowAllHelp = "Permite os pedidos que parecem seguros. Os outros ficam aqui para você."
        $0.batchApprovals = "Aprovações em lote recentes"
        $0.batchApprovalsHint = "Cada pedido que Permitir todos deixou passar na fila, do mais novo para o mais antigo, com o comando inteiro ou os caminhos dos arquivos. Pedidos que você permitiu um por um não aparecem. Os últimos 500 ficam neste Mac."
        $0.batchApprovalsEmpty = "Nada passou pelo Permitir todos ainda."
        $0.batchApprovalsClear = "Limpar"
        $0.batchApprovalsCountFormat = "Permitidos: %d"
        $0.queueHeldBackFormat = "Ficam para você: %d"
        $0.queueReview = "Revisar"
        $0.queueOpenHelp = "Abrir este pedido na página da sessão"
        $0.riskUnassessed = "Ainda não verificado"
        $0.riskRule = "Suas configurações pedem confirmação"
        $0.riskDeletes = "Apaga arquivos"
        $0.riskOutside = "Fora do projeto"
        $0.riskNetwork = "Usa a rede"
        $0.riskSystem = "Altera o sistema"
        $0.riskRunsCode = "Executa código que ele compila"
        $0.riskUnfamiliar = "Ferramenta desconhecida"
        $0.autoMark = "auto"
        $0.autoMarkHelpCodex = "O Codex roda aqui com aprovações desligadas. A ilha deixa passar os pedidos de permissão dele e continua trazendo as perguntas para você."
        $0.autoMarkHelpClaude = "O Claude Code roda aqui com bypass permissions. A ilha deixa passar os pedidos de permissão dele e continua trazendo as perguntas para você."
        $0.letThroughTitle = "Liberados"
        $0.letThroughAlways = "Sempre prosseguir"
        $0.moreLetThroughFormat = "mais %d"
        $0.rulesTitle = "Regras"
        $0.rulesCaption = "Permita, pergunte ou negue o que qualquer agente pedir, antes de aparecer um cartão. Negar vence Permitir, e um comando encadeado ou redirecionado nunca corresponde a Permitir. As regras ficam no Openbar e não mudam os ajustes de nenhum agente."
        $0.rulesEmpty = "Nenhuma regra ainda."
        $0.ruleNew = "Nova regra"
        $0.ruleAdd = "Adicionar regra"
        $0.ruleRemove = "Remover regra"
        $0.ruleFolder = "Pasta"
        $0.ruleAgents = "Agentes"
        $0.ruleAllProjects = "Todos os projetos"
        $0.ruleAllAgents = "Todos os agentes"
        $0.ruleOutside = "Só fora do projeto"
        $0.ruleRefused = "Só palavras simples: sem ; | & > < $, aspas ou parênteses."
        $0.ruleActionLabel = "Ação"
        $0.ruleWhat = "Corresponde a"
        $0.makeRule = "Criar uma regra…"
        $0.byRuleTitle = "Por regra"
        $0.ruleAllow = "Permitir"
        $0.ruleAsk = "Perguntar"
        $0.ruleDeny = "Negar"
        $0.ruleCommand = "Comando"
        $0.ruleEdit = "Edição de arquivo"
        $0.ruleTool = "Ferramenta"
        $0.rulePatternCommand = "Primeiras palavras, como npm test"
        $0.rulePatternEdit = "Arquivo ou pasta, como src ou *.env"
        $0.rulePatternTool = "Nome da ferramenta, como WebFetch"
        $0.allowedByRuleFormat = "Permitido por regra: %@"
        $0.deniedByRuleFormat = "Negado por regra: %@"
        $0.continueAtFormat = "Continuar às %@"
        $0.continueTitle = "Continuar após o limite"
        $0.continueSwitch = "Continuar sozinha"
        $0.continueInFormat = "Continua em %@"
        $0.continueSending = "Continuando…"
        $0.continuedFormat = "Continuou às %@."
        $0.continuedLateFormat = "Continuou atrasada, às %@: o computador estava em repouso na redefinição."
        $0.continueGaveUp = "Atingiu o limite de novo logo em seguida, então o Openbar parou de tentar."
        $0.continueFailed = "O Openbar não conseguiu digitar na sessão."
        $0.continueAfterLimitSetting = "Continuar quando o limite for redefinido"
        $0.continueAfterLimitCaption = "Quando uma sessão para no limite do plano, o Openbar digita uma resposta um minuto após a redefinição."
        $0.continueAfterLimitOff = "Desativado"
        $0.continueAfterLimitAsk = "Perguntar em cada sessão"
        $0.continueAfterLimitAlways = "Sempre"
        $0.continueAfterLimitText = "Resposta"
        $0.continueAfterLimitTextCaption = "O que o Openbar digita na sessão."
        $0.laterStartNow = "Iniciar agora"
        $0.laterStartAt = "Iniciar às…"
        $0.laterToday = "Hoje"
        $0.laterTomorrow = "Amanhã"
        $0.laterLimitReset = "Quando meu limite reiniciar"
        $0.laterHour = "Hora"
        $0.laterMinute = "Minuto"
        $0.laterScheduleFormat = "Iniciar às %@"
        $0.laterCancel = "Cancelar"
        $0.laterPast = "Esse horário já passou."
        $0.laterFull = "O Openbar não comporta mais sessões agendadas."
        $0.scheduledTitle = "Agendadas"
        $0.scheduledInFormat = "em %@"
        $0.scheduledAtResetFormat = "Quando o limite reiniciar, %@"
        $0.scheduledMissedFormat = "Perdida às %@"
        $0.scheduledMissedHelp = "O Openbar estava fechado ou o computador em repouso nesse horário."
        $0.scheduledFailedFormat = "Não iniciou: %@"
        $0.scheduledStarting = "Iniciando…"
        $0.scheduledNoPrompt = "Sem primeiro prompt"
        $0.scheduledEdit = "Editar"
        $0.scheduledSkip = "Pular"
        $0.scheduledSave = "Salvar"
        $0.scheduledCountFormat = "%@ agendadas"
        $0.worktreeCopyFiles = "Arquivos copiados"
        $0.worktreeCopyFilesHelp = "Cada novo worktree deste repositório recebe uma cópia destes arquivos ignorados."
        $0.worktreeCopyFilesNone = "Arquivos ignorados como .env ficam fora do worktree se você não os adicionar."
        $0.worktreeCopyFilesNoMatch = "Nenhum arquivo ignorado corresponde a estes padrões."
        $0.worktreeCopyShared = "Do .worktreeinclude no repositório"
        $0.worktreeCopyAdd = "Adicionar um arquivo ou padrão"
        $0.worktreeCopyRemoveFormat = "Parar de copiar %@"
        $0.worktreeCopyRefused = "Use um caminho ou padrão dentro do repositório."
        $0.worktreeSetupCommand = "Comando de preparação"
        $0.worktreeSetupCommandHelp = "Roda em cada novo worktree antes de o agente começar."
        $0.worktreeSetupFromFormat = "Sugerido por %@"
        $0.worktreeSetupClaudeHook = "Um hook WorktreeCreate cria os worktrees do Claude Code aqui, então estes ajustes não se aplicam."
        $0.worktreeSettingUpTitle = "Preparando"
        $0.worktreeSettingUpFormat = "Preparando: %@"
        $0.worktreeSetupFailedCodeFormat = "A preparação falhou com o código %@"
        $0.worktreeSetupFailed = "A preparação parou antes do fim"
        $0.worktreeSetupNotRun = "Não foi possível iniciar o comando de preparação"
        $0.worktreeSetupInterrupted = "O Openbar foi fechado durante a preparação"
        $0.worktreeSetupCopyFailed = "Alguns arquivos não puderam ser copiados"
        $0.worktreeSetupStartAnyway = "Iniciar mesmo assim"
        $0.worktreeSetupTryAgain = "Tentar de novo"
        $0.worktreeSetupCopiedFormat = "Copiados: %@"
        $0.worktreeSetupMissedFormat = "Não copiados: %@"
        $0.worktreeSetupOutput = "Saída da preparação"
        $0.sendWhenDone = "Enviar ao terminar"
        $0.queuedTitle = "Entra quando terminar"
        $0.queuedSending = "Enviando…"
        $0.queuedRemove = "Remover"
        $0.unsentTitle = "Prompts não enviados"
        $0.unsentEnded = "A sessão terminou antes do envio."
        $0.unsentFailed = "O Openbar não conseguiu enviar."
        $0.unsentCopy = "Copiar"
        $0.unsentCopied = "Copiado"
        $0.autoModeSetting = "Deixar sessões em modo automático rodarem sem a ilha"
        $0.autoModeSettingHint = "Uma sessão iniciada no modo sem perguntas do agente nunca espera na ilha: o Claude Code com bypass permissions, o Codex com aprovações desligadas (yolo), o Grok CLI em always-approve. Os pedidos dela seguem na hora e ficam listados na página dela. As perguntas continuam chegando para você."
        $0.alwaysProceedSetting = "Sempre prosseguir"
        $0.alwaysProceedSettingHint = "A ilha permite todos os pedidos de permissão dos agentes que você escolher, em qualquer modo, sem perguntar. As perguntas continuam chegando para você."
        $0.alwaysProceedConfirmTitleFormat = "Sempre prosseguir no %@?"
        $0.alwaysProceedConfirmMessageFormat = "A ilha vai permitir todo comando e toda alteração de arquivo que o %@ pedir, em todas as sessões e modos, sem mostrar antes a você. Isso inclui apagar arquivos e acessar a rede. As perguntas continuam chegando para você, e cada pedido que ela permitir fica listado na página da sessão."
        $0.alwaysProceedConfirm = "Sempre prosseguir"
        $0.cancel = "Cancelar"
        $0.alwaysProceedOnWarning = "Ligado: os pedidos deste agente são permitidos sem perguntar."
        $0.waitingMinutesFormat = "aguardando há %d min"
        $0.waitingHoursMinutesFormat = "aguardando há %1$dh %2$dmin"
        $0.diffNewFile = "Arquivo novo"
        $0.diffDeletedFile = "Apaga o arquivo"
        $0.diffReplacesFile = "Substitui o arquivo inteiro"
        $0.diffNewCell = "Célula nova"
        $0.diffDeletedCell = "Apaga a célula"
        $0.diffEveryMatch = "Todas as ocorrências"
        $0.diffCellFormat = "Célula %@"
        $0.diffPlacesFormat = "Ocorrências: %d"
        $0.diffMovesToFormat = "Move para %@"
        $0.diffMoreLinesOne = "… mais %d linha"
        $0.diffMoreLinesFew = "… mais %d linhas"
        $0.diffMoreLinesMany = "… mais %d linhas"
        $0.diffHiddenLinesOne = "%d linha sem alteração"
        $0.diffHiddenLinesFew = "%d linhas sem alteração"
        $0.diffHiddenLinesMany = "%d linhas sem alteração"
        $0.diffShowLine = "Mostrar a linha"
        $0.diffShowAllOne = "Mostrar %d linha"
        $0.diffShowAllFew = "Mostrar todas as %d linhas"
        $0.diffShowAllMany = "Mostrar todas as %d linhas"
        $0.diffShowBelowFormat = "Mostrar mais %d linhas abaixo"
        $0.diffShowAboveFormat = "Mostrar mais %d linhas acima"
        $0.diffCountsFormat = "Adicionadas: %1$d, removidas: %2$d"
        $0.diffAdded = "Adicionada"
        $0.diffRemoved = "Removida"
        $0.diffUnchanged = "Sem alteração"
        $0.diffLineFormat = "%1$@, linha %2$d"
        $0.answerInAgentFormat = "Responda esta no %@."
        $0.onlyAgentAnswersFormat = "Só o %@ pode responder a esta."
        $0.originHelpCowork = "Uma sessão do Cowork no Claude Desktop"
        $0.originHelpDesktop = "Uma sessão na aba Code do Claude Desktop"
        $0.claudeDesktopCodeTab = "Sessões da aba Code"
        $0.claudeDesktopCodeTabHint = "Sessões da aba Code do Claude Desktop, com a etiqueta Desktop. Elas chegam pelos hooks do Claude Code, então as permissões podem ser respondidas na ilha."
        $0.claudeDesktopCowork = "Ler sessões do Cowork"
        $0.claudeDesktopCoworkHint = "Lê, sem alterar, os arquivos de sessão que o Claude Desktop guarda para o Cowork, para listar as sessões ativas nos últimos minutos. O Cowork pergunta e recebe respostas só no Claude Desktop."
        $0.replyInAgentFormat = "Responder no %@"
        $0.agentHooksOutdated = "Precisa de atualização"
        $0.tryAgain = "Tentar de novo"
        $0.agentOff = "Desligado"
        $0.agentTurningOff = "Desligando…"
        $0.agentConnected = "Conectado"
        $0.agentConnectedNotFound = "Conectado, não encontrado neste Mac"
        $0.agentUpdating = "Atualizando…"
        $0.agentConnecting = "Conectando…"
        $0.opensInTerminalFormat = "%@ abre em um terminal, com seu primeiro prompt."
        $0.agentHooksUnreadable = "Não foi possível ler as configurações dele"
        $0.agentsTitle = "Mais agentes"
        $0.agentsHint = "Cada agente instalado neste Mac é conectado separadamente: a ilha adiciona os hooks ou o plugin dele ao lado dos seus, depois de um backup. Desligar um agente remove só o que a ilha adicionou."
        $0.agentHintGemini = "Hooks em ~/.gemini/settings.json, ao lado dos seus. As sessões mostram o que roda e quando o Gemini CLI espera por você. Permitir, Sempre e Negar pressionam as teclas do prompt dele onde o terminal dele as aceita (Gemini CLI 0.66 ou posterior); nos outros casos, você responde no Gemini CLI. As respostas são digitadas no terminal dele."
        $0.agentHintCopilot = "Um arquivo de hooks da própria ilha em ~/.copilot/hooks. As sessões mostram o que roda e quando o Copilot CLI espera por você. Permitir, Sempre e Negar pressionam as teclas do prompt dele onde o terminal dele as aceita (Copilot CLI 1.0.105 ou posterior); nos outros casos, você responde no Copilot CLI. As respostas são digitadas no terminal dele."
        $0.agentHintOpenCode = "Um plugin da própria ilha em ~/.config/opencode/plugins. Ele mostra o que cada sessão faz e deixa você permitir ou negar os pedidos de permissão do OpenCode e enviar respostas pela ilha."
        $0.agentHintCursor = "Hooks em ~/.cursor/hooks.json, ao lado dos seus, para o agente do Cursor e o cursor-agent. As aprovações ficam no Cursor; Abrir leva você até lá."
        $0.agentHintPi = "Uma extensão da própria ilha em ~/.pi/agent/extensions. Ela mostra o que cada sessão faz e envia respostas pela ilha; o Pi não pede permissões, e um diálogo aberto por outra extensão é respondido no Pi."
        $0.agentHintVibe = "Hooks em ~/.vibe/hooks.toml, depois dos seus. As sessões mostram o que roda e quando o Mistral Vibe espera por você. Nas iniciadas com Nova sessão, as aprovações e perguntas dele são respondidas aqui, pelo servidor de app do Vibe; nas que você mesmo inicia, você responde no terminal, e as respostas são digitadas lá."
        $0.agentHintDevin = "Hooks em ~/.config/devin/config.json, ao lado dos seus. As sessões mostram o que roda e quando o Devin CLI espera por você; você responde aos pedidos de permissão dele no terminal, e as respostas são digitadas lá."
        $0.agentHintGrok = "Hooks em um arquivo da própria ilha em ~/.grok/hooks. As sessões mostram o que roda e quando o Grok CLI espera por você. Permitir e Negar pressionam Return ou Ctrl-C no prompt dele no Terminal, iTerm2, tmux, zellij, WezTerm ou kitty; nos outros casos, você responde no Grok CLI. As perguntas dele são respondidas lá, e as respostas são digitadas no terminal dele."
        $0.agentHintZCode = "Hooks em ~/.zcode/cli/config.json, ao lado dos seus, para o zcode e o app ZCode. As sessões mostram o que roda e quando o ZCode espera por você. Permitir, Negar e as perguntas dele são respondidos aqui ou no ZCode, o que vier primeiro; as respostas são digitadas no terminal de uma sessão do zcode."
        $0.agentHintQwen = "Hooks em ~/.qwen/settings.json, ao lado dos seus, para o qwen. As sessões mostram o que roda e quando o Qwen Code espera por você. Permitir e Negar são respondidos na ilha, que segura o pedido do Qwen Code até você responder: clique em Abrir para responder no Qwen Code em vez disso. As perguntas e os planos dele também são respondidos na ilha, por teclas digitadas no terminal dele; as respostas também são digitadas lá."
        $0.agentInEditorFormat = "%@ no %@"
        $0.agentHintCline = "Nada é adicionado ao Cline: a ilha lê as sessões que o Cline guarda em ~/.cline, do VS Code (e dos editores baseados nele) e do cline. Na CLI, Aprovar, Negar e as perguntas dele são respondidos na ilha por teclas digitadas no terminal dele ou pelo hub do Cline; as respostas seguem o mesmo caminho. A extensão pergunta no próprio painel, aonde Abrir leva você."
        $0.agentHintKimi = "Hooks em ~/.kimi-code/config.toml, ao lado dos seus, para o kimi, o kimi web e o app Kimi Code. As sessões mostram o que roda e quando o Kimi Code espera por você. Permitir, Sempre, Negar, as perguntas e os planos dele são respondidos na ilha: por teclas digitadas no terminal dele no Terminal, iTerm2, tmux, zellij, WezTerm ou kitty, e pelo próprio servidor do Kimi no kimi web e no app. As respostas seguem o mesmo caminho. O Kimi Code para VS Code pergunta no próprio painel, aonde Abrir leva você."
        $0.agentHintGoose = "Nada é adicionado ao Goose: a ilha lê as sessões que o Goose guarda em ~/.local/share/goose, do goose session, do goose run, do app para desktop e do goose acp no seu editor. Na CLI, Permitir, Sempre e Negar são respondidos na ilha por teclas digitadas no terminal dele, e as respostas seguem o mesmo caminho. O app para desktop e os editores perguntam nas próprias janelas, aonde Abrir leva você."
        $0.agentHintOpenClaw = "Um plugin da própria ilha em ~/.openclaw/extensions, ativado no openclaw.json ao lado das suas configurações. As sessões do openclaw tui, da Control UI e dos seus apps de chat mostram o que roda e quando o OpenClaw espera por você. Permitir, Sempre e Negar são respondidos na ilha para os comandos sobre os quais o OpenClaw pergunta depois que você ativa as aprovações de exec dele, e as respostas vão direto para a sessão."
        $0.agentHintAider = "Nada é adicionado ao Aider: a ilha encontra o aider pelo processo e lê o histórico de chat e o terminal dele. As perguntas de sim/não dele são respondidas na ilha por teclas digitadas no terminal dele no Terminal, iTerm2, tmux, WezTerm ou kitty, onde a ilha consegue ler a pergunta na tela; nos outros casos, você responde no Aider. As respostas também são digitadas lá."
        $0.agentHintAmp = "Um plugin da própria ilha em ~/.config/amp/plugins, para o amp e os runners que atendem suas threads do Amp. As threads mostram o que roda e quando o Amp espera por você. Por padrão, o Amp não pergunta nada; o que suas próprias regras ou plugins perguntarem é respondido no Amp, aonde Abrir leva você. As respostas vão direto para a thread."
        $0.agentHintDeepSeek = "Um plugin da própria ilha em ~/.dsh, carregado por uma linha em ~/.dsh/cordis.patch.yml ao lado das suas, para o dsh web, o app DeepSeek Harness, o dsh headless e o dsh acp. As sessões mostram o que roda e quando o DeepSeek Harness espera por você. Permitir, Negar e as perguntas dele são respondidos na ilha ou na própria janela dele, o que vier primeiro, e as respostas vão direto para a sessão. Uma mudança no plugin chega a um dsh já em execução quando ele reinicia."
        $0.agentHintCodeBuddy = "Hooks em ~/.codebuddy/settings.json, ao lado dos seus, para o codebuddy e o CodeBuddy IDE. As sessões mostram o que roda e quando o CodeBuddy espera por você. Permitir e Negar são respondidos na ilha, que segura o pedido do CodeBuddy Code até você responder: clique em Abrir para responder no CodeBuddy em vez disso. As perguntas e os planos dele também são respondidos na ilha, por teclas no iTerm2, tmux, zellij, WezTerm, kitty ou Alacritty; as respostas são digitadas no terminal dele. O IDE pergunta na própria janela."
        $0.agentHintCommandCode = "Um mod da própria ilha em ~/.commandcode/mods, para cmd, cmd -p e cmd acp. As sessões mostram o que roda e quando o Command Code espera por você. Permitir, Negar e as perguntas dele são respondidos na ilha, que segura o pedido do Command Code até você responder: clique em Abrir para responder no Command Code em vez disso. Um plano e as verificações de segurança do Command Code são respondidos no Command Code. As respostas vão direto para a sessão. Uma sessão já em execução carrega o mod quando reinicia."
        $0.agentHintMiniMax = "Hooks em ~/.minimax/hooks.json, ao lado dos seus, para o mcode. As sessões mostram o que roda e quando o MiniMax espera por você. Permitir e Negar são respondidos na ilha por alguns segundos, que é o tempo que o MiniMax espera por um hook; depois disso, o MiniMax pergunta no terminal dele, onde a ilha ainda responde por teclas no iTerm2, tmux, zellij, WezTerm, kitty ou Alacritty. As perguntas e os planos dele são respondidos do mesmo jeito. As respostas são digitadas no terminal dele."
        $0.agentHintMiMo = "Um plugin da própria ilha em ~/.config/mimocode/plugins, para o mimo e o app Xiaomi MiMo, cujo motor é o MiMo Code. As sessões mostram o que roda e quando o MiMo espera por você. Permitir, Negar e as perguntas dele são respondidos na ilha ou no MiMo, o que vier primeiro, e as respostas vão direto para a sessão. O MiMo carrega plugins ao iniciar: depois de Instalar, reinicie uma vez um mimo ou Xiaomi MiMo que já esteja em execução."
        $0.agentHintOhMyPi = "Uma extensão da própria ilha em ~/.omp/agent/extensions, para o omp. As sessões mostram o que roda e quando o Oh My Pi espera por você. Permitir, Negar, os planos e as perguntas dele são respondidos na ilha ou no Oh My Pi, o que vier primeiro; um formulário que a ilha não consegue mostrar, uma verificação de segurança ou uma pasta restrita são respondidos no Oh My Pi. As respostas vão direto para a sessão. Uma sessão já em execução carrega a extensão quando reinicia."
        $0.agentHintQoder = "Hooks em ~/.qoder/settings.json, ao lado dos seus, para o qodercli e o Qoder IDE. As sessões mostram o que roda e quando o Qoder espera por você. Permitir, Negar, Sempre, as perguntas e os planos dele são respondidos na ilha ou no Qoder, o que vier primeiro, e as respostas são digitadas no terminal dele. O IDE pergunta na própria janela. Adicione ~/.qoder-cn ou ~/.qoderwork na página Hooks para o Qoder CN ou o QoderWork."
        $0.agentHintKilo = "Um plugin da própria ilha em ~/.config/kilo, para o kilo, o Kilo Desktop e o Kilo Code no VS Code e no JetBrains, que rodam o kilo por dentro. As sessões mostram o que roda e quando o Kilo espera por você. Permitir, Negar, as perguntas e os planos dele são respondidos na ilha ou no Kilo, o que vier primeiro, e as respostas vão direto para a sessão. O Kilo carrega plugins ao iniciar: depois de Instalar, reinicie uma vez o kilo, o Kilo Desktop ou o editor que já esteja em execução."
        $0.agentHintTrae = "Hooks em ~/.trae/hooks.json, ao lado dos seus, para o TRAE IDE, o modo SOLO dele e a janela Agent dele. O Trae os executa depois que você ativa Settings › Hooks › Global no Trae. As sessões mostram o que roda e quando o Trae espera por você; as aprovações e perguntas dele são respondidas no Trae. Adicione ~/.trae-cn na página Hooks para o TRAE CN."
        $0.agentHintTraeCli = "Hooks em ~/.trae/cli/hooks.json, ao lado dos seus, para o traecli. O TRAE CLI pede uma vez que você confie nos hooks novos: escolha Trust all e continue. As sessões mostram o que roda e quando o TRAE CLI espera por você. Permitir e Negar são respondidos na ilha, que segura o pedido do TRAE CLI até você responder; abra a sessão e ele pergunta no terminal dele. As perguntas e os planos dele são respondidos lá, e as respostas são digitadas nele."
        $0.agentHintKiro = "Um arquivo de hooks da própria ilha em ~/.kiro/hooks, para o kiro-cli. As sessões mostram o que roda e quando o Kiro CLI espera por você. Permitir e Negar são respondidos na ilha, que segura o pedido do Kiro até você responder; abra a sessão e o Kiro pergunta no terminal dele, onde a ilha ainda pode responder por teclas no Terminal, iTerm2, tmux, zellij, WezTerm ou kitty. As respostas também são digitadas lá."
        $0.agentHintDroid = "Hooks em ~/.factory, ao lado dos seus, para o droid. As sessões mostram o que roda e quando o Factory Droid espera por você. Permitir e Negar, as perguntas e as specs dele são respondidos na ilha por teclas digitadas no terminal dele no Terminal, iTerm2, tmux, zellij, WezTerm ou kitty; nos outros casos, você responde no Factory Droid. As respostas também são digitadas lá."
        $0.agentHintHermes = "Hooks em ~/.hermes/config.yaml, ao lado dos seus, para o hermes, a interface de terminal dele e o app dele. O Hermes pede uma vez que você permita cada hook novo: responda y no terminal dele ou rode hermes --accept-hooks uma vez. Até lá, o app e o gateway dele os ignoram. Permitir, Negar e as perguntas dele são respondidos na ilha, na interface de terminal, na interface Ink e no app dele. Uma senha de sudo ainda é digitada no Hermes. Conversas que ele responde no Telegram, Discord e similares não aparecem na lista."
        $0.hermesOff = "Ativar isto adiciona os hooks da ilha ao ~/.hermes/config.yaml, ao lado dos seus. Depois, o Hermes pergunta uma vez, no terminal dele, antes de executar cada um deles."
        $0.hermesWaitingFormat = "O Hermes ainda não permitiu %d dos hooks da ilha, então ele os ignora. Responda y quando o hermes perguntar em um terminal ou rode hermes --accept-hooks uma vez."
        $0.hermesApproved = "O Hermes executa os hooks da ilha. Você pode responder aos pedidos de permissão e às perguntas dele na ilha."
        $0.agentHintAntigravity = "Hooks em ~/.gemini/config/hooks.json, ao lado dos seus, para o app, o IDE e o agy do Antigravity. As sessões mostram o que o agente dele executa; as aprovações ficam no Antigravity, e Abrir leva você até lá."
        $0.stepProject = "Projeto"
        $0.stepAgent = "Agente"
        $0.stepOptions = "Opções"
        $0.stepPrompt = "Prompt"
        $0.stepsLabel = "Etapas"
        $0.stepLabelFormat = "Etapa %1$d de %2$d: %3$@"
        $0.previousStep = "Voltar"
        $0.nextStep = "Avançar"
        $0.rememberedProject = "Começa como da última vez. Clique para ir ao prompt."
        $0.safeCommands = "Comandos seguros"
        $0.safeCommandsHelp = "Rodam sem perguntar, só nesta sessão. Todo o resto continua perguntando aqui."
        $0.safeCountOne = "%d comando seguro"
        $0.safeCountFew = "%d comandos seguros"
        $0.safeCountMany = "%d comandos seguros"
        $0.addCommand = "Adicionar comando"
        $0.removeCommand = "Remover"
        $0.commandRefused = "Só comandos simples: sem aspas, ; | & > $ ou *."
        $0.replyWarpMultiplexer = "As respostas chegam ao Warp quando a sessão roda dentro do tmux ou do zellij"
        $0.unsureNotShownFormat = "Não foi possível confirmar que a aba do %@ desta sessão está na frente, então nada foi digitado"
        $0.unsureSeveralFormat = "Mais de uma aba do %@ parecia ser desta sessão, então nada foi digitado"
        $0.unsureTakenFormat = "Outra coisa está rodando na frente desta sessão na aba do %@ dela, então nada foi digitado"
        $0.replyJetBrainsBridge = "Instale a ponte do JetBrains para responder"
        $0.replyJetBrainsRestartFormat = "Reinicie o %@ para responder"
        $0.bridgeSettings = "Ajustes"
        $0.jetbrainsTitle = "Ponte do JetBrains"
        $0.jetbrainsNone = "Nenhum IDE JetBrains encontrado"
        $0.jetbrainsHint = "Abrir encontra a janela do projeto de uma sessão em qualquer IDE JetBrains. Com o plugin da ponte, ele também seleciona a aba do terminal, e as respostas são digitadas nela. O IDE carrega o plugin quando reinicia."
        $0.installPlugin = "Instalar plugin"
        $0.updatePlugin = "Atualizar plugin"
        $0.removeBridge = "Remover"
        $0.jetbrainsRestartFormat = "Reinicie o %@ para carregá-lo"
        $0.jetbrainsRestartRemovedFormat = "Reinicie o %@ para descarregá-lo"
        $0.jetbrainsMissing = "Esta versão do Openbar não tem a ponte do JetBrains."
        $0.recentShow = "Sessões recentes"
        $0.recentBack = "Sessões em andamento"
        $0.recentSearch = "Buscar"
        $0.recentResume = "Retomar"
        $0.recentBackground = "Retomar em segundo plano"
        $0.recentFork = "Bifurcar"
        $0.recentFolder = "Abrir pasta"
        $0.recentCopy = "Copiar comando para retomar"
        $0.recentCopied = "Copiado"
        $0.recentHide = "Ocultar"
        $0.recentHidden = "Oculta"
        $0.recentUndo = "Desfazer"
        $0.recentClear = "Limpar recentes"
        $0.recentClearConfirmFormat = "Limpar %d"
        $0.recentEmptyTitle = "Nada recente"
        $0.recentEmptyDetail = "As sessões aparecem aqui quando terminam."
        $0.recentNoMatches = "Nenhum resultado"
        $0.recentFinished = "Concluída"
        $0.recentStopped = "Parada"
        $0.recentLimit = "Atingiu o limite"
        $0.recentLimitResetsFormat = "Limite renova: %@"
        $0.recentWorktreeGone = "Worktree removida"
        $0.recentRecreate = "Recriar"
        $0.recentMainFolder = "Pasta principal"
        $0.recentFolderGone = "A pasta não existe mais"
        $0.recentFailed = "Não funcionou"
        $0.recentMore = "Mais"
        $0.recentAskPlaceholder = "O que ele deve fazer agora?"
        $0.recentSetting = "Sessões recentes"
        $0.recentSettingHelp = "Sessões que terminaram, prontas para retomar. Ocultar ou limpar uma nunca mexe nos arquivos do próprio agente."
        $0.recentDays = "Manter por"
        $0.recentDaysOne = "%d dia"
        $0.recentDaysFew = "%d dias"
        $0.recentDaysMany = "%d dias"
        $0.running = "Em execução"
        $0.runningStop = "Parar"
        $0.runningStopHold = "Segure para parar isto e o que ele iniciou"
        $0.runningStopFailed = "Não foi possível parar. Segure para tentar de novo."
        $0.runningOpenPortFormat = "Abrir %@ no navegador"
        $0.runningCountFormat = "%d em execução"
        $0.endedMark = "Encerrada"
        $0.endedReply = "O agente saiu; o que ele deixou em execução está abaixo."
        $0.runningGuess = "Não está sob o agente: associado pela pasta e pelo horário de início da sessão. Pare-o onde ele roda."
        $0.asksYou = "Tem uma pergunta"
        $0.shortSummary = "Resumo curto"
        $0.shortSummaryCaption = "Uma frase para cada turno concluído: o que foi feito e o que a sessão precisa de você."
        $0.shortSummaryFound = "Quando houver"
        $0.shortSummaryAsk = "Pedir ao agente"
        $0.shortSummaryAskCaption = "Cada prompt também pede ao agente que termine a resposta com uma linha para o Openbar. Isso gasta alguns tokens, e a linha também aparece no terminal."
        $0.shortSummaryPreviewsFormat = "Ative primeiro “%@”."
    }
}
