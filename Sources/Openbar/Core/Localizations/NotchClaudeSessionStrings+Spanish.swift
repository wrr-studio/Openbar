// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let es = NotchClaudeSessionStrings(
        title: "Sesiones",
        summary: "Sesiones activas de Claude Code y Codex, y lo que cada una necesita de ti.",
        settingsDescription: "Lee el estado que Claude Code y Codex guardan de cada sesión activa en este Mac. Los prompts y las respuestas solo se leen si activas las vistas previas y nunca salen de tu Mac.",
        emptyTitle: "No hay sesiones en curso",
        emptyDetail: "Inicia Claude Code o Codex en un terminal o editor y la sesión aparecerá aquí.",
        generating: "Trabajando",
        runningTool: "En ejecución",
        waitingPermission: "Necesita permiso",
        waitingInput: "Te necesita",
        finished: "Terminada",
        idle: "Inactiva",
        limited: "Límite alcanzado",
        resumesFormat: "se reanuda %@",
        limitsSetting: "Mostrar límites del plan",
        limitsSettingHint: "Muestra el límite de Claude, Codex o Grok en la franja cuando se acerca e indica cuándo se reanuda una sesión detenida por el límite. La isla sigue leyendo los límites para esto aunque desactives la sección de IA.",
        allow: "Permitir",
        alwaysAllow: "Siempre",
        alwaysOn: "Siempre: ACTIVADO",
        alwaysOnHelp: "⌘T. Permite cada solicitud de esta tarea de Codex al llegar. Se desactiva al terminar la tarea.",
        alwaysOffHelp: "Se permiten todas las solicitudes de esta tarea de Codex. Haz clic para desactivarlo.",
        cancelAlways: "Cancelar",
        cancelAlwaysHelp: "Dejar de permitir automáticamente las solicitudes de esta tarea.",
        deny: "Denegar",
        plan: "Plan por aprobar",
        approvePlan: "Aprobar",
        keepPlanning: "Seguir planificando",
        planAuto: "Modo auto",
        planAutoHelp: "Aprueba el plan y activa el modo auto: un modelo revisor comprueba lo que hace Claude en vez de preguntarte.",
        planAcceptEdits: "Aceptar ediciones",
        planAcceptEditsHelp: "Aprueba el plan y deja que Claude edite archivos sin preguntar.",
        planBypass: "Bypass",
        planBypassHelp: "Aprueba el plan y activa bypass permissions: Claude ya no pide nada.",
        planManual: "Manual",
        planManualHelp: "Aprueba el plan y Claude preguntará antes de cada edición.",
        answerInTerminal: "Responde a esta en el terminal.",
        question: "Claude pregunta",
        questionCodex: "Codex pregunta",
        pickAny: "Elige las que correspondan",
        ownAnswer: "O escribe tu propia respuesta…",
        sendAnswer: "Responder",
        skip: "Omitir",
        questionHint: "Tu respuesta va directa a Claude. Return envía lo que has escrito y ⌘N omite la pregunta.",
        questionHintCodex: "Tu respuesta va directa a Codex. Return envía lo que has escrito y ⌘N omite la pregunta.",
        open: "Abrir",
        enlarge: "Ampliar",
        leftRunningFormat: "%d en ejecución",
        showDetails: "Mostrar detalles",
        hideDetails: "Ocultar detalles",
        rename: "Renombrar",
        renamePlaceholder: "Nombre de la sesión",
        conversation: "Conversación",
        noMessages: "Aún no hay mensajes.",
        answer: "Resumen",
        showAllFormat: "Mostrar todos (%d)",
        showLess: "Mostrar menos",
        shrink: "Reducir",
        smallerText: "Texto más pequeño",
        largerText: "Texto más grande",
        sendShortcut: "⌘↩ envía",
        pasteImages: "Añade imágenes: ⌘V o arrastra",
        removeImage: "Quitar imagen",
        imageFormat: "Imagen %d",
        imageUnavailable: "Imagen no disponible",
        send: "Enviar",
        replyPlaceholder: "Responder a Claude…",
        replyPlaceholderCodex: "Responder a Codex…",
        replyUnavailable: "Aún no puedes responder a esta sesión",
        replyUnavailableFormat: "Aún no se puede responder en %@",
        replyKittyRemote: "Activa el control remoto en kitty.conf para responder",
        openInFormat: "Abrir en %@",
        replyWhileWaiting: "Responde primero a la solicitud",
        replyWhileDialog: "Cierra primero el diálogo en el terminal",
        tasksFormat: "%1$d de %2$d tareas",
        subagents: "Subagentes",
        moreSubagentsFormat: "%d más",
        recentTools: "Recientes",
        lastReply: "Última respuesta",
        previewsOff: "Activa las vistas previas en Ajustes para ver qué escribió Claude.",
        previewsOffCodex: "Activa las vistas previas en Ajustes para ver qué escribió Codex.",
        permissionNotice: "Necesita permiso",
        inputNotice: "Esperándote",
        finishedNotice: "Terminada",
        finishedAfterFormat: "Terminada en %@",
        liveActivity: "Mostrar sesiones junto a la cámara",
        autoExpand: "Abrir la isla cuando una sesión te necesite",
        autoExpandHint: "No sustituye una página que ya tengas abierta.",
        waitingSound: "Sonido cuando una sesión espera",
        waitingSoundHint: "Emite un sonido breve cuando una sesión pide permiso, hace una pregunta o espera que apruebes un plan. No suena cuando solo termina un turno, cuando la isla ya muestra la sesión o cuando la pestaña del terminal de esa sesión está en primer plano.",
        waitingSoundChoice: "Sonido",
        playSound: "Reproducir",
        contentPreview: "Mostrar vistas previas",
        contentPreviewHint: "Muestra títulos, comandos, nombres de archivo y la conversación. Se guardan en memoria y se borran al desactivar esta opción.",
        hooksTitle: "Hooks de Claude Code",
        hooksHint: "Los hooks permiten a la isla mostrar la herramienta en ejecución y responder a solicitudes de permiso y preguntas de Claude. Se añaden al settings.json de cada cuenta de Claude de abajo, junto a tus hooks y tras hacer una copia de seguridad. Si la app no está abierta, Claude Code pregunta en el terminal como siempre.",
        hooksInstalled: "Instalados",
        hooksMissing: "Sin instalar",
        installHooks: "Instalar hooks",
        removeHooks: "Quitar hooks",
        hooksFailedFormat: "No se pudieron cambiar los ajustes: %@",
        shortcutsHint: "⌘Y permite y ⌘N deniega, aunque otra app esté en primer plano.",
        shortcutsHintAlways: "⌘Y permite, ⌘T elige Siempre y ⌘N deniega, aunque otra app esté en primer plano.",
        shortcutsHintPlanFormat: "⌘Y aprueba con %@ y ⌘N sigue planificando, aunque otra app esté en primer plano.",
        commandCut: "Es demasiado largo para mostrarlo aquí. Abre el comando completo antes de permitirlo.",
        commandControls: "Tiene caracteres invisibles. Abre el comando completo para verlos antes de permitirlo.",
        commandIncomplete: "El agente no envió el comando completo y no se puede permitir aquí. Deniégalo o responde en el agente.",
        commandTooLarge: "Es demasiado grande para abrirlo aquí, así que no se puede permitir. Deniégalo o responde en el agente.",
        commandOpen: "El comando completo. Los caracteres invisibles se muestran como ⟦U+XXXX⟧.",
        showCommand: "Mostrar todo",
        hideCommand: "Ocultar",
        openingCommand: "Abriendo…",
        commandOpenFailed: "No se pudo abrir el comando. Permitir sigue desactivado.",
        shortcutsHintInspect: "⌘N deniega. Puedes usar los botones de Permitir tras abrir el comando completo.",
        shortcutsHintDenyOnly: "⌘N deniega, aunque otra app esté en primer plano.",
        sendFailed: "No se pudo acceder a ese terminal",
        sendWhileWaiting: "Hay una solicitud pendiente. Respóndela primero.",
        sendTypedAsked: "Empezó a preguntar algo antes. Tus palabras están en su entrada, sin enviar.",
        sendTypedNotSent: "Tus palabras están en su entrada, pero no se pudo pulsar Retorno.",
        bridgeTitle: "Extensión del editor",
        bridgeHint: "Las respuestas a sesiones en el terminal de VS Code, Cursor, Windsurf o Antigravity pasan por una pequeña extensión incluida en esta app. Solo muestra un terminal o escribe en él cuando se lo pides.",
        codexHint: "No hay que instalar nada. La isla se conecta al servidor que Codex ejecuta mientras está abierto. Las aprobaciones y respuestas van al propio Codex, sin pasar por el terminal.",
        codexConnected: "Conectado",
        codexNotRunning: "Se inicia con Codex",
        codexNotFound: "No se encuentra en este Mac",
        installBridge: "Instalar extensión",
        updateBridge: "Actualizar extensión",
        settingsUnreadable: "No se puede leer settings.json, así que no se ha modificado",
        settingsBusy: "Claude Code no dejaba de cambiar settings.json",
        settingsNoBackup: "No se pudo guardar una copia de settings.json, así que no se ha modificado",
        bridgeMissing: "La app no incluye la extensión",
        editorMissingFormat: "%@ no está instalado",
        bridgePackageFailed: "No se pudo empaquetar la extensión",
        bridgeRefusedFormat: "%@ rechazó la extensión",
        bridgeNoEditors: "No hay VS Code, Cursor, Windsurf ni Antigravity en este Mac",
        openFailed: "No se encontró esa ventana",
        backgroundMark: "Segundo plano",
        backgroundHelp: "Se ejecuta en segundo plano, sin terminal. Abrir conecta uno.",
        backgroundStopped: "Detenida",
        backgroundFailed: "Con error",
        backgroundNeedsReply: "Necesita respuesta",
        logs: "Registros",
        logsTitle: "Salida reciente",
        logsEmpty: "Aún no hay salida",
        logsGone: "Una sesión detenida no guarda la salida. Ábrela para reanudarla.",
        stopSession: "Detener",
        stopConfirm: "¿Detener esta sesión? Se conserva la conversación y Abrir la reanuda.",
        removeSession: "Quitar",
        removeConfirm: "¿Quitar esta sesión para siempre? Claude Code la borra, junto con su worktree si es seguro.",
        keepSession: "Conservar",
        replyEnded: "Abre esta sesión para continuarla",
        commandFailed: "Claude Code no pudo hacerlo",
        newSession: "Nueva sesión",
        chooseFolder: "Carpeta",
        browseFolder: "Examinar…",
        noRecentFolders: "Sin proyectos recientes",
        firstPrompt: "Primer prompt (opcional)",
        firstPromptRequired: "Primer prompt",
        runInBackground: "Segundo plano",
        runInTerminal: "Terminal",
        backgroundOffHelp: "Agent View está desactivado en Claude Code. Las sesiones solo pueden iniciarse en un terminal.",
        startSession: "Iniciar",
        folderNotTrusted: "Claude Code aún no confía en esta carpeta. Inícialo una vez en un terminal y responde que sí.",
        folderInUse: "%@ está usando esta carpeta, así que esta sesión tendrá su propia copia.",
        folderInUseHelp: "La copia es un worktree de git, así los dos agentes no se cambian los archivos entre sí. Los cambios sin confirmar se quedan en la carpeta.",
        ownCopy: "Copia propia",
        folderShared: "Esta sesión comparte la carpeta con %@.",
        shareFolder: "Compartir la carpeta",
        separateFolder: "Usar una copia",
        worktreeFailed: "No se pudo crear un worktree",
        worktreeMark: "Worktree",
        openWorktree: "Abrir carpeta",
        copyBranch: "Copiar rama",
        branchCopied: "Copiado",
        removeWorktree: "Quitar worktree",
        removeWorktreeConfirm: "¿Quitar este worktree? Su rama se conserva con todos sus commits.",
        worktreeUnsaved: "Hay cambios sin guardar en este worktree. ¿Quitar aun así?",
        removeAnyway: "Quitar aun así",
        agentPicker: "Agente",
        modelPicker: "Modelo",
        defaultModel: "Predeterminado",
        effortPicker: "Esfuerzo",
        defaultEffort: "Predeterminado",
        backgroundNeedsPrompt: "En segundo plano, una sesión necesita un primer prompt.",
        codexNotStarted: "El servidor de Codex en segundo plano no se inició. Prueba con Terminal.",
        codexFailed: "Codex no pudo iniciar la sesión",
        background: "En segundo plano",
        buddies: "Un amigo para cada sesión",
        buddiesHint: "Cada sesión y subagente tiene su amigo, con un atuendo al azar: Clawd para Claude Code y un pequeño robot para Codex. Haz clic en él en la página de su sesión para cambiarle el atuendo.",
        wardrobe: "Vestuario",
        dressUp: "Cambiar atuendo",
        dressUpFormat: "Cambiar el atuendo de %@",
        surpriseMe: "Sorpréndeme",
        ownOutfit: "Volver al atuendo original",
        goToSession: "Ir a ella",
        shellTitle: "Caparazón",
        hatTitle: "Sombrero",
        eyewearTitle: "Gafas y máscaras",
        extrasTitle: "Extras",
        nothing: "Ninguno",
        shells: [
            .amber: "Ámbar",
            .clay: "Arcilla",
            .coral: "Coral",
            .iris: "Iris",
            .midnight: "Medianoche",
            .mint: "Menta",
            .moss: "Musgo",
            .orchid: "Orquídea",
            .rose: "Rosa",
            .sky: "Cielo",
            .teal: "Verde azulado",
        ],
        hats: [
            .beanie: "Gorro",
            .beret: "Boina",
            .bowEars: "Orejas de ratón con lazo",
            .cap: "Gorra",
            .chef: "Gorro de chef",
            .crown: "Corona",
            .doomHood: "Capucha de Doctor Doom",
            .lokiHorns: "Cuernos de Loki",
            .mouseEars: "Orejas de ratón",
            .party: "Gorro de fiesta",
            .propeller: "Gorra con hélice",
            .sorcererHat: "Sombrero de mago",
            .santaHat: "Gorro de Papá Noel",
            .pirateHat: "Sombrero pirata",
            .cowboyHat: "Sombrero vaquero",
            .graduationCap: "Birrete",
            .halo: "Aureola",
            .bunnyEars: "Orejas de conejo",
            .elfHat: "Gorro de elfo",
            .antlers: "Cuernos de reno",
            .earmuffs: "Orejeras",
            .treeHat: "Árbol de Navidad",
            .snowPile: "Montón de nieve",
            .thorHelmet: "Casco de Thor",
            .topHat: "Chistera",
            .wonderTiara: "Tiara de Wonder Woman",
        ],
        eyewears: [
            .anaglyph: "Gafas 3D",
            .batmanMask: "Máscara de Batman",
            .blackPantherMask: "Máscara de Pantera Negra",
            .captainMask: "Máscara de Capitán América",
            .daredevilMask: "Máscara de Daredevil",
            .deadpoolMask: "Máscara de Deadpool",
            .doomMask: "Máscara de Doctor Doom",
            .flashMask: "Máscara de Flash",
            .glasses: "Gafas",
            .greenLanternMask: "Máscara de Linterna Verde",
            .ironManMask: "Máscara de Iron Man",
            .monocle: "Monóculo",
            .robinMask: "Máscara de Robin",
            .heartGlasses: "Gafas de corazón",
            .catEyeGlasses: "Gafas de ojo de gato",
            .pixelShades: "Gafas de sol pixeladas",
            .skiGoggles: "Gafas de esquí",
            .eyePatch: "Parche en el ojo",
            .redNose: "Nariz roja",
            .whiteBeard: "Barba blanca",
            .round: "Gafas redondas",
            .shades: "Gafas de sol",
            .spiderManMask: "Máscara de Spider-Man",
            .starLordMask: "Máscara de Star-Lord",
            .venomMask: "Máscara de Venom",
            .wolverineMask: "Máscara de Wolverine",
        ],
        extras: [
            .aquamanTrident: "Tridente de Aquaman",
            .batarang: "Batarang de Batman",
            .batmanCape: "Capa de Batman",
            .bow: "Lazo",
            .bowTie: "Pajarita",
            .captainShield: "Escudo de Capitán América",
            .coffee: "Café",
            .doomCape: "Capa de Doctor Doom",
            .fairyWand: "Varita de hada",
            .flashEmblem: "Rayo de Flash",
            .flower: "Flor",
            .hawkeyeBow: "Arco de Hawkeye",
            .headphones: "Auriculares",
            .ironReactor: "Reactor de arco de Iron Man",
            .lanternEmblem: "Emblema de Linterna Verde",
            .lanternRing: "Anillo de Linterna Verde",
            .magicLamp: "Lámpara mágica",
            .balloon: "Globo",
            .iceCream: "Helado",
            .candyCane: "Bastón de caramelo",
            .lollipop: "Piruleta",
            .giftBox: "Regalo",
            .pizza: "Porción de pizza",
            .stringLights: "Tira de luces",
            .cocoa: "Chocolate caliente",
            .snowball: "Bola de nieve",
            .sparkler: "Bengala",
            .mjolnir: "Thor / Mjolnir",
            .scarf: "Bufanda",
            .strangeCape: "Capa de Doctor Strange",
            .strangeSpell: "Hechizo de Doctor Strange",
            .supermanCape: "Capa de Superman",
            .supermanEmblem: "Emblema de Superman",
            .thorCape: "Capa de Thor",
            .webShooter: "Telaraña de Spider-Man",
            .wolverineClaws: "Garras de Wolverine",
        ]
    ).with {
        $0.language = .es
        $0.progressStyle = "Progreso de tareas"
        $0.progressStyleHint = "Cómo se ve la lista de tareas de una sesión en su fila."
        $0.progressRing = "Anillo"
        $0.progressDots = "Puntos"
        $0.progressBar = "Barra"
        $0.awayCard = "Durante tu ausencia"
        $0.awayCardHint = "Al volver del bloqueo de pantalla o de una pausa, una tarjeta muestra qué hicieron tus sesiones."
        $0.awayMinutes = "Pausa tras"
        $0.autoExpandOpeningHint = "Si desactivas esta opción, las sesiones solo muestran un aviso, incluida la tarjeta “Durante tu ausencia”. La isla se abre al hacer clic."
        $0.contextUse = "Mostrar uso del contexto"
        $0.contextUseHint = "Un pequeño anillo en cada sesión indica cuánto se ha llenado su conversación. Pasa a ámbar y luego a rojo antes de que el agente la compacte."
        $0.contextLabel = "Contexto"
        $0.contextFullFormat = "Contexto al %d%%"
        $0.contextSoonFormat = "%@ compactará pronto esta conversación"
        $0.compactedAtFormat = "Compactada %@"
        $0.teamTitle = "Equipo"
        $0.teamTasksTitle = "Tareas"
        $0.teamWorking = "Trabajando"
        $0.teamIdle = "Inactivo"
        $0.teamWaiting = "Te necesita"
        $0.teamFailed = "Con error"
        $0.teamShutDown = "Apagado"
        $0.teamTasksFormat = "Equipo · %1$d de %2$d tareas"
        $0.teamMembersOne = "Equipo · %d compañero"
        $0.teamMembersFew = "Equipo · %d compañeros"
        $0.teamMembersMany = "Equipo · %d compañeros"
        $0.teamAsksFormat = "Pide usar %@"
        $0.teamFailedDetail = "Detenido por un error"
        $0.teamShutDownDetail = "Dejó el equipo"
        $0.teamFree = "Esperando una tarea"
        $0.teamBusy = "Ocupado"
        $0.teamAskerAfter = " pregunta"
        $0.teamWantsToRunFormat = "%1$@ quiere ejecutar %2$@"
        $0.teamAnswerInLead = "Responde en el terminal del líder."
        $0.teamReplyLeadOnly = "Para hablar con un compañero dentro del líder, responde al líder."
        $0.teamReplyToFormat = "Responder a %@…"
        $0.teamOpenPaneFormat = "Abrir el panel de %@"
        $0.teamReplyFailed = "No se pudo acceder a su panel"
        $0.teamUnowned = "Nadie aún"
        $0.teamSend = "Enviar"
        $0.hooksTeamEvents = "También recibe eventos de equipos de agentes: TeammateIdle, TaskCreated y TaskCompleted. Openbar deja pasar todos."
        $0.stop = "Detener"
        $0.stopHold = "Mantén pulsado para detener este turno"
        $0.stoppedByYou = "Detenida por ti"
        $0.compact = "Compactar"
        $0.compactInstructions = "Qué conservar en el resumen (opcional)"
        $0.stopFailed = "No se pudo acceder. Hazlo en su terminal."
        $0.stopInTerminal = "Detenlo en su terminal"
        $0.quietMenu = "Silenciar u ocultar"
        $0.quietMute = "Silenciar"
        $0.quietUnmute = "Reactivar sonido"
        $0.quietHide = "Ocultar"
        $0.quietUnhide = "Volver a mostrar"
        $0.quietMuteFolder = "Silenciar esta carpeta"
        $0.quietUnmuteFolder = "Reactivar sonido de esta carpeta"
        $0.quietHideFolder = "Ocultar esta carpeta"
        $0.quietUnhideFolder = "Dejar de ocultar esta carpeta"
        $0.quietMuted = "Silenciada"
        $0.quietMutedByFolder = "Silenciada con su carpeta"
        $0.quietHidden = "Oculta"
        $0.quietShowHidden = "Mostrar"
        $0.quietHideAgain = "Volver a ocultar"
        $0.quietHiddenCountFormat = "%d ocultas"
        $0.noticeFromFormat = "Aviso de %@"
        $0.questionFromFormat = "Pregunta de %@"
        $0.noticeNow = "ahora"
        $0.noticeDismiss = "Descartar"
        $0.noticeYes = "Sí"
        $0.noticeNo = "No"
        $0.noticeLeftFormat = "Quedan %@"
        $0.cliTitle = "Herramienta de línea de comandos"
        $0.cliCaption = "Los scripts y agentes pueden publicar avisos y hacer preguntas aquí con openbar notify, openbar ask y openbar mcp."
        $0.cliInstall = "Instalar"
        $0.cliUninstall = "Desinstalar"
        $0.cliNotInstalled = "Sin instalar"
        $0.cliInstalledFormat = "Instalada en %@"
        $0.cliOccupiedFormat = "Ya hay otra cosa en %@"
        $0.cliCancelled = "Cancelado"
        $0.cliFailedFormat = "No se pudo hacer: %@"
        $0.cliMissing = "Esta copia de Openbar no incluye la herramienta de línea de comandos."
        $0.cliDocs = "Cómo funciona"
        $0.quietFolders = "Carpetas silenciadas y ocultas"
        $0.quietFoldersCaption = "Cada carpeta incluye sus subcarpetas y worktrees git. Las sesiones silenciadas siguen en la lista, sin sonidos, isla ni recordatorios. Las ocultas salen de la lista y sus solicitudes de permiso van al terminal."
        $0.quietFoldersEmpty = "Aún no hay carpetas. Usa “Silenciar esta carpeta” en el menú de una sesión o añade una abajo."
        $0.quietAddFolder = "Añadir carpeta…"
        $0.quietRemove = "Quitar carpeta"
        $0.quietHours = "Horas de silencio"
        $0.quietHoursCaption = "Sin sonidos y la isla no se abre sola. Las sesiones siguen actualizándose en la lista y los recordatorios esperan."
        $0.quietFrom = "Desde"
        $0.quietTo = "Hasta"
        $0.quietDays = "Días"
        $0.quietAsksThrough = "Dejar pasar solicitudes de permiso"
        $0.quietAsksThroughCaption = "Un agente bloqueado que te espera sigue abriendo la isla. Los turnos terminados y las preguntas no suenan."
        $0.quietFocus = "También con Concentración activa"
        $0.quietFocusCaption = "Usa la misma detección que los recordatorios. Sin Accesibilidad, solo cuenta el horario."
        $0.detachedAttach = "Conectar"
        $0.detachedMark = "desconectada"
        $0.detachedHelpFormat = "Ningún terminal muestra esta sesión de %@. Conectar la abre en una ventana nueva."
        $0.attachFailed = "No se pudo abrir un terminal"
        $0.inMultiplexerFormat = "En un panel de %@"
        $0.awayWaiting = "esperándote"
        $0.awayError = "detenida por un error"
        $0.awayLimited = "alcanzó un límite"
        $0.awayFinished = "terminada"
        $0.awayWorking = "sigue trabajando"
        $0.awayClose = "Cerrar"
        $0.minutesFormat = "%d min"
        $0.hoursMinutesFormat = "%1$d h %2$d min"
        $0.awayFilesFormat = "%d archivos cambiados"
        $0.handoff = "Traspaso"
        $0.handoffWholeSession = "Sesión completa"
        $0.handoffNothingChecked = "Nada comprobado"
        $0.handoffTurnChanges = "Cambios de este turno"
        $0.handoffBack = "Atrás"
        $0.handoffOpenTask = "Una tarea pendiente"
        $0.handoffPassed = "sin errores"
        $0.handoffFailed = "con errores"
        $0.handoffUnknown = "se ejecutó, sin resultado"
        $0.handoffRunning = "en ejecución"
        $0.handoffFilesOne = "%d archivo"
        $0.handoffFilesFew = "%d archivos"
        $0.handoffFilesMany = "%d archivos"
        $0.handoffOpenFormat = "%d pendientes"
        $0.checkTests = "Tests"
        $0.checkBuild = "Compilación"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Tipos"
        $0.checkFormat = "Formato"
        $0.handoffCheckFailedFormat = "%@ con errores"
        $0.groupSessions = "Agrupar sesiones"
        $0.groupNone = "Una lista"
        $0.groupByProject = "Por proyecto"
        $0.groupByAgent = "Por agente"
        $0.groupingSetting = "Agrupar la lista"
        $0.groupingSettingHint = "Las sesiones de un proyecto o agente se agrupan bajo un encabezado que puedes plegar."
        $0.groupFolded = "Plegado"
        $0.groupOpen = "Abierto"
        $0.groupOpenHint = "Muestra sus sesiones."
        $0.groupFoldHint = "Oculta sus sesiones."
        $0.groupCountFormat = "Sesiones: %d"
        $0.groupWaitingFormat = "Esperándote: %d"
        $0.remindersSetting = "Recordarme"
        $0.remindersSettingHint = "Si una sesión espera y nadie responde, la isla se vuelve a abrir en ella y suena de nuevo. No lo hace si la pestaña de su terminal está en primer plano o la pantalla está bloqueada."
        $0.remindPermission = "Permiso sin respuesta"
        $0.remindQuestion = "Pregunta sin respuesta"
        $0.remindFinished = "Turno terminado sin revisar"
        $0.remindAfter = "Recordar tras"
        $0.remindEvery = "Volver a recordar"
        $0.remindOnce = "Una vez"
        $0.remindEveryFormat = "Cada %d min"
        $0.remindDuringFocus = "También con Concentración activa"
        $0.remindDuringFocusHint = "Avisa con Concentración o No molestar activados. Si no, el recordatorio espera a que terminen."
        $0.reminderStill = "Sigue esperando"
        $0.reminderTitleFormat = "%d sesiones en espera"
        $0.placementSetting = "Mostrar sesiones en"
        $0.placementSettingHint = "Las sesiones se muestran en la isla, en un panel bajo su propio icono de la barra de menús o en ambos. La barra de menús funciona aunque la isla esté desactivada."
        $0.placementIsland = "Isla"
        $0.placementMenuBar = "Barra de menús"
        $0.placementBoth = "Ambos"
        $0.menuBarOpens = "Abrir el panel cuando una sesión te necesite"
        $0.menuBarOpensHint = "Solo cuando estás en el escritorio o en Openbar, igual que la isla. Si no, el icono parpadea y la solicitud espera."
        $0.menuBarItemName = "Sesiones de Openbar"
        $0.menuBarWaitingNone = "Nada te espera"
        $0.menuBarWaitingOne = "%d sesión te espera"
        $0.menuBarWaitingFew = "%d sesiones te esperan"
        $0.menuBarWaitingMany = "%d sesiones te esperan"
        $0.menuBarOpenSessions = "Abrir Sesiones"
        $0.menuBarOpenAsk = "Abrir"
        $0.menuBarSettings = "Ajustes de Sesiones…"
        $0.menuBarAsksAction = "Ver solicitudes pendientes"
        $0.menuBarAnnouncementFormat = "%@ te necesita"
        $0.queueTitleFormat = "%d en espera"
        $0.allowAll = "Permitir todo"
        $0.allowAllHelp = "Permite las solicitudes que parecen seguras. Las demás te esperan aquí."
        $0.batchApprovals = "Aprobaciones en bloque recientes"
        $0.batchApprovalsHint = "Cada solicitud aprobada en la cola con Permitir todo, de más reciente a más antigua, con el comando completo o las rutas de archivos. No incluye las que permitiste una a una. Las últimas 500 se guardan en este Mac."
        $0.batchApprovalsEmpty = "Aún no se ha usado Permitir todo."
        $0.batchApprovalsClear = "Borrar"
        $0.batchApprovalsCountFormat = "%d permitidas"
        $0.queueHeldBackFormat = "Para ti: %d"
        $0.queueReview = "Revisar"
        $0.queueOpenHelp = "Abrir la solicitud en su sesión"
        $0.riskUnassessed = "Aún sin comprobar"
        $0.riskRule = "Tus ajustes piden confirmar"
        $0.riskDeletes = "Borra archivos"
        $0.riskOutside = "Fuera del proyecto"
        $0.riskNetwork = "Usa la red"
        $0.riskSystem = "Modifica el sistema"
        $0.riskRunsCode = "Ejecuta código que genera"
        $0.riskUnfamiliar = "Herramienta desconocida"
        $0.autoMark = "auto"
        $0.autoMarkHelpCodex = "Codex se ejecuta aquí con las aprobaciones desactivadas. La isla deja pasar sus solicitudes de permiso y te sigue mostrando sus preguntas."
        $0.autoMarkHelpClaude = "Claude Code se ejecuta aquí con bypass permissions. La isla deja pasar sus solicitudes de permiso y te sigue mostrando sus preguntas."
        $0.letThroughTitle = "Permitidas"
        $0.letThroughAlways = "Continuar siempre"
        $0.moreLetThroughFormat = "%d más"
        $0.rulesTitle = "Reglas"
        $0.rulesCaption = "Permite, pregunta o deniega lo que pida cualquier agente, antes de que aparezca una tarjeta. Denegar gana a Permitir, y un comando encadenado o redirigido nunca coincide con Permitir. Las reglas se quedan en Openbar y no cambian los ajustes de ningún agente."
        $0.rulesEmpty = "Aún no hay reglas."
        $0.ruleNew = "Nueva regla"
        $0.ruleAdd = "Añadir regla"
        $0.ruleRemove = "Quitar regla"
        $0.ruleFolder = "Carpeta"
        $0.ruleAgents = "Agentes"
        $0.ruleAllProjects = "Todos los proyectos"
        $0.ruleAllAgents = "Todos los agentes"
        $0.ruleOutside = "Solo fuera del proyecto"
        $0.ruleRefused = "Solo palabras sencillas: sin ; | & > < $, comillas ni paréntesis."
        $0.ruleActionLabel = "Acción"
        $0.ruleWhat = "Coincide con"
        $0.makeRule = "Crear una regla…"
        $0.byRuleTitle = "Por regla"
        $0.ruleAllow = "Permitir"
        $0.ruleAsk = "Preguntar"
        $0.ruleDeny = "Denegar"
        $0.ruleCommand = "Comando"
        $0.ruleEdit = "Edición de archivo"
        $0.ruleTool = "Herramienta"
        $0.rulePatternCommand = "Primeras palabras, como npm test"
        $0.rulePatternEdit = "Archivo o carpeta, como src o *.env"
        $0.rulePatternTool = "Nombre de herramienta, como WebFetch"
        $0.allowedByRuleFormat = "Permitido por regla: %@"
        $0.deniedByRuleFormat = "Denegado por regla: %@"
        $0.continueAtFormat = "Continuar a las %@"
        $0.continueTitle = "Continuar tras el límite"
        $0.continueSwitch = "Continuar sola"
        $0.continueInFormat = "Continúa en %@"
        $0.continueSending = "Continuando…"
        $0.continuedFormat = "Continuó a las %@."
        $0.continuedLateFormat = "Continuó tarde, a las %@: el equipo estaba en reposo al restablecerse."
        $0.continueGaveUp = "Volvió a llegar al límite enseguida, así que Openbar dejó de intentarlo."
        $0.continueFailed = "Openbar no pudo escribir en la sesión."
        $0.continueAfterLimitSetting = "Continuar cuando se restablezca el límite"
        $0.continueAfterLimitCaption = "Cuando una sesión se detiene en el límite del plan, Openbar escribe una respuesta un minuto después de que se restablezca."
        $0.continueAfterLimitOff = "Desactivado"
        $0.continueAfterLimitAsk = "Preguntar en cada sesión"
        $0.continueAfterLimitAlways = "Siempre"
        $0.continueAfterLimitText = "Respuesta"
        $0.continueAfterLimitTextCaption = "Lo que Openbar escribe en la sesión."
        $0.laterStartNow = "Iniciar ahora"
        $0.laterStartAt = "Iniciar a las…"
        $0.laterToday = "Hoy"
        $0.laterTomorrow = "Mañana"
        $0.laterLimitReset = "Cuando se restablezca mi límite"
        $0.laterHour = "Hora"
        $0.laterMinute = "Minuto"
        $0.laterScheduleFormat = "Iniciar a las %@"
        $0.laterCancel = "Cancelar"
        $0.laterPast = "Esa hora ya pasó."
        $0.laterFull = "Openbar no puede guardar más sesiones programadas."
        $0.scheduledTitle = "Programadas"
        $0.scheduledInFormat = "en %@"
        $0.scheduledAtResetFormat = "Al restablecerse el límite, %@"
        $0.scheduledMissedFormat = "Perdida a las %@"
        $0.scheduledMissedHelp = "Openbar estaba cerrado o el equipo estaba en reposo a esa hora."
        $0.scheduledFailedFormat = "No se inició: %@"
        $0.scheduledStarting = "Iniciando…"
        $0.scheduledNoPrompt = "Sin primer mensaje"
        $0.scheduledEdit = "Editar"
        $0.scheduledSkip = "Omitir"
        $0.scheduledSave = "Guardar"
        $0.scheduledCountFormat = "%@ programadas"
        $0.worktreeCopyFiles = "Archivos copiados"
        $0.worktreeCopyFilesHelp = "Cada worktree nuevo de este repositorio recibe una copia de estos archivos ignorados."
        $0.worktreeCopyFilesNone = "Los archivos ignorados como .env no llegan al worktree si no los añades."
        $0.worktreeCopyFilesNoMatch = "Ningún archivo ignorado coincide con estos patrones."
        $0.worktreeCopyShared = "Desde .worktreeinclude en el repositorio"
        $0.worktreeCopyAdd = "Añadir un archivo o patrón"
        $0.worktreeCopyRemoveFormat = "Dejar de copiar %@"
        $0.worktreeCopyRefused = "Usa una ruta o un patrón dentro del repositorio."
        $0.worktreeSetupCommand = "Comando de preparación"
        $0.worktreeSetupCommandHelp = "Se ejecuta en cada worktree nuevo antes de que empiece el agente."
        $0.worktreeSetupFromFormat = "Sugerido por %@"
        $0.worktreeSetupClaudeHook = "Un hook WorktreeCreate crea aquí los worktrees de Claude Code, así que estos ajustes no se aplican."
        $0.worktreeSettingUpTitle = "Preparando"
        $0.worktreeSettingUpFormat = "Preparando: %@"
        $0.worktreeSetupFailedCodeFormat = "La preparación falló con el código %@"
        $0.worktreeSetupFailed = "La preparación se detuvo antes de terminar"
        $0.worktreeSetupNotRun = "No se pudo iniciar el comando de preparación"
        $0.worktreeSetupInterrupted = "Openbar se cerró durante la preparación"
        $0.worktreeSetupCopyFailed = "Algunos archivos no se pudieron copiar"
        $0.worktreeSetupStartAnyway = "Iniciar de todos modos"
        $0.worktreeSetupTryAgain = "Reintentar"
        $0.worktreeSetupCopiedFormat = "Copiados: %@"
        $0.worktreeSetupMissedFormat = "Sin copiar: %@"
        $0.worktreeSetupOutput = "Salida de la preparación"
        $0.sendWhenDone = "Enviar al terminar"
        $0.queuedTitle = "Entra cuando termine"
        $0.queuedSending = "Enviando…"
        $0.queuedRemove = "Quitar"
        $0.unsentTitle = "Mensajes sin enviar"
        $0.unsentEnded = "Su sesión terminó antes de que entrara."
        $0.unsentFailed = "Openbar no pudo enviarlo."
        $0.unsentCopy = "Copiar"
        $0.unsentCopied = "Copiado"
        $0.autoModeSetting = "Dejar que las sesiones en modo auto sigan sin la isla"
        $0.autoModeSettingHint = "Una sesión iniciada en el modo sin confirmación de su agente nunca espera en la isla: Claude Code con bypass permissions, Codex con aprobaciones desactivadas (yolo), Grok CLI en always-approve. Sus solicitudes pasan al instante y se muestran en su página. Las preguntas te siguen llegando."
        $0.alwaysProceedSetting = "Continuar siempre"
        $0.alwaysProceedSettingHint = "La isla permite todas las solicitudes de permiso de los agentes que elijas, en cualquier modo, sin preguntar. Las preguntas te siguen llegando."
        $0.alwaysProceedConfirmTitleFormat = "¿Continuar siempre con %@?"
        $0.alwaysProceedConfirmMessageFormat = "La isla permitirá cada comando y cambio de archivo que pida %@, en cualquier sesión y modo, sin mostrártelo antes. Esto incluye borrar archivos y acceder a la red. Las preguntas te siguen llegando y cada solicitud permitida se muestra en la página de la sesión."
        $0.alwaysProceedConfirm = "Continuar siempre"
        $0.cancel = "Cancelar"
        $0.alwaysProceedOnWarning = "Activado: se permiten las solicitudes de este agente sin preguntar."
        $0.waitingMinutesFormat = "esperando %d min"
        $0.waitingHoursMinutesFormat = "esperando %1$d h %2$d min"
        $0.diffNewFile = "Archivo nuevo"
        $0.diffDeletedFile = "Borra el archivo"
        $0.diffReplacesFile = "Sustituye todo el archivo"
        $0.diffNewCell = "Celda nueva"
        $0.diffDeletedCell = "Borra la celda"
        $0.diffEveryMatch = "Cada coincidencia"
        $0.diffCellFormat = "Celda %@"
        $0.diffPlacesFormat = "%d lugares"
        $0.diffMovesToFormat = "Se mueve a %@"
        $0.diffMoreLinesOne = "… %d línea más"
        $0.diffMoreLinesFew = "… %d líneas más"
        $0.diffMoreLinesMany = "… %d líneas más"
        $0.diffHiddenLinesOne = "%d línea sin cambios"
        $0.diffHiddenLinesFew = "%d líneas sin cambios"
        $0.diffHiddenLinesMany = "%d líneas sin cambios"
        $0.diffShowLine = "Mostrar la línea"
        $0.diffShowAllOne = "Mostrar %d línea"
        $0.diffShowAllFew = "Mostrar las %d líneas"
        $0.diffShowAllMany = "Mostrar las %d líneas"
        $0.diffShowBelowFormat = "Mostrar %d líneas más abajo"
        $0.diffShowAboveFormat = "Mostrar %d líneas más arriba"
        $0.diffCountsFormat = "%1$d añadidas, %2$d eliminadas"
        $0.diffAdded = "Añadida"
        $0.diffRemoved = "Eliminada"
        $0.diffUnchanged = "Sin cambios"
        $0.diffLineFormat = "%1$@, línea %2$d"
        $0.answerInAgentFormat = "Responde a esta en %@."
        $0.onlyAgentAnswersFormat = "Solo %@ puede responder a esto."
        $0.originHelpCowork = "Una sesión de Cowork en Claude Desktop"
        $0.originHelpDesktop = "Una sesión en la pestaña Code de Claude Desktop"
        $0.claudeDesktopCodeTab = "Sesiones de la pestaña Code"
        $0.claudeDesktopCodeTabHint = "Sesiones de la pestaña Code de Claude Desktop, con la etiqueta Desktop. Llegan a través de los hooks de Claude Code y puedes responder a las solicitudes de permiso en la isla."
        $0.claudeDesktopCowork = "Leer sesiones de Cowork"
        $0.claudeDesktopCoworkHint = "Lee sin modificar los archivos de sesión que Claude Desktop guarda para Cowork y muestra las sesiones activas en los últimos minutos. Cowork solo pregunta y recibe respuestas en Claude Desktop."
        $0.replyInAgentFormat = "Responder en %@"
        $0.agentHooksOutdated = "Por actualizar"
        $0.tryAgain = "Reintentar"
        $0.agentOff = "Desactivado"
        $0.agentTurningOff = "Desactivando…"
        $0.agentConnected = "Conectado"
        $0.agentConnectedNotFound = "Conectado, no encontrado en este Mac"
        $0.agentUpdating = "Actualizando…"
        $0.agentConnecting = "Conectando…"
        $0.opensInTerminalFormat = "%@ se abre en un terminal con tu primer prompt."
        $0.agentHooksUnreadable = "No se pudieron leer sus ajustes"
        $0.agentsTitle = "Más agentes"
        $0.agentsHint = "Cada agente instalado en este Mac se conecta por separado. La isla añade sus hooks o su plugin junto a los tuyos, tras hacer una copia de seguridad. Desactivarlo solo quita lo que añadió la isla."
        $0.agentHintGemini = "Hooks en ~/.gemini/settings.json, junto a los tuyos. Las sesiones muestran qué se ejecuta y cuándo Gemini CLI te espera. Permitir, Siempre y Denegar pulsan las teclas de su solicitud donde el terminal las admite (Gemini CLI 0.66 o posterior); en los demás casos, respondes en Gemini CLI. Las respuestas se escriben en su terminal."
        $0.agentHintCopilot = "Un archivo de hooks propio de la isla en ~/.copilot/hooks. Las sesiones muestran qué se ejecuta y cuándo Copilot CLI te espera. Permitir, Siempre y Denegar pulsan las teclas de su solicitud donde el terminal las admite (Copilot CLI 1.0.105 o posterior); en los demás casos, respondes en Copilot CLI. Las respuestas se escriben en su terminal."
        $0.agentHintOpenCode = "Un plugin propio de la isla en ~/.config/opencode/plugins. Muestra qué hace cada sesión y permite aceptar o denegar solicitudes de permiso de OpenCode y enviar respuestas desde la isla."
        $0.agentHintCursor = "Hooks en ~/.cursor/hooks.json, junto a los tuyos, para el agente de Cursor y cursor-agent. Las aprobaciones se resuelven en Cursor; Abrir te lleva allí."
        $0.agentHintPi = "Una extensión propia de la isla en ~/.pi/agent/extensions. Muestra qué hace cada sesión y envía respuestas desde la isla. Pi no pide permisos; los diálogos de otras extensiones se responden en Pi."
        $0.agentHintVibe = "Hooks en ~/.vibe/hooks.toml, tras los tuyos. Las sesiones muestran qué se ejecuta y cuándo Mistral Vibe te espera. Las iniciadas con Nueva sesión permiten responder aquí a aprobaciones y preguntas a través del servidor de Vibe. En las que inicias tú, respondes en el terminal y las respuestas se escriben allí."
        $0.agentHintDevin = "Hooks en ~/.config/devin/config.json, junto a los tuyos. Las sesiones muestran qué se ejecuta y cuándo Devin CLI te espera. Respondes a sus solicitudes de permiso en el terminal y las respuestas se escriben allí."
        $0.agentHintGrok = "Hooks en un archivo propio de la isla en ~/.grok/hooks. Las sesiones muestran qué se ejecuta y cuándo Grok CLI te espera. Permitir y Denegar pulsan Return o Ctrl-C en su solicitud en Terminal, iTerm2, tmux, zellij, WezTerm o kitty; en los demás casos, respondes en Grok CLI. Sus preguntas se responden allí y las respuestas se escriben en su terminal."
        $0.agentHintZCode = "Hooks en ~/.zcode/cli/config.json, junto a los tuyos, para zcode y la app ZCode. Las sesiones muestran qué se ejecuta y cuándo ZCode te espera. Permitir, Denegar y sus preguntas se responden aquí o en ZCode, donde respondas primero. Las respuestas se escriben en el terminal de una sesión de zcode."
        $0.agentHintQwen = "Hooks en ~/.qwen/settings.json, junto a los tuyos, para qwen. Las sesiones muestran qué se ejecuta y cuándo Qwen Code te espera. Permitir y Denegar se responden en la isla, que retiene la solicitud de Qwen Code hasta que respondas. Pulsa Abrir si prefieres responder en Qwen Code. Sus preguntas y planes también se responden en la isla mediante teclas en su terminal; las respuestas se escriben allí."
        $0.agentInEditorFormat = "%@ en %@"
        $0.agentHintCline = "No se añade nada a Cline: la isla lee las sesiones que Cline guarda en ~/.cline, de VS Code (y editores basados en él) y de cline. En la CLI, Aprobar, Denegar y sus preguntas se responden en la isla mediante teclas en su terminal o a través del hub de Cline; las respuestas siguen la misma vía. La extensión pregunta en su panel, al que te lleva Abrir."
        $0.agentHintKimi = "Hooks en ~/.kimi-code/config.toml, junto a los tuyos, para kimi, kimi web y la app Kimi Code. Las sesiones muestran qué se ejecuta y cuándo Kimi Code te espera. Permitir, Siempre, Denegar, sus preguntas y planes se responden en la isla: mediante teclas en su terminal en Terminal, iTerm2, tmux, zellij, WezTerm o kitty, y a través del servidor de Kimi en kimi web y la app. Las respuestas siguen la misma vía. Kimi Code para VS Code pregunta en su panel, al que te lleva Abrir."
        $0.agentHintGoose = "No se añade nada a Goose: la isla lee las sesiones que Goose guarda en ~/.local/share/goose, de goose session, goose run, su app de escritorio y goose acp en tu editor. En la CLI, Permitir, Siempre y Denegar se responden en la isla mediante teclas en su terminal; las respuestas siguen la misma vía. La app de escritorio y los editores preguntan en sus ventanas, a las que te lleva Abrir."
        $0.agentHintOpenClaw = "Un plugin propio de la isla en ~/.openclaw/extensions, activado en openclaw.json junto a tus ajustes. Las sesiones de openclaw tui, la interfaz de control y tus apps de chat muestran qué se ejecuta y cuándo OpenClaw te espera. Permitir, Siempre y Denegar se responden en la isla para los comandos que OpenClaw consulta tras activar sus aprobaciones de ejecución. Las respuestas van directas a la sesión."
        $0.agentHintAider = "No se añade nada a Aider: la isla localiza aider por su proceso y lee su historial de chat y su terminal. Sus preguntas de sí/no se responden en la isla mediante teclas en su terminal en Terminal, iTerm2, tmux, WezTerm o kitty, donde la isla puede leer la pregunta en pantalla; en los demás casos, respondes en Aider. Las respuestas también se escriben allí."
        $0.agentHintAmp = "Un plugin propio de la isla en ~/.config/amp/plugins, para amp y los procesos que ejecutan tus hilos de Amp. Los hilos muestran qué se ejecuta y cuándo Amp te espera. Amp no pregunta nada por defecto; lo que pidan tus reglas o plugins se responde en Amp, al que te lleva Abrir. Las respuestas van directas al hilo."
        $0.agentHintDeepSeek = "Un plugin propio de la isla en ~/.dsh, cargado con una línea en ~/.dsh/cordis.patch.yml junto a las tuyas, para dsh web, la app DeepSeek Harness, dsh headless y dsh acp. Las sesiones muestran qué se ejecuta y cuándo DeepSeek Harness te espera. Permitir, Denegar y sus preguntas se responden en la isla o en su ventana, donde respondas primero. Las respuestas van directas a la sesión. Si dsh ya está en ejecución, debes reiniciarlo para que aplique los cambios del plugin."
        $0.agentHintCodeBuddy = "Hooks en ~/.codebuddy/settings.json, junto a los tuyos, para codebuddy y el IDE CodeBuddy. Las sesiones muestran qué se ejecuta y cuándo CodeBuddy te espera. Permitir y Denegar se responden en la isla, que retiene la solicitud de CodeBuddy Code hasta que respondas. Pulsa Abrir si prefieres responder en CodeBuddy. Sus preguntas y planes también se responden en la isla mediante teclas en iTerm2, tmux, zellij, WezTerm, kitty o Alacritty. Las respuestas se escriben en su terminal. El IDE pregunta en su ventana."
        $0.agentHintCommandCode = "Un módulo propio de la isla en ~/.commandcode/mods, para cmd, cmd -p y cmd acp. Las sesiones muestran qué se ejecuta y cuándo Command Code te espera. Permitir, Denegar y sus preguntas se responden en la isla, que retiene la solicitud de Command Code hasta que respondas. Pulsa Abrir si prefieres responder en Command Code. Los planes y las comprobaciones de seguridad de Command Code se responden en Command Code. Las respuestas van directas a la sesión. Si la sesión ya está en ejecución, debes reiniciarla para que cargue el módulo."
        $0.agentHintMiniMax = "Hooks en ~/.minimax/hooks.json, junto a los tuyos, para mcode. Las sesiones muestran qué se ejecuta y cuándo MiniMax te espera. Permitir y Denegar se responden en la isla unos segundos, el tiempo que MiniMax espera al hook. Después MiniMax pregunta en su terminal, donde la isla aún responde mediante teclas en iTerm2, tmux, zellij, WezTerm, kitty o Alacritty. Sus preguntas y planes se responden igual. Las respuestas se escriben en su terminal."
        $0.agentHintMiMo = "Un plugin propio de la isla en ~/.config/mimocode/plugins, para mimo y la app Xiaomi MiMo, con motor MiMo Code. Las sesiones muestran qué se ejecuta y cuándo MiMo te espera. Permitir, Denegar y sus preguntas se responden en la isla o en MiMo, donde respondas primero. Las respuestas van directas a la sesión. MiMo carga los plugins al iniciarse: tras Instalar, reinicia mimo o Xiaomi MiMo si ya estaban en ejecución."
        $0.agentHintOhMyPi = "Una extensión propia de la isla en ~/.omp/agent/extensions, para omp. Las sesiones muestran qué se ejecuta y cuándo Oh My Pi te espera. Permitir, Denegar, los planes y sus preguntas se responden en la isla o en Oh My Pi, donde respondas primero. Los formularios que la isla no puede mostrar, las comprobaciones de seguridad y las carpetas restringidas se responden en Oh My Pi. Las respuestas van directas a la sesión. Si la sesión ya está en ejecución, debes reiniciarla para que cargue la extensión."
        $0.agentHintQoder = "Hooks en ~/.qoder/settings.json, junto a los tuyos, para qodercli y el IDE Qoder. Las sesiones muestran qué se ejecuta y cuándo Qoder te espera. Permitir, Denegar, Siempre, sus preguntas y planes se responden en la isla o en Qoder, donde respondas primero. Las respuestas se escriben en su terminal. El IDE pregunta en su ventana. Añade ~/.qoder-cn o ~/.qoderwork en la página Hooks para Qoder CN o QoderWork."
        $0.agentHintKilo = "Un plugin propio de la isla en ~/.config/kilo, para kilo, Kilo Desktop y Kilo Code en VS Code y JetBrains, que ejecutan kilo dentro. Las sesiones muestran qué se ejecuta y cuándo Kilo te espera. Permitir, Denegar, sus preguntas y planes se responden en la isla o en Kilo, donde respondas primero. Las respuestas van directas a la sesión. Kilo carga los plugins al iniciarse: tras Instalar, reinicia kilo, Kilo Desktop o el editor si ya estaban en ejecución."
        $0.agentHintTrae = "Hooks en ~/.trae/hooks.json, junto a los tuyos, para el IDE TRAE, su modo SOLO y su ventana de agente. Trae los ejecuta cuando activas Settings › Hooks › Global en Trae. Las sesiones muestran qué se ejecuta y cuándo Trae te espera; sus aprobaciones y preguntas se responden en Trae. Añade ~/.trae-cn en la página Hooks para TRAE CN."
        $0.agentHintTraeCli = "Hooks en ~/.trae/cli/hooks.json, junto a los tuyos, para traecli. TRAE CLI pide una vez que confíes en los hooks nuevos: elige Trust all y continúa. Las sesiones muestran qué se ejecuta y cuándo TRAE CLI te espera. Permitir y Denegar se responden en la isla, que retiene la solicitud de TRAE CLI hasta que respondas; abre la sesión y preguntará en su terminal. Sus preguntas y planes se responden allí, donde también se escriben las respuestas."
        $0.agentHintKiro = "Un archivo de hooks propio de la isla en ~/.kiro/hooks, para kiro-cli. Las sesiones muestran qué se ejecuta y cuándo Kiro CLI te espera. Permitir y Denegar se responden en la isla, que retiene la solicitud de Kiro hasta que respondas. Abre la sesión y Kiro preguntará en su terminal, donde la isla aún puede responder mediante teclas en Terminal, iTerm2, tmux, zellij, WezTerm o kitty. Las respuestas también se escriben allí."
        $0.agentHintDroid = "Hooks en ~/.factory, junto a los tuyos, para droid. Las sesiones muestran qué se ejecuta y cuándo Factory Droid te espera. Permitir, Denegar, sus preguntas y especificaciones se responden en la isla mediante teclas en su terminal en Terminal, iTerm2, tmux, zellij, WezTerm o kitty; en los demás casos, respondes en Factory Droid. Las respuestas también se escriben allí."
        $0.agentHintHermes = "Hooks en ~/.hermes/config.yaml, junto a los tuyos, para hermes, su interfaz de terminal y su app. Hermes pide una vez permiso para cada hook nuevo. Responde “y” en su terminal o ejecuta hermes --accept-hooks una vez. Hasta entonces, su app y su pasarela los omiten. Permitir, Denegar y sus preguntas se responden en la isla para su interfaz de terminal, su interfaz Ink y su app. La contraseña de sudo se sigue escribiendo en Hermes. No se muestran los chats que responde en Telegram, Discord y similares."
        $0.hermesOff = "Al activar esta opción se añaden los hooks de la isla a ~/.hermes/config.yaml, junto a los tuyos. Hermes pregunta una vez en su terminal antes de ejecutar cada uno."
        $0.hermesWaitingFormat = "Hermes aún no ha permitido %d hooks de la isla, así que los omite. Responde “y” cuando hermes pregunte en un terminal o ejecuta hermes --accept-hooks una vez."
        $0.hermesApproved = "Hermes ejecuta los hooks de la isla. Puedes responder a sus solicitudes de permiso y preguntas en la isla."
        $0.agentHintAntigravity = "Hooks en ~/.gemini/config/hooks.json, junto a los tuyos, para la app de Antigravity, su IDE y agy. Las sesiones muestran qué ejecuta su agente; las aprobaciones se resuelven en Antigravity y Abrir te lleva allí."
        $0.stepProject = "Proyecto"
        $0.stepAgent = "Agente"
        $0.stepOptions = "Opciones"
        $0.stepPrompt = "Prompt"
        $0.stepsLabel = "Pasos"
        $0.stepLabelFormat = "Paso %1$d de %2$d: %3$@"
        $0.previousStep = "Atrás"
        $0.nextStep = "Siguiente"
        $0.rememberedProject = "Se inicia como la última vez. Haz clic para ir al prompt."
        $0.safeCommands = "Comandos seguros"
        $0.safeCommandsHelp = "Se ejecutan sin preguntar, solo en esta sesión. Para lo demás, te sigue preguntando aquí."
        $0.safeCountOne = "%d comando seguro"
        $0.safeCountFew = "%d comandos seguros"
        $0.safeCountMany = "%d comandos seguros"
        $0.addCommand = "Añadir comando"
        $0.removeCommand = "Quitar"
        $0.commandRefused = "Solo comandos simples: sin comillas, ; | & > $ ni *."
        $0.replyWarpMultiplexer = "Las respuestas llegan a Warp si la sesión se ejecuta en tmux o zellij"
        $0.unsureNotShownFormat = "No se pudo confirmar que la pestaña de %@ de esta sesión esté delante; no se ha escrito nada"
        $0.unsureSeveralFormat = "Varias pestañas de %@ parecían ser de esta sesión; no se ha escrito nada"
        $0.unsureTakenFormat = "Hay otro proceso delante de esta sesión en su pestaña de %@; no se ha escrito nada"
        $0.replyJetBrainsBridge = "Instala el puente de JetBrains para responder"
        $0.replyJetBrainsRestartFormat = "Reinicia %@ para responder"
        $0.bridgeSettings = "Ajustes"
        $0.jetbrainsTitle = "Puente de JetBrains"
        $0.jetbrainsNone = "No se encontró ningún IDE de JetBrains"
        $0.jetbrainsHint = "Abrir busca la ventana del proyecto de una sesión en cualquier IDE de JetBrains. Con el plugin del puente también selecciona la pestaña del terminal y escribe las respuestas en ella. El IDE carga el plugin al reiniciarse."
        $0.installPlugin = "Instalar plugin"
        $0.updatePlugin = "Actualizar plugin"
        $0.removeBridge = "Quitar"
        $0.jetbrainsRestartFormat = "Reinicia %@ para cargarlo"
        $0.jetbrainsRestartRemovedFormat = "Reinicia %@ para quitarlo"
        $0.jetbrainsMissing = "Esta versión de Openbar no incluye el puente de JetBrains."
        $0.recentShow = "Sesiones recientes"
        $0.recentBack = "Sesiones en curso"
        $0.recentSearch = "Buscar"
        $0.recentResume = "Reanudar"
        $0.recentBackground = "Reanudar en segundo plano"
        $0.recentFork = "Bifurcar"
        $0.recentFolder = "Abrir carpeta"
        $0.recentCopy = "Copiar comando de reanudación"
        $0.recentCopied = "Copiado"
        $0.recentHide = "Ocultar"
        $0.recentHidden = "Oculta"
        $0.recentUndo = "Deshacer"
        $0.recentClear = "Borrar recientes"
        $0.recentClearConfirmFormat = "Borrar %d"
        $0.recentEmptyTitle = "Nada reciente"
        $0.recentEmptyDetail = "Las sesiones aparecen aquí al terminar."
        $0.recentNoMatches = "Sin resultados"
        $0.recentFinished = "Terminada"
        $0.recentStopped = "Detenida"
        $0.recentLimit = "Límite alcanzado"
        $0.recentLimitResetsFormat = "El límite se reinicia %@"
        $0.recentWorktreeGone = "Worktree eliminado"
        $0.recentRecreate = "Recrear"
        $0.recentMainFolder = "Carpeta principal"
        $0.recentFolderGone = "La carpeta ya no existe"
        $0.recentFailed = "No funcionó"
        $0.recentMore = "Más"
        $0.recentAskPlaceholder = "¿Qué debe hacer ahora?"
        $0.recentSetting = "Sesiones recientes"
        $0.recentSettingHelp = "Sesiones terminadas, listas para reanudar. Ocultarlas o borrarlas no modifica los archivos del agente."
        $0.recentDays = "Conservar"
        $0.recentDaysOne = "%d día"
        $0.recentDaysFew = "%d días"
        $0.recentDaysMany = "%d días"
        $0.running = "En ejecución"
        $0.runningStop = "Detener"
        $0.runningStopHold = "Mantén pulsado para detenerlo junto con lo que inició"
        $0.runningStopFailed = "No se pudo detener. Mantén pulsado para reintentar."
        $0.runningOpenPortFormat = "Abrir %@ en el navegador"
        $0.runningCountFormat = "%d en ejecución"
        $0.endedMark = "Terminada"
        $0.endedReply = "Su agente ha salido; lo que dejó en ejecución está abajo."
        $0.runningGuess = "No está bajo su agente: se asoció por la carpeta y la hora de inicio de la sesión. Detenlo donde se ejecuta."
        $0.asksYou = "Tiene una pregunta"
        $0.shortSummary = "Resumen breve"
        $0.shortSummaryCaption = "Una frase por cada turno terminado: qué se hizo y qué necesita la sesión de ti."
        $0.shortSummaryFound = "Cuando lo haya"
        $0.shortSummaryAsk = "Pedírselo al agente"
        $0.shortSummaryAskCaption = "Cada prompt pide también al agente que termine su respuesta con una línea para Openbar. Gasta algunos tokens y la línea se ve también en el terminal."
        $0.shortSummaryPreviewsFormat = "Activa antes «%@»."
    }
}
