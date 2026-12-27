// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let ru = NotchClaudeSessionStrings(
        title: "Сессии",
        summary: "Запущенные сессии Claude Code и Codex и то, что каждой из них нужно от вас.",
        settingsDescription: "Читает состояние, которое Claude Code и Codex хранят для каждой запущенной сессии на этом Mac. Запросы и ответы не читаются, пока вы не включите превью, и никогда не покидают ваш Mac.",
        emptyTitle: "Нет запущенных сессий",
        emptyDetail: "Запустите Claude Code или Codex в терминале или редакторе, и сессия появится здесь.",
        generating: "Работает",
        runningTool: "Выполняется",
        waitingPermission: "Просит разрешения",
        waitingInput: "Ждёт вас",
        finished: "Готово",
        idle: "Простаивает",
        limited: "Лимит исчерпан",
        resumesFormat: "продолжит в %@",
        limitsSetting: "Показывать лимиты тарифа",
        limitsSettingHint: "Показывает лимит Claude, Codex или Grok на полоске, когда он почти исчерпан, и сообщает, когда продолжит сессия, остановленная на лимите. Если раздел «ИИ-агенты» выключен, остров всё равно читает лимиты для этого.",
        allow: "Разрешить",
        alwaysAllow: "Всегда",
        alwaysOn: "Всегда: ВКЛ",
        alwaysOnHelp: "⌘T. Разрешает каждый запрос этой задачи Codex по мере поступления. Выключается, когда задача завершится.",
        alwaysOffHelp: "Все запросы этой задачи Codex разрешаются. Нажмите, чтобы выключить.",
        cancelAlways: "Отменить",
        cancelAlwaysHelp: "Больше не разрешать запросы этой задачи автоматически.",
        deny: "Отклонить",
        plan: "План на одобрение",
        approvePlan: "Одобрить",
        keepPlanning: "Продолжить планирование",
        planAuto: "Авторежим",
        planAutoHelp: "Одобрить план и перейти в авторежим, где действия Claude проверяет модель-рецензент, а не вы.",
        planAcceptEdits: "Принимать правки",
        planAcceptEditsHelp: "Одобрить план и разрешить Claude править файлы без вопросов.",
        planBypass: "Обход",
        planBypassHelp: "Одобрить план и включить bypass permissions, чтобы Claude ничего не спрашивал.",
        planManual: "Вручную",
        planManualHelp: "Одобрить план, и Claude будет спрашивать перед каждой правкой.",
        answerInTerminal: "Ответьте на это в терминале.",
        question: "Claude спрашивает",
        questionCodex: "Codex спрашивает",
        pickAny: "Выберите все подходящие",
        ownAnswer: "Или напишите свой ответ…",
        sendAnswer: "Ответить",
        skip: "Пропустить",
        questionHint: "Ваш ответ уходит прямо к Claude. Return отправляет написанное, а ⌘N пропускает вопрос.",
        questionHintCodex: "Ваш ответ уходит прямо к Codex. Return отправляет написанное, а ⌘N пропускает вопрос.",
        open: "Открыть",
        enlarge: "Увеличить",
        leftRunningFormat: "Ещё работают: %d",
        showDetails: "Показать подробности",
        hideDetails: "Скрыть подробности",
        rename: "Переименовать",
        renamePlaceholder: "Название сессии",
        conversation: "Разговор",
        noMessages: "Пока ничего не сказано.",
        answer: "Сводка",
        showAllFormat: "Показать все %d",
        showLess: "Показать меньше",
        shrink: "Уменьшить",
        smallerText: "Уменьшить текст",
        largerText: "Увеличить текст",
        sendShortcut: "⌘↩ отправляет",
        pasteImages: "⌘V или перетащите, чтобы добавить изображения",
        removeImage: "Удалить изображение",
        imageFormat: "Изображение %d",
        imageUnavailable: "Изображение недоступно",
        send: "Отправить",
        replyPlaceholder: "Ответить Claude…",
        replyPlaceholderCodex: "Ответить Codex…",
        replyUnavailable: "Ответы пока не доходят до этой сессии",
        replyUnavailableFormat: "Ответы в %@ пока недоступны",
        replyKittyRemote: "Чтобы отвечать, включите удалённое управление в kitty.conf",
        openInFormat: "Открыть в %@",
        replyWhileWaiting: "Сначала ответьте на запрос",
        replyWhileDialog: "Сначала закройте диалог в терминале",
        tasksFormat: "Задачи: %1$d из %2$d",
        subagents: "Субагенты",
        moreSubagentsFormat: "Ещё %d",
        recentTools: "Недавние",
        lastReply: "Последний ответ",
        previewsOff: "Включите превью в Настройках, чтобы видеть, что написал Claude.",
        previewsOffCodex: "Включите превью в Настройках, чтобы видеть, что написал Codex.",
        permissionNotice: "Просит разрешения",
        inputNotice: "Ждёт вас",
        finishedNotice: "Готово",
        finishedAfterFormat: "Готово за %@",
        liveActivity: "Показывать сессии рядом с камерой",
        autoExpand: "Открывать остров, когда сессия ждёт вас",
        autoExpandHint: "Уже открытую страницу он не заменит.",
        waitingSound: "Звук, когда сессия ждёт",
        waitingSoundHint: "Воспроизводит короткий звук, когда сессия просит разрешения, задаёт вопрос или ждёт одобрения плана. Звука нет, когда ход просто заканчивается, когда остров уже показывает эту сессию и когда впереди вкладка терминала самой сессии.",
        waitingSoundChoice: "Звук",
        playSound: "Воспроизвести",
        contentPreview: "Показывать превью",
        contentPreviewHint: "Показывает заголовки, команды, имена файлов и разговор. Они хранятся в памяти и удаляются, когда вы выключаете этот параметр.",
        hooksTitle: "Хуки Claude Code",
        hooksHint: "Хуки позволяют острову показывать, какой инструмент работает, отвечать на запросы разрешений и на вопросы Claude. Они добавляются в settings.json каждого аккаунта Claude ниже, рядом с вашими хуками, после резервной копии. Если приложение не запущено, Claude Code спрашивает в терминале как обычно.",
        hooksInstalled: "Установлено",
        hooksMissing: "Не установлено",
        installHooks: "Установить хуки",
        removeHooks: "Удалить хуки",
        hooksFailedFormat: "Не удалось изменить настройки: %@",
        shortcutsHint: "⌘Y разрешает, а ⌘N отклоняет, даже если впереди другое приложение.",
        shortcutsHintAlways: "⌘Y разрешает, ⌘T выбирает «Всегда», а ⌘N отклоняет, даже если впереди другое приложение.",
        shortcutsHintPlanFormat: "⌘Y одобряет в режиме «%@», а ⌘N продолжает планирование, даже если впереди другое приложение.",
        commandCut: "Слишком длинная, чтобы показать здесь. Откройте всю команду, прежде чем разрешать.",
        commandControls: "Содержит невидимые символы. Откройте всю команду, чтобы увидеть их, прежде чем разрешать.",
        commandIncomplete: "Агент прислал команду не целиком, поэтому здесь её нельзя разрешить. Отклоните её или ответьте в агенте.",
        commandTooLarge: "Слишком большая, чтобы открыть здесь, поэтому здесь её нельзя разрешить. Отклоните её или ответьте в агенте.",
        commandOpen: "Вся команда. Невидимые символы показаны как ⟦U+XXXX⟧.",
        showCommand: "Показать всё",
        hideCommand: "Скрыть",
        openingCommand: "Открывается…",
        commandOpenFailed: "Не удалось открыть команду. «Разрешить» остаётся недоступным.",
        shortcutsHintInspect: "⌘N отклоняет. «Разрешить» работает с кнопок, когда вся команда открыта.",
        shortcutsHintDenyOnly: "⌘N отклоняет, даже если впереди другое приложение.",
        sendFailed: "Не удалось связаться с этим терминалом",
        sendWhileWaiting: "Сейчас сессия ждёт ответа на запрос. Сначала ответьте на него.",
        sendTypedAsked: "Сессия сначала начала что-то спрашивать. Ваши слова в её поле ввода и не отправлены.",
        sendTypedNotSent: "Ваши слова в её поле ввода, но нажать Return не удалось.",
        bridgeTitle: "Расширение для редактора",
        bridgeHint: "Ответы сессиям в терминале VS Code, Cursor, Windsurf или Antigravity проходят через небольшое расширение, которое входит в это приложение. Оно показывает терминал или печатает в него, только когда вы об этом просите.",
        codexHint: "Устанавливать ничего не нужно. Пока Codex открыт, остров общается с его сервером приложения, поэтому подтверждения и ответы идут в сам Codex, а не через терминал.",
        codexConnected: "Подключено",
        codexNotRunning: "Запускается вместе с Codex",
        codexNotFound: "Не найден на этом Mac",
        installBridge: "Установить расширение",
        updateBridge: "Обновить расширение",
        settingsUnreadable: "Не удаётся прочитать settings.json, поэтому он не изменён",
        settingsBusy: "Claude Code всё время менял settings.json",
        settingsNoBackup: "Не удалось сохранить копию settings.json, поэтому он не изменён",
        bridgeMissing: "В приложении нет расширения",
        editorMissingFormat: "%@ не установлен",
        bridgePackageFailed: "Не удалось упаковать расширение",
        bridgeRefusedFormat: "%@ отклонил расширение",
        bridgeNoEditors: "На этом Mac нет VS Code, Cursor, Windsurf или Antigravity",
        openFailed: "Не удалось найти это окно",
        backgroundMark: "В фоне",
        backgroundHelp: "Работает в фоне без терминала. «Открыть» подключает терминал.",
        backgroundStopped: "Остановлена",
        backgroundFailed: "Сбой",
        backgroundNeedsReply: "Ждёт ответа",
        logs: "Логи",
        logsTitle: "Последний вывод",
        logsEmpty: "Пока ничего не выведено",
        logsGone: "Остановленная сессия не хранит вывод. Откройте её, чтобы вернуть.",
        stopSession: "Остановить",
        stopConfirm: "Остановить эту сессию? Разговор сохранится, и «Открыть» вернёт её.",
        removeSession: "Удалить",
        removeConfirm: "Удалить эту сессию насовсем? Claude Code удалит её, а также её worktree, если это безопасно.",
        keepSession: "Оставить",
        replyEnded: "Откройте эту сессию, чтобы продолжить её",
        commandFailed: "Claude Code не смог это сделать",
        newSession: "Новая сессия",
        chooseFolder: "Папка",
        browseFolder: "Обзор…",
        noRecentFolders: "Недавних проектов пока нет",
        firstPrompt: "Первый запрос (необязательно)",
        firstPromptRequired: "Первый запрос",
        runInBackground: "В фоне",
        runInTerminal: "В терминале",
        backgroundOffHelp: "В Claude Code выключен Agent View, поэтому сессии можно запускать только в терминале.",
        startSession: "Запустить",
        folderNotTrusted: "Claude Code пока не доверяет этой папке. Один раз запустите его в ней в терминале и подтвердите.",
        ownWorktree: "Отдельный worktree",
        ownWorktreeHelp: "Запускает сессию в отдельном git worktree, чтобы сессии одного проекта не меняли файлы друг друга.",
        worktreeNamePlaceholder: "Имя worktree",
        worktreeNotRepo: "Это не git-репозиторий, поэтому сессия работает в самой папке.",
        worktreeFromHead: "Незакоммиченные изменения останутся здесь. Worktree начинается с последнего коммита.",
        worktreeFailed: "Не удалось создать worktree",
        worktreeMark: "Worktree",
        openWorktree: "Открыть папку",
        copyBranch: "Скопировать ветку",
        branchCopied: "Скопировано",
        removeWorktree: "Удалить worktree",
        removeWorktreeConfirm: "Удалить этот worktree? Его ветка останется со всеми коммитами.",
        worktreeUnsaved: "В этом worktree есть несохранённые изменения. Всё равно удалить?",
        removeAnyway: "Всё равно удалить",
        agentPicker: "Агент",
        modelPicker: "Модель",
        defaultModel: "По умолчанию",
        effortPicker: "Усилия",
        defaultEffort: "По умолчанию",
        backgroundNeedsPrompt: "В фоне сессии нужен первый запрос.",
        codexNotStarted: "Фоновый сервер Codex не запустился. Попробуйте вариант «В терминале».",
        codexFailed: "Codex не смог запустить сессию",
        background: "В фоне",
        buddies: "Друг для каждой сессии",
        buddiesHint: "Каждая сессия и каждый субагент получают своего друга в случайном наряде: Clawd для Claude Code, маленький робот для Codex. Нажмите на него на странице сессии, чтобы сменить наряд.",
        wardrobe: "Гардероб",
        dressUp: "Сменить наряд",
        dressUpFormat: "Сменить наряд: %@",
        surpriseMe: "Наугад",
        ownOutfit: "Вернуть исходный наряд",
        goToSession: "Перейти",
        shellTitle: "Панцирь",
        hatTitle: "Головной убор",
        eyewearTitle: "Очки и маски",
        extrasTitle: "Аксессуары",
        nothing: "Нет",
        shells: [
            .amber: "Янтарь",
            .clay: "Глина",
            .coral: "Коралл",
            .iris: "Ирис",
            .midnight: "Полночь",
            .mint: "Мята",
            .moss: "Мох",
            .orchid: "Орхидея",
            .rose: "Роза",
            .sky: "Небо",
            .teal: "Бирюза",
        ],
        hats: [
            .beanie: "Шапка",
            .beret: "Берет",
            .bowEars: "Мышиные ушки с бантом",
            .cap: "Кепка",
            .chef: "Поварской колпак",
            .crown: "Корона",
            .doomHood: "Капюшон Доктора Дума",
            .lokiHorns: "Рога Локи",
            .mouseEars: "Мышиные ушки",
            .party: "Праздничный колпак",
            .propeller: "Кепка с пропеллером",
            .sorcererHat: "Шляпа волшебника",
            .santaHat: "Шапка Санты",
            .pirateHat: "Пиратская шляпа",
            .cowboyHat: "Ковбойская шляпа",
            .graduationCap: "Академическая шапочка",
            .halo: "Нимб",
            .bunnyEars: "Заячьи уши",
            .elfHat: "Колпак эльфа",
            .antlers: "Оленьи рога",
            .earmuffs: "Меховые наушники",
            .treeHat: "Ёлка",
            .snowPile: "Шапка снега",
            .thorHelmet: "Шлем Тора",
            .topHat: "Цилиндр",
            .wonderTiara: "Тиара Чудо-женщины",
        ],
        eyewears: [
            .anaglyph: "3D-очки",
            .batmanMask: "Маска Бэтмена",
            .blackPantherMask: "Маска Чёрной Пантеры",
            .captainMask: "Маска Капитана Америка",
            .daredevilMask: "Маска Сорвиголовы",
            .deadpoolMask: "Маска Дэдпула",
            .doomMask: "Маска Доктора Дума",
            .flashMask: "Маска Флэша",
            .glasses: "Очки",
            .greenLanternMask: "Маска Зелёного Фонаря",
            .ironManMask: "Маска Железного человека",
            .monocle: "Монокль",
            .robinMask: "Маска Робина",
            .heartGlasses: "Очки-сердечки",
            .catEyeGlasses: "Очки «кошачий глаз»",
            .pixelShades: "Пиксельные очки",
            .skiGoggles: "Горнолыжная маска",
            .eyePatch: "Повязка на глаз",
            .redNose: "Красный нос",
            .whiteBeard: "Белая борода",
            .round: "Круглые очки",
            .shades: "Солнцезащитные очки",
            .spiderManMask: "Маска Человека-паука",
            .starLordMask: "Маска Звёздного Лорда",
            .venomMask: "Маска Венома",
            .wolverineMask: "Маска Росомахи",
        ],
        extras: [
            .aquamanTrident: "Трезубец Аквамена",
            .batarang: "Бэтаранг Бэтмена",
            .batmanCape: "Плащ Бэтмена",
            .bow: "Бантик",
            .bowTie: "Галстук-бабочка",
            .captainShield: "Щит Капитана Америка",
            .coffee: "Кофе",
            .doomCape: "Плащ Доктора Дума",
            .fairyWand: "Волшебная палочка",
            .flashEmblem: "Молния Флэша",
            .flower: "Цветок",
            .hawkeyeBow: "Лук Соколиного Глаза",
            .headphones: "Наушники",
            .ironReactor: "Дуговой реактор Железного человека",
            .lanternEmblem: "Эмблема Зелёного Фонаря",
            .lanternRing: "Кольцо Зелёного Фонаря",
            .magicLamp: "Волшебная лампа",
            .balloon: "Воздушный шарик",
            .iceCream: "Мороженое",
            .candyCane: "Леденцовая трость",
            .lollipop: "Леденец",
            .giftBox: "Подарок",
            .pizza: "Кусок пиццы",
            .stringLights: "Гирлянда",
            .cocoa: "Какао",
            .snowball: "Снежок",
            .sparkler: "Бенгальский огонь",
            .mjolnir: "Тор / Мьёльнир",
            .scarf: "Шарф",
            .strangeCape: "Плащ Доктора Стрэнджа",
            .strangeSpell: "Заклинание Доктора Стрэнджа",
            .supermanCape: "Плащ Супермена",
            .supermanEmblem: "Эмблема Супермена",
            .thorCape: "Плащ Тора",
            .webShooter: "Паутина Человека-паука",
            .wolverineClaws: "Когти Росомахи",
        ]
    ).with {
        $0.language = .ru
        $0.progressStyle = "Прогресс задач"
        $0.progressStyleHint = "Как список задач сессии отображается в её строке."
        $0.progressRing = "Кольцо"
        $0.progressDots = "Точки"
        $0.progressBar = "Полоса"
        $0.awayCard = "Пока вас не было"
        $0.awayCardHint = "Когда вы вернётесь с экрана блокировки или после перерыва, одна карточка покажет, что сделали ваши сессии."
        $0.awayMinutes = "Перерыв от"
        $0.autoExpandOpeningHint = "Когда параметр выключен, сессии только показывают уведомление, включая карточку «Пока вас не было». Остров открывается, когда вы нажимаете на него."
        $0.contextUse = "Показывать заполнение контекста"
        $0.contextUseHint = "Небольшое кольцо у каждой сессии показывает, насколько заполнен разговор, и становится жёлтым, а затем красным, прежде чем агент его сожмёт."
        $0.contextLabel = "Контекст"
        $0.contextFullFormat = "Контекст заполнен на %d%%"
        $0.contextSoonFormat = "%@ скоро сожмёт этот разговор"
        $0.compactedAtFormat = "Сжато в %@"
        $0.teamTitle = "Команда"
        $0.teamTasksTitle = "Задачи"
        $0.teamWorking = "Работает"
        $0.teamIdle = "Простаивает"
        $0.teamWaiting = "Ждёт вас"
        $0.teamFailed = "Сбой"
        $0.teamShutDown = "Завершён"
        $0.teamTasksFormat = "Команда · задачи: %1$d из %2$d"
        $0.teamMembersOne = "Команда · %d участник"
        $0.teamMembersFew = "Команда · %d участника"
        $0.teamMembersMany = "Команда · %d участников"
        $0.teamAsksFormat = "Просит использовать %@"
        $0.teamFailedDetail = "Остановлен из-за ошибки"
        $0.teamShutDownDetail = "Покинул команду"
        $0.teamFree = "Ждёт задачу"
        $0.teamBusy = "Занят"
        $0.teamAskerAfter = " спрашивает"
        $0.teamWantsToRunFormat = "%1$@ хочет запустить %2$@"
        $0.teamAnswerInLead = "Ответьте в терминале ведущего."
        $0.teamReplyLeadOnly = "Чтобы обратиться к участнику внутри ведущего, ответьте ведущему."
        $0.teamReplyToFormat = "Ответ для %@…"
        $0.teamOpenPaneFormat = "Открыть панель %@"
        $0.teamReplyFailed = "Не удалось связаться с его панелью"
        $0.teamUnowned = "Пока никто"
        $0.teamSend = "Отправить"
        $0.hooksTeamEvents = "Также слушает команды агентов: TeammateIdle, TaskCreated и TaskCompleted. Openbar пропускает каждое из этих событий."
        $0.stop = "Остановить"
        $0.stopHold = "Удерживайте, чтобы остановить этот ход"
        $0.stoppedByYou = "Остановлено вами"
        $0.compact = "Сжать"
        $0.compactInstructions = "Что сохранить в сводке (необязательно)"
        $0.stopFailed = "Не удалось связаться. Сделайте это в её терминале."
        $0.stopInTerminal = "Остановите её в терминале"
        $0.quietMenu = "Отключить звук или скрыть"
        $0.quietMute = "Отключить звук"
        $0.quietUnmute = "Включить звук"
        $0.quietHide = "Скрыть"
        $0.quietUnhide = "Показать снова"
        $0.quietMuteFolder = "Отключить звук для этой папки"
        $0.quietUnmuteFolder = "Включить звук для этой папки"
        $0.quietHideFolder = "Скрыть эту папку"
        $0.quietUnhideFolder = "Больше не скрывать эту папку"
        $0.quietMuted = "Без звука"
        $0.quietMutedByFolder = "Без звука вместе с папкой"
        $0.quietHidden = "Скрыто"
        $0.quietShowHidden = "Показать"
        $0.quietHideAgain = "Скрыть снова"
        $0.quietHiddenCountFormat = "Скрыто: %d"
        $0.noticeFromFormat = "Уведомление от %@"
        $0.questionFromFormat = "Вопрос от %@"
        $0.noticeNow = "сейчас"
        $0.noticeDismiss = "Закрыть"
        $0.noticeYes = "Да"
        $0.noticeNo = "Нет"
        $0.noticeLeftFormat = "Осталось %@"
        $0.cliTitle = "Инструмент командной строки"
        $0.cliCaption = "Скрипты и агенты могут публиковать здесь уведомления и задавать вопросы с помощью openbar notify, openbar ask и openbar mcp."
        $0.cliInstall = "Установить"
        $0.cliUninstall = "Удалить"
        $0.cliNotInstalled = "Не установлен"
        $0.cliInstalledFormat = "Установлен в %@"
        $0.cliOccupiedFormat = "В %@ уже есть что-то другое"
        $0.cliCancelled = "Отменено"
        $0.cliFailedFormat = "Не удалось: %@"
        $0.cliMissing = "В этой копии Openbar нет инструмента командной строки."
        $0.cliDocs = "Как это работает"
        $0.quietFolders = "Папки без звука и скрытые папки"
        $0.quietFoldersCaption = "Папка включает свои подпапки и git worktree. Сессии без звука остаются в списке, но без звуков, острова и напоминаний. Скрытые пропадают из списка, а их запросы разрешений уходят в терминал."
        $0.quietFoldersEmpty = "Папок пока нет. Выберите «Отключить звук для этой папки» в меню сессии или добавьте папку ниже."
        $0.quietAddFolder = "Добавить папку…"
        $0.quietRemove = "Убрать папку"
        $0.quietHours = "Тихие часы"
        $0.quietHoursCaption = "Без звуков, и остров не открывается сам. Сессии по-прежнему обновляются в списке, а напоминания ждут."
        $0.quietFrom = "С"
        $0.quietTo = "До"
        $0.quietDays = "Дни"
        $0.quietAsksThrough = "Пропускать запросы разрешений"
        $0.quietAsksThroughCaption = "Агент, который не может продолжить без вас, всё равно открывает остров. Завершённые ходы и вопросы проходят тихо."
        $0.quietFocus = "Также при включённом Фокусировании"
        $0.quietFocusCaption = "Используется то же определение, что и для напоминаний. Без разрешения «Универсальный доступ» учитывается только расписание."
        $0.detachedAttach = "Подключить"
        $0.detachedMark = "отключена"
        $0.detachedHelpFormat = "Ни один терминал не показывает эту сессию %@. «Подключить» откроет её в новом окне."
        $0.attachFailed = "Не удалось открыть терминал"
        $0.inMultiplexerFormat = "В панели %@"
        $0.awayWaiting = "ждёт вас"
        $0.awayError = "остановлена из-за ошибки"
        $0.awayLimited = "достигла лимита"
        $0.awayFinished = "завершена"
        $0.awayWorking = "ещё работает"
        $0.awayClose = "Закрыть"
        $0.minutesFormat = "%d мин"
        $0.hoursMinutesFormat = "%1$d ч %2$d мин"
        $0.awayFilesFormat = "Изменено файлов: %d"
        $0.handoff = "Итоги"
        $0.handoffWholeSession = "Вся сессия"
        $0.handoffNothingChecked = "Ничего не проверено"
        $0.handoffTurnChanges = "Изменения за этот ход"
        $0.handoffBack = "Назад"
        $0.handoffOpenTask = "Незавершённая задача"
        $0.handoffPassed = "без ошибок"
        $0.handoffFailed = "с ошибками"
        $0.handoffUnknown = "без известного результата"
        $0.handoffRunning = "в процессе"
        $0.handoffFilesOne = "%d файл"
        $0.handoffFilesFew = "%d файла"
        $0.handoffFilesMany = "%d файлов"
        $0.handoffOpenFormat = "Осталось: %d"
        $0.checkTests = "Тесты"
        $0.checkBuild = "Сборка"
        $0.checkLint = "Линтер"
        $0.checkTypecheck = "Проверка типов"
        $0.checkFormat = "Форматирование"
        $0.handoffCheckFailedFormat = "%@: ошибка"
        $0.groupSessions = "Группировать сессии"
        $0.groupNone = "Одним списком"
        $0.groupByProject = "По проектам"
        $0.groupByAgent = "По агентам"
        $0.groupingSetting = "Группировать список"
        $0.groupingSettingHint = "Сессии одного проекта или одного агента собираются под заголовком, который можно свернуть."
        $0.groupFolded = "Свёрнуто"
        $0.groupOpen = "Развёрнуто"
        $0.groupOpenHint = "Показывает сессии группы."
        $0.groupFoldHint = "Скрывает сессии группы."
        $0.groupCountFormat = "Сессий: %d"
        $0.groupWaitingFormat = "Ждут вас: %d"
        $0.remindersSetting = "Напоминать"
        $0.remindersSettingHint = "Если сессия ждёт, а никто не реагирует, остров снова открывается на ней и воспроизводит её звук. Но не тогда, когда впереди её вкладка терминала или экран заблокирован."
        $0.remindPermission = "Разрешение без ответа"
        $0.remindQuestion = "Вопрос без ответа"
        $0.remindFinished = "Завершённый ход, который никто не посмотрел"
        $0.remindAfter = "Напомнить через"
        $0.remindEvery = "Напоминать снова"
        $0.remindOnce = "Один раз"
        $0.remindEveryFormat = "Раз в %d мин"
        $0.remindDuringFocus = "Также во время Фокусирования"
        $0.remindDuringFocusHint = "Напоминает, когда включено Фокусирование или «Не беспокоить». Иначе напоминание ждёт, пока режим не выключится."
        $0.reminderStill = "Всё ещё ждёт"
        $0.reminderTitleFormat = "Ожидающих сессий: %d"
        $0.placementSetting = "Где показывать сессии"
        $0.placementSettingHint = "Сессии показываются в острове, в панели под собственным значком в строке меню или и там, и там. Строка меню работает, даже когда остров выключен."
        $0.placementIsland = "Остров"
        $0.placementMenuBar = "Строка меню"
        $0.placementBoth = "Оба"
        $0.menuBarOpens = "Открывать панель, когда сессия ждёт вас"
        $0.menuBarOpensHint = "Только когда вы на рабочем столе или в Openbar, как и остров. Иначе значок пульсирует, а запрос ждёт."
        $0.menuBarItemName = "Сессии Openbar"
        $0.menuBarWaitingNone = "Вас ничего не ждёт"
        $0.menuBarWaitingOne = "%d сессия ждёт вас"
        $0.menuBarWaitingFew = "%d сессии ждут вас"
        $0.menuBarWaitingMany = "%d сессий ждут вас"
        $0.menuBarOpenSessions = "Открыть сессии"
        $0.menuBarOpenAsk = "Открыть"
        $0.menuBarSettings = "Настройки сессий…"
        $0.menuBarAsksAction = "Показать ожидающие запросы"
        $0.menuBarAnnouncementFormat = "%@ ждёт вас"
        $0.queueTitleFormat = "Ждут: %d"
        $0.allowAll = "Разрешить все"
        $0.allowAllHelp = "Разрешает запросы, которые выглядят безопасными. Остальные ждут вас здесь."
        $0.batchApprovals = "Недавние пакетные разрешения"
        $0.batchApprovalsHint = "Каждый запрос, пропущенный через «Разрешить все» в очереди, от новых к старым, с полной командой или путями к файлам. Запросы, разрешённые по одному, сюда не попадают. На этом Mac хранятся последние 500."
        $0.batchApprovalsEmpty = "Через «Разрешить все» пока ничего не проходило."
        $0.batchApprovalsClear = "Очистить"
        $0.batchApprovalsCountFormat = "Разрешено: %d"
        $0.queueHeldBackFormat = "Оставлено вам: %d"
        $0.queueReview = "Просмотреть"
        $0.queueOpenHelp = "Открыть этот запрос на странице его сессии"
        $0.riskUnassessed = "Ещё не проверено"
        $0.riskRule = "Ваши настройки требуют спрашивать"
        $0.riskDeletes = "Удаляет файлы"
        $0.riskOutside = "За пределами проекта"
        $0.riskNetwork = "Использует сеть"
        $0.riskSystem = "Меняет систему"
        $0.riskRunsCode = "Запускает собранный код"
        $0.riskUnfamiliar = "Незнакомый инструмент"
        $0.autoMark = "авто"
        $0.autoMarkHelpCodex = "Здесь Codex работает с выключенными подтверждениями. Остров пропускает его запросы разрешений, но по-прежнему показывает вам его вопросы."
        $0.autoMarkHelpClaude = "Здесь Claude Code работает в режиме bypass permissions. Остров пропускает его запросы разрешений, но по-прежнему показывает вам его вопросы."
        $0.letThroughTitle = "Пропущено"
        $0.letThroughAlways = "Всегда продолжать"
        $0.moreLetThroughFormat = "Ещё %d"
        $0.rulesTitle = "Правила"
        $0.rulesCaption = "Разрешайте, уточняйте или запрещайте запросы любого агента до появления карточки. Запрет сильнее разрешения, а цепочка команд или перенаправление никогда не подходят под разрешение. Правила хранятся в Openbar и не меняют настройки агентов."
        $0.rulesEmpty = "Правил пока нет."
        $0.ruleNew = "Новое правило"
        $0.ruleAdd = "Добавить правило"
        $0.ruleRemove = "Удалить правило"
        $0.ruleFolder = "Папка"
        $0.ruleAgents = "Агенты"
        $0.ruleAllProjects = "Все проекты"
        $0.ruleAllAgents = "Все агенты"
        $0.ruleOutside = "Только вне проекта"
        $0.ruleRefused = "Только простые слова: без ; | & > < $, кавычек и скобок."
        $0.ruleActionLabel = "Действие"
        $0.ruleWhat = "Совпадает с"
        $0.makeRule = "Создать правило…"
        $0.byRuleTitle = "По правилу"
        $0.ruleAllow = "Разрешить"
        $0.ruleAsk = "Спросить"
        $0.ruleDeny = "Запретить"
        $0.ruleCommand = "Команда"
        $0.ruleEdit = "Изменение файла"
        $0.ruleTool = "Инструмент"
        $0.rulePatternCommand = "Первые слова, например npm test"
        $0.rulePatternEdit = "Файл или папка, например src или *.env"
        $0.rulePatternTool = "Имя инструмента, например WebFetch"
        $0.allowedByRuleFormat = "Разрешено правилом: %@"
        $0.deniedByRuleFormat = "Запрещено правилом: %@"
        $0.continueAtFormat = "Продолжить в %@"
        $0.continueTitle = "Продолжить после лимита"
        $0.continueSwitch = "Продолжить самостоятельно"
        $0.continueInFormat = "Продолжит через %@"
        $0.continueSending = "Продолжаем…"
        $0.continuedFormat = "Продолжено в %@."
        $0.continuedLateFormat = "Продолжено с опозданием, в %@: компьютер спал во время сброса."
        $0.continueGaveUp = "Лимит сразу сработал снова, Openbar больше не пытается."
        $0.continueFailed = "Openbar не смог ввести текст в сессию."
        $0.continueAfterLimitSetting = "Продолжать после сброса лимита"
        $0.continueAfterLimitCaption = "Когда сессия останавливается на лимите плана, Openbar вводит ответ через минуту после сброса лимита."
        $0.continueAfterLimitOff = "Выкл."
        $0.continueAfterLimitAsk = "Спрашивать для каждой сессии"
        $0.continueAfterLimitAlways = "Всегда"
        $0.continueAfterLimitText = "Ответ"
        $0.continueAfterLimitTextCaption = "Что Openbar вводит в сессию."
        $0.laterStartNow = "Запустить сейчас"
        $0.laterStartAt = "Запустить в…"
        $0.laterToday = "Сегодня"
        $0.laterTomorrow = "Завтра"
        $0.laterLimitReset = "Когда сбросится мой лимит"
        $0.laterHour = "Час"
        $0.laterMinute = "Минута"
        $0.laterScheduleFormat = "Запустить в %@"
        $0.laterCancel = "Отмена"
        $0.laterPast = "Это время уже прошло."
        $0.laterFull = "Openbar не может запланировать больше сессий."
        $0.scheduledTitle = "Запланировано"
        $0.scheduledInFormat = "через %@"
        $0.scheduledAtResetFormat = "При сбросе лимита, %@"
        $0.scheduledMissedFormat = "Пропущено в %@"
        $0.scheduledMissedHelp = "В это время Openbar был закрыт или компьютер спал."
        $0.scheduledFailedFormat = "Не запустилась: %@"
        $0.scheduledStarting = "Запуск…"
        $0.scheduledNoPrompt = "Без первого запроса"
        $0.scheduledEdit = "Изменить"
        $0.scheduledSkip = "Пропустить"
        $0.scheduledSave = "Сохранить"
        $0.scheduledCountFormat = "Запланировано: %@"
        $0.worktreeCopyFiles = "Копируемые файлы"
        $0.worktreeCopyFilesHelp = "Каждый новый worktree этого репозитория получает копию этих игнорируемых файлов."
        $0.worktreeCopyFilesNone = "Игнорируемые файлы, такие как .env, не попадут в worktree, если их не добавить."
        $0.worktreeCopyFilesNoMatch = "Нет игнорируемых файлов, подходящих под эти шаблоны."
        $0.worktreeCopyShared = "Из .worktreeinclude в репозитории"
        $0.worktreeCopyAdd = "Добавить файл или шаблон"
        $0.worktreeCopyRemoveFormat = "Не копировать %@"
        $0.worktreeCopyRefused = "Укажите путь или шаблон внутри репозитория."
        $0.worktreeSetupCommand = "Команда подготовки"
        $0.worktreeSetupCommandHelp = "Выполняется в каждом новом worktree перед запуском агента."
        $0.worktreeSetupFromFormat = "Подсказка из %@"
        $0.worktreeSetupClaudeHook = "Здесь worktree для Claude Code создаёт хук WorktreeCreate, поэтому эти настройки не действуют."
        $0.worktreeSettingUpTitle = "Подготовка"
        $0.worktreeSettingUpFormat = "Подготовка: %@"
        $0.worktreeSetupFailedCodeFormat = "Подготовка завершилась с кодом %@"
        $0.worktreeSetupFailed = "Подготовка прервана"
        $0.worktreeSetupNotRun = "Не удалось запустить команду подготовки"
        $0.worktreeSetupInterrupted = "Openbar закрылся во время подготовки"
        $0.worktreeSetupCopyFailed = "Некоторые файлы не удалось скопировать"
        $0.worktreeSetupStartAnyway = "Всё равно запустить"
        $0.worktreeSetupTryAgain = "Повторить"
        $0.worktreeSetupCopiedFormat = "Скопировано: %@"
        $0.worktreeSetupMissedFormat = "Не скопировано: %@"
        $0.worktreeSetupOutput = "Вывод подготовки"
        $0.sendWhenDone = "Отправить, когда закончит"
        $0.queuedTitle = "Уйдёт, когда она закончит"
        $0.queuedSending = "Отправка…"
        $0.queuedRemove = "Убрать"
        $0.unsentTitle = "Неотправленные запросы"
        $0.unsentEnded = "Сессия закончилась раньше, чем он ушёл."
        $0.unsentFailed = "Openbar не смог его отправить."
        $0.unsentCopy = "Копировать"
        $0.unsentCopied = "Скопировано"
        $0.autoModeSetting = "Позволять сессиям в авторежиме работать без острова"
        $0.autoModeSettingHint = "Сессия, запущенная в режиме агента без вопросов, никогда не ждёт в острове: Claude Code с bypass permissions, Codex с выключенными подтверждениями (yolo), Grok CLI в режиме always-approve. Её запросы выполняются сразу и перечисляются на её странице. Вопросы по-прежнему приходят вам."
        $0.alwaysProceedSetting = "Всегда продолжать"
        $0.alwaysProceedSettingHint = "Остров разрешает любой запрос выбранных агентов в любом режиме, не спрашивая вас. Вопросы по-прежнему приходят вам."
        $0.alwaysProceedConfirmTitleFormat = "Всегда продолжать для %@?"
        $0.alwaysProceedConfirmMessageFormat = "Остров будет разрешать каждую команду и каждое изменение файлов, которые запрашивает %@, во всех сессиях и режимах, не показывая их вам. В том числе удаление файлов и доступ к сети. Вопросы по-прежнему приходят вам, а каждый разрешённый запрос отображается на странице сессии."
        $0.alwaysProceedConfirm = "Всегда продолжать"
        $0.cancel = "Отмена"
        $0.alwaysProceedOnWarning = "Включено: запросы этого агента разрешаются без вопросов."
        $0.waitingMinutesFormat = "ждёт %d мин"
        $0.waitingHoursMinutesFormat = "ждёт %1$d ч %2$d мин"
        $0.diffNewFile = "Новый файл"
        $0.diffDeletedFile = "Удаляет файл"
        $0.diffReplacesFile = "Заменяет весь файл"
        $0.diffNewCell = "Новая ячейка"
        $0.diffDeletedCell = "Удаляет ячейку"
        $0.diffEveryMatch = "Все совпадения"
        $0.diffCellFormat = "Ячейка %@"
        $0.diffPlacesFormat = "Мест: %d"
        $0.diffMovesToFormat = "Перемещается в %@"
        $0.diffMoreLinesOne = "… ещё %d строка"
        $0.diffMoreLinesFew = "… ещё %d строки"
        $0.diffMoreLinesMany = "… ещё %d строк"
        $0.diffHiddenLinesOne = "%d строка без изменений"
        $0.diffHiddenLinesFew = "%d строки без изменений"
        $0.diffHiddenLinesMany = "%d строк без изменений"
        $0.diffShowLine = "Показать строку"
        $0.diffShowAllOne = "Показать все строки (%d)"
        $0.diffShowAllFew = "Показать все строки (%d)"
        $0.diffShowAllMany = "Показать все строки (%d)"
        $0.diffShowBelowFormat = "Показать ещё %d строк ниже"
        $0.diffShowAboveFormat = "Показать ещё %d строк выше"
        $0.diffCountsFormat = "Добавлено: %1$d, удалено: %2$d"
        $0.diffAdded = "Добавлено"
        $0.diffRemoved = "Удалено"
        $0.diffUnchanged = "Без изменений"
        $0.diffLineFormat = "%1$@, строка %2$d"
        $0.answerInAgentFormat = "Ответьте на это в %@."
        $0.onlyAgentAnswersFormat = "Ответить на это может только %@."
        $0.originHelpCowork = "Сессия Cowork в Claude Desktop"
        $0.originHelpDesktop = "Сессия во вкладке Code в Claude Desktop"
        $0.claudeDesktopCodeTab = "Сессии вкладки Code"
        $0.claudeDesktopCodeTabHint = "Сессии из вкладки Code в Claude Desktop с меткой Desktop. Они приходят через хуки Claude Code, поэтому на запросы разрешений можно отвечать в острове."
        $0.claudeDesktopCowork = "Читать сессии Cowork"
        $0.claudeDesktopCoworkHint = "Читает файлы сессий, которые Claude Desktop хранит для Cowork, ничего в них не меняя, чтобы показать сессии, активные в последние несколько минут. Cowork задаёт вопросы и принимает ответы только в Claude Desktop."
        $0.replyInAgentFormat = "Ответить в %@"
        $0.agentHooksOutdated = "Нужно обновление"
        $0.tryAgain = "Повторить"
        $0.agentOff = "Выкл."
        $0.agentTurningOff = "Выключение…"
        $0.agentConnected = "Подключено"
        $0.agentConnectedNotFound = "Подключено, но не найдено на этом Mac"
        $0.agentUpdating = "Обновление…"
        $0.agentConnecting = "Подключение…"
        $0.opensInTerminalFormat = "%@ откроется в терминале с вашим первым запросом."
        $0.agentHooksUnreadable = "Не удалось прочитать его настройки"
        $0.agentsTitle = "Другие агенты"
        $0.agentsHint = "Каждый агент, установленный на этом Mac, подключается сам: остров добавляет свои хуки или плагин рядом с вашими, предварительно сделав резервную копию. Если выключить агента, удаляется только то, что добавил остров."
        $0.agentHintGemini = "Хуки в ~/.gemini/settings.json рядом с вашими. Сессии показывают, что выполняется и когда Gemini CLI ждёт вас. «Разрешить», «Всегда» и «Отклонить» нажимают клавиши его запроса там, где терминал их принимает (Gemini CLI 0.66 или новее); в остальных случаях вы отвечаете в Gemini CLI. Ответы печатаются в его терминале."
        $0.agentHintCopilot = "Собственный файл хуков острова в ~/.copilot/hooks. Сессии показывают, что выполняется и когда Copilot CLI ждёт вас. «Разрешить», «Всегда» и «Отклонить» нажимают клавиши его запроса там, где терминал их принимает (Copilot CLI 1.0.105 или новее); в остальных случаях вы отвечаете в Copilot CLI. Ответы печатаются в его терминале."
        $0.agentHintOpenCode = "Собственный плагин острова в ~/.config/opencode/plugins. Он показывает, что делает каждая сессия, и позволяет разрешать или отклонять запросы разрешений OpenCode и отправлять ответы из острова."
        $0.agentHintCursor = "Хуки в ~/.cursor/hooks.json рядом с вашими, для агента Cursor и cursor-agent. Подтверждения остаются в Cursor; «Открыть» переносит вас туда."
        $0.agentHintPi = "Собственное расширение острова в ~/.pi/agent/extensions. Оно показывает, что делает каждая сессия, и отправляет ответы из острова; Pi не запрашивает разрешений, а на диалог, открытый другим расширением, отвечают в Pi."
        $0.agentHintVibe = "Хуки в ~/.vibe/hooks.toml после ваших. Сессии показывают, что выполняется и когда Mistral Vibe ждёт вас. В сессиях, запущенных через «Новая сессия», на подтверждения и вопросы можно отвечать здесь, через сервер приложения Vibe; в сессиях, которые вы запускаете сами, отвечают в терминале, и ответы печатаются там же."
        $0.agentHintDevin = "Хуки в ~/.config/devin/config.json рядом с вашими. Сессии показывают, что выполняется и когда Devin CLI ждёт вас; на запросы разрешений вы отвечаете в терминале, и ответы печатаются там же."
        $0.agentHintGrok = "Хуки в собственном файле острова в ~/.grok/hooks. Сессии показывают, что выполняется и когда Grok CLI ждёт вас. «Разрешить» и «Отклонить» нажимают Return или Ctrl-C в его запросе в Terminal, iTerm2, tmux, zellij, WezTerm или kitty; в остальных случаях вы отвечаете в Grok CLI. На его вопросы отвечают там же, а ответы печатаются в его терминале."
        $0.agentHintZCode = "Хуки в ~/.zcode/cli/config.json рядом с вашими, для zcode и приложения ZCode. Сессии показывают, что выполняется и когда ZCode ждёт вас. «Разрешить», «Отклонить» и ответы на его вопросы доступны здесь и в ZCode: срабатывает первый ответ. Ответы печатаются в терминале сессии zcode."
        $0.agentHintQwen = "Хуки в ~/.qwen/settings.json рядом с вашими, для qwen. Сессии показывают, что выполняется и когда Qwen Code ждёт вас. «Разрешить» и «Отклонить» доступны в острове, который удерживает запрос Qwen Code, пока вы не ответите: нажмите «Открыть», чтобы вместо этого ответить в Qwen Code. На его вопросы и планы тоже можно отвечать в острове, клавишами, которые печатаются в его терминале; ответы печатаются туда же."
        $0.agentInEditorFormat = "%@ в %@"
        $0.agentHintCline = "В Cline ничего не добавляется: остров читает сессии, которые Cline хранит в ~/.cline, из VS Code (и редакторов на его основе) и из cline. В CLI «Одобрить», «Отклонить» и ответы на его вопросы доступны в острове через клавиши, которые печатаются в его терминале, или через хаб Cline; ответы идут тем же путём. Расширение спрашивает в собственной панели, куда ведёт «Открыть»."
        $0.agentHintKimi = "Хуки в ~/.kimi-code/config.toml рядом с вашими, для kimi, kimi web и приложения Kimi Code. Сессии показывают, что выполняется и когда Kimi Code ждёт вас. «Разрешить», «Всегда», «Отклонить», ответы на его вопросы и планы доступны в острове: через клавиши, которые печатаются в его терминале в Terminal, iTerm2, tmux, zellij, WezTerm или kitty, и через собственный сервер Kimi в kimi web и приложении. Ответы идут тем же путём. Kimi Code для VS Code спрашивает в собственной панели, куда ведёт «Открыть»."
        $0.agentHintGoose = "В Goose ничего не добавляется: остров читает сессии, которые Goose хранит в ~/.local/share/goose, из goose session, goose run, его настольного приложения и goose acp в вашем редакторе. В CLI «Разрешить», «Всегда» и «Отклонить» доступны в острове через клавиши, которые печатаются в его терминале, и ответы идут тем же путём. Настольное приложение и редакторы спрашивают в собственных окнах, куда ведёт «Открыть»."
        $0.agentHintOpenClaw = "Собственный плагин острова в ~/.openclaw/extensions, включённый в openclaw.json рядом с вашими настройками. Сессии из openclaw tui, Control UI и ваших чат-приложений показывают, что выполняется и когда OpenClaw ждёт вас. «Разрешить», «Всегда» и «Отклонить» доступны в острове для команд, о которых спрашивает OpenClaw, когда вы включите его exec approvals, а ответы уходят прямо в сессию."
        $0.agentHintAider = "В Aider ничего не добавляется: остров находит aider по его процессу и читает историю чата и его терминал. На его вопросы «да/нет» можно отвечать в острове клавишами, которые печатаются в его терминале в Terminal, iTerm2, tmux, WezTerm или kitty, где остров может прочитать вопрос с экрана; в остальных случаях вы отвечаете в Aider. Ответы тоже печатаются там."
        $0.agentHintAmp = "Собственный плагин острова в ~/.config/amp/plugins, для amp и раннеров, которые обслуживают ваши треды Amp. Треды показывают, что выполняется и когда Amp ждёт вас. По умолчанию Amp ничего не спрашивает; на то, что спрашивают ваши правила или плагины, отвечают в Amp, куда ведёт «Открыть». Ответы уходят прямо в тред."
        $0.agentHintDeepSeek = "Собственный плагин острова в ~/.dsh, который загружается одной строкой в ~/.dsh/cordis.patch.yml рядом с вашими, для dsh web, приложения DeepSeek Harness, dsh headless и dsh acp. Сессии показывают, что выполняется и когда DeepSeek Harness ждёт вас. «Разрешить», «Отклонить» и ответы на его вопросы доступны в острове и в его собственном окне: срабатывает первый ответ. Ответы уходят прямо в сессию. Изменение плагина дойдёт до уже запущенного dsh после его перезапуска."
        $0.agentHintCodeBuddy = "Хуки в ~/.codebuddy/settings.json рядом с вашими, для codebuddy и CodeBuddy IDE. Сессии показывают, что выполняется и когда CodeBuddy ждёт вас. «Разрешить» и «Отклонить» доступны в острове, который удерживает запрос CodeBuddy Code, пока вы не ответите: нажмите «Открыть», чтобы вместо этого ответить в CodeBuddy. На его вопросы и планы тоже можно отвечать в острове, клавишами в iTerm2, tmux, zellij, WezTerm, kitty или Alacritty; ответы печатаются в его терминале. IDE спрашивает в собственном окне."
        $0.agentHintCommandCode = "Собственный мод острова в ~/.commandcode/mods, для cmd, cmd -p и cmd acp. Сессии показывают, что выполняется и когда Command Code ждёт вас. «Разрешить», «Отклонить» и ответы на его вопросы доступны в острове, который удерживает запрос Command Code, пока вы не ответите: нажмите «Открыть», чтобы вместо этого ответить в Command Code. На план и проверки безопасности Command Code отвечают в Command Code. Ответы уходят прямо в сессию. Уже запущенная сессия подхватит мод после перезапуска."
        $0.agentHintMiniMax = "Хуки в ~/.minimax/hooks.json рядом с вашими, для mcode. Сессии показывают, что выполняется и когда MiniMax ждёт вас. «Разрешить» и «Отклонить» доступны в острове несколько секунд: столько MiniMax ждёт хук. После этого MiniMax спрашивает в своём терминале, где остров всё ещё отвечает клавишами в iTerm2, tmux, zellij, WezTerm, kitty или Alacritty. На его вопросы и планы отвечают так же. Ответы печатаются в его терминале."
        $0.agentHintMiMo = "Собственный плагин острова в ~/.config/mimocode/plugins, для mimo и приложения Xiaomi MiMo на движке MiMo Code. Сессии показывают, что выполняется и когда MiMo ждёт вас. «Разрешить», «Отклонить» и ответы на его вопросы доступны в острове и в MiMo: срабатывает первый ответ. Ответы уходят прямо в сессию. MiMo загружает плагины при запуске: после «Установить» один раз перезапустите уже работающий mimo или Xiaomi MiMo."
        $0.agentHintOhMyPi = "Собственное расширение острова в ~/.omp/agent/extensions, для omp. Сессии показывают, что выполняется и когда Oh My Pi ждёт вас. «Разрешить», «Отклонить», планы и ответы на его вопросы доступны в острове и в Oh My Pi: срабатывает первый ответ. На форму, которую остров не может показать, проверку безопасности или папку с ограниченным доступом отвечают в Oh My Pi. Ответы уходят прямо в сессию. Уже запущенная сессия подхватит расширение после перезапуска."
        $0.agentHintQoder = "Хуки в ~/.qoder/settings.json рядом с вашими, для qodercli и Qoder IDE. Сессии показывают, что выполняется и когда Qoder ждёт вас. «Разрешить», «Отклонить», «Всегда», ответы на его вопросы и планы доступны в острове и в Qoder: срабатывает первый ответ. Ответы печатаются в его терминале. IDE спрашивает в собственном окне. Для Qoder CN или QoderWork добавьте ~/.qoder-cn или ~/.qoderwork на странице «Хуки»."
        $0.agentHintKilo = "Собственный плагин острова в ~/.config/kilo, для kilo, Kilo Desktop и Kilo Code в VS Code и JetBrains, которые запускают kilo внутри. Сессии показывают, что выполняется и когда Kilo ждёт вас. «Разрешить», «Отклонить», ответы на его вопросы и планы доступны в острове и в Kilo: срабатывает первый ответ. Ответы уходят прямо в сессию. Kilo загружает плагины при запуске: после «Установить» один раз перезапустите уже работающий kilo, Kilo Desktop или редактор."
        $0.agentHintTrae = "Хуки в ~/.trae/hooks.json рядом с вашими, для TRAE IDE, режима SOLO и окна Agent. Trae запускает их, когда вы включите Settings › Hooks › Global в Trae. Сессии показывают, что выполняется и когда Trae ждёт вас; на его подтверждения и вопросы отвечают в Trae. Для TRAE CN добавьте ~/.trae-cn на странице «Хуки»."
        $0.agentHintTraeCli = "Хуки в ~/.trae/cli/hooks.json рядом с вашими, для traecli. TRAE CLI один раз просит доверять новым хукам: выберите Trust all и продолжите. Сессии показывают, что выполняется и когда TRAE CLI ждёт вас. «Разрешить» и «Отклонить» доступны в острове, который удерживает запрос TRAE CLI, пока вы не ответите; если открыть сессию, он спросит в своём терминале. На его вопросы и планы отвечают там же, и ответы печатаются туда же."
        $0.agentHintKiro = "Собственный файл хуков острова в ~/.kiro/hooks, для kiro-cli. Сессии показывают, что выполняется и когда Kiro CLI ждёт вас. «Разрешить» и «Отклонить» доступны в острове, который удерживает запрос Kiro, пока вы не ответите; если открыть сессию, Kiro спросит в своём терминале, где остров всё ещё может ответить клавишами в Terminal, iTerm2, tmux, zellij, WezTerm или kitty. Ответы тоже печатаются там."
        $0.agentHintDroid = "Хуки в ~/.factory рядом с вашими, для droid. Сессии показывают, что выполняется и когда Factory Droid ждёт вас. «Разрешить», «Отклонить», ответы на его вопросы и спецификации доступны в острове через клавиши, которые печатаются в его терминале в Terminal, iTerm2, tmux, zellij, WezTerm или kitty; в остальных случаях вы отвечаете в Factory Droid. Ответы тоже печатаются там."
        $0.agentHintHermes = "Хуки в ~/.hermes/config.yaml рядом с вашими, для hermes, его терминального интерфейса и приложения. Hermes один раз просит разрешить каждый новый хук: ответьте y в его терминале или один раз выполните hermes --accept-hooks. До этого его приложение и шлюз их пропускают. «Разрешить», «Отклонить» и ответы на его вопросы доступны в острове, в его терминальном интерфейсе, Ink UI и приложении. Пароль sudo по-прежнему вводится в Hermes. Чаты, на которые он отвечает в Telegram, Discord и подобных сервисах, не отображаются."
        $0.hermesOff = "Если включить, хуки острова добавятся в ~/.hermes/config.yaml рядом с вашими. Затем Hermes один раз спросит в своём терминале, прежде чем запускать каждый из них."
        $0.hermesWaitingFormat = "Хуков острова, ещё не разрешённых в Hermes: %d. Пока он их пропускает. Ответьте y, когда hermes спросит в терминале, или один раз выполните hermes --accept-hooks."
        $0.hermesApproved = "Hermes запускает хуки острова. На его запросы разрешений и вопросы можно отвечать в острове."
        $0.agentHintAntigravity = "Хуки в ~/.gemini/config/hooks.json рядом с вашими, для приложения Antigravity, его IDE и agy. Сессии показывают, что выполняет его агент; подтверждения остаются в Antigravity, и «Открыть» переносит вас туда."
        $0.stepProject = "Проект"
        $0.stepAgent = "Агент"
        $0.stepOptions = "Параметры"
        $0.stepPrompt = "Запрос"
        $0.stepsLabel = "Шаги"
        $0.stepLabelFormat = "Шаг %1$d из %2$d: %3$@"
        $0.previousStep = "Назад"
        $0.nextStep = "Далее"
        $0.rememberedProject = "Запустится как в прошлый раз. Нажмите, чтобы перейти к запросу."
        $0.safeCommands = "Безопасные команды"
        $0.safeCommandsHelp = "Выполняются без вопросов, только в этой сессии. Всё остальное по-прежнему спрашивается здесь."
        $0.safeCountOne = "%d безопасная команда"
        $0.safeCountFew = "%d безопасные команды"
        $0.safeCountMany = "%d безопасных команд"
        $0.addCommand = "Добавить команду"
        $0.removeCommand = "Удалить"
        $0.commandRefused = "Только простые команды: без кавычек, ; | & > $ и *."
        $0.replyWarpMultiplexer = "Ответы доходят до Warp, когда сессия работает внутри tmux или zellij"
        $0.unsureNotShownFormat = "Не удалось убедиться, что вкладка %@ этой сессии впереди, поэтому ничего не напечатано"
        $0.unsureSeveralFormat = "Несколько вкладок %@ похожи на вкладку этой сессии, поэтому ничего не напечатано"
        $0.unsureTakenFormat = "Во вкладке %@ этой сессии поверх неё работает что-то другое, поэтому ничего не напечатано"
        $0.replyJetBrainsBridge = "Чтобы отвечать, установите мост JetBrains"
        $0.replyJetBrainsRestartFormat = "Чтобы отвечать, перезапустите %@"
        $0.bridgeSettings = "Настройки"
        $0.jetbrainsTitle = "Мост JetBrains"
        $0.jetbrainsNone = "IDE JetBrains не найдены"
        $0.jetbrainsHint = "«Открыть» находит окно проекта сессии в любой IDE JetBrains. С плагином-мостом оно также выбирает вкладку терминала, а ответы печатаются в неё. IDE загружает плагин при перезапуске."
        $0.installPlugin = "Установить плагин"
        $0.updatePlugin = "Обновить плагин"
        $0.removeBridge = "Удалить"
        $0.jetbrainsRestartFormat = "Перезапустите %@, чтобы загрузить его"
        $0.jetbrainsRestartRemovedFormat = "Перезапустите %@, чтобы выгрузить его"
        $0.jetbrainsMissing = "В этой сборке Openbar нет моста JetBrains."
        $0.recentShow = "Недавние сессии"
        $0.recentBack = "Запущенные сессии"
        $0.recentSearch = "Поиск"
        $0.recentResume = "Продолжить"
        $0.recentBackground = "Продолжить в фоне"
        $0.recentFork = "Форк"
        $0.recentFolder = "Открыть папку"
        $0.recentCopy = "Скопировать команду продолжения"
        $0.recentCopied = "Скопировано"
        $0.recentHide = "Скрыть"
        $0.recentHidden = "Скрыто"
        $0.recentUndo = "Отменить"
        $0.recentClear = "Очистить недавние"
        $0.recentClearConfirmFormat = "Очистить: %d"
        $0.recentEmptyTitle = "Недавних сессий нет"
        $0.recentEmptyDetail = "Сессии появляются здесь, когда завершаются."
        $0.recentNoMatches = "Ничего не найдено"
        $0.recentFinished = "Завершена"
        $0.recentStopped = "Остановлена"
        $0.recentLimit = "Достигнут лимит"
        $0.recentLimitResetsFormat = "Лимит сбросится: %@"
        $0.recentWorktreeGone = "Worktree удалён"
        $0.recentRecreate = "Создать заново"
        $0.recentMainFolder = "Основная папка"
        $0.recentFolderGone = "Папки больше нет"
        $0.recentFailed = "Не получилось"
        $0.recentMore = "Ещё"
        $0.recentAskPlaceholder = "Что сделать дальше?"
        $0.recentSetting = "Недавние сессии"
        $0.recentSettingHelp = "Завершённые сессии, готовые к продолжению. Скрытие или очистка никогда не затрагивает собственные файлы агента."
        $0.recentDays = "Хранить"
        $0.recentDaysOne = "%d день"
        $0.recentDaysFew = "%d дня"
        $0.recentDaysMany = "%d дней"
        $0.running = "Работает"
        $0.runningStop = "Остановить"
        $0.runningStopHold = "Удерживайте, чтобы остановить вместе со всем, что он запустил"
        $0.runningStopFailed = "Не удалось остановить. Удерживайте, чтобы повторить."
        $0.runningOpenPortFormat = "Открыть %@ в браузере"
        $0.runningCountFormat = "Работает: %d"
        $0.endedMark = "Завершён"
        $0.endedReply = "Агент завершился; то, что он оставил работать, ниже."
        $0.runningGuess = "Не под агентом: сопоставлено по папке и времени начала сеанса. Остановите его там, где он запущен."
        $0.asksYou = "Есть вопрос"
        $0.shortSummary = "Краткий итог"
        $0.shortSummaryCaption = "Одно предложение о каждом завершённом ходе: что сделано и что сессии нужно от вас."
        $0.shortSummaryFound = "Когда он есть"
        $0.shortSummaryAsk = "Просить агента"
        $0.shortSummaryAskCaption = "Каждый запрос также просит агента закончить ответ одной строкой для Openbar. Это расходует немного токенов, и строка видна в терминале."
        $0.shortSummaryPreviewsFormat = "Сначала включите «%@»."
    }
}
