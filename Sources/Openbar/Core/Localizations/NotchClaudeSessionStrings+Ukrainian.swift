// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let uk = NotchClaudeSessionStrings(
        title: "Сеанси",
        summary: "Запущені сеанси Claude Code і Codex і те, що кожному з них потрібно від вас.",
        settingsDescription: "Читає стан, який Claude Code і Codex зберігають для кожного запущеного сеансу на цьому Mac. Запити й відповіді не читаються, доки ви не ввімкнете попередній перегляд, і ніколи не залишають ваш Mac.",
        emptyTitle: "Немає запущених сеансів",
        emptyDetail: "Запустіть Claude Code або Codex у терміналі чи редакторі, і сеанс з’явиться тут.",
        generating: "Працює",
        runningTool: "Виконується",
        waitingPermission: "Потрібен дозвіл",
        waitingInput: "Чекає на вас",
        finished: "Готово",
        idle: "Неактивно",
        limited: "Ліміт вичерпано",
        resumesFormat: "продовжить о %@",
        limitsSetting: "Показувати ліміти плану",
        limitsSettingHint: "Показує ліміт Claude, Codex або Grok на смужці, коли він наближається, і повідомляє, коли продовжиться сеанс, зупинений на ліміті. Якщо розділ ШІ вимкнено, острівець однаково читає ліміти для цього.",
        allow: "Дозволити",
        alwaysAllow: "Завжди",
        alwaysOn: "Завжди: УВІМК.",
        alwaysOnHelp: "⌘T. Дозволяє кожен запит цього завдання Codex, щойно він надходить. Вимикається, коли завдання завершується.",
        alwaysOffHelp: "Дозволяються всі запити цього завдання Codex. Клацніть, щоб вимкнути.",
        cancelAlways: "Скасувати",
        cancelAlwaysHelp: "Більше не дозволяти запити цього завдання автоматично.",
        deny: "Відхилити",
        plan: "План на схвалення",
        approvePlan: "Схвалити",
        keepPlanning: "Планувати далі",
        planAuto: "Автоматичний режим",
        planAutoHelp: "Схвалити план і перейти в автоматичний режим, де модель-рецензент перевіряє дії Claude замість того, щоб питати вас.",
        planAcceptEdits: "Приймати зміни",
        planAcceptEditsHelp: "Схвалити план і дозволити Claude редагувати файли без запитів.",
        planBypass: "Обхід дозволів",
        planBypassHelp: "Схвалити план і обійти дозволи, щоб Claude нічого не питав.",
        planManual: "Вручну",
        planManualHelp: "Схвалити план, і Claude питатиме перед кожною зміною.",
        answerInTerminal: "Дайте відповідь у терміналі.",
        question: "Claude питає",
        questionCodex: "Codex питає",
        pickAny: "Виберіть усі, що підходять",
        ownAnswer: "Або напишіть власну відповідь…",
        sendAnswer: "Відповісти",
        skip: "Пропустити",
        questionHint: "Ваша відповідь іде просто до Claude. Return надсилає написане, а ⌘N пропускає питання.",
        questionHintCodex: "Ваша відповідь іде просто до Codex. Return надсилає написане, а ⌘N пропускає питання.",
        open: "Відкрити",
        enlarge: "Збільшити",
        leftRunningFormat: "Залишено запущеними: %d",
        showDetails: "Показати деталі",
        hideDetails: "Сховати деталі",
        rename: "Перейменувати",
        renamePlaceholder: "Назвіть цей сеанс",
        conversation: "Розмова",
        noMessages: "Ще нічого не сказано.",
        answer: "Підсумок",
        showAllFormat: "Показати всі (%d)",
        showLess: "Показати менше",
        shrink: "Зменшити",
        smallerText: "Менший текст",
        largerText: "Більший текст",
        sendShortcut: "⌘↩ надсилає",
        pasteImages: "⌘V або перетягніть, щоб додати зображення",
        removeImage: "Видалити зображення",
        imageFormat: "Зображення %d",
        imageUnavailable: "Зображення недоступне",
        send: "Надіслати",
        replyPlaceholder: "Відповісти Claude…",
        replyPlaceholderCodex: "Відповісти Codex…",
        replyUnavailable: "Відповіді поки не доходять до цього сеансу",
        replyUnavailableFormat: "Відповіді в %@ поки недоступні",
        replyKittyRemote: "Щоб відповідати, увімкніть віддалене керування в kitty.conf",
        openInFormat: "Відкрити в %@",
        replyWhileWaiting: "Спочатку дайте відповідь на запит",
        replyWhileDialog: "Спочатку закрийте діалог у терміналі",
        tasksFormat: "Завдань: %1$d з %2$d",
        subagents: "Підагенти",
        moreSubagentsFormat: "Ще %d",
        recentTools: "Нещодавні",
        lastReply: "Остання відповідь",
        previewsOff: "Увімкніть попередній перегляд у Налаштуваннях, щоб побачити, що написав Claude.",
        previewsOffCodex: "Увімкніть попередній перегляд у Налаштуваннях, щоб побачити, що написав Codex.",
        permissionNotice: "Потрібен дозвіл",
        inputNotice: "Чекає на вас",
        finishedNotice: "Готово",
        finishedAfterFormat: "Готово за %@",
        liveActivity: "Показувати сеанси біля камери",
        autoExpand: "Відкривати острівець, коли сеанс чекає на вас",
        autoExpandHint: "Він не замінить сторінку, яку ви вже відкрили.",
        waitingSound: "Звук, коли сеанс чекає",
        waitingSoundHint: "Відтворює короткий звук, коли сеанс просить дозволу, ставить питання або чекає, поки ви схвалите план. Мовчить, коли хід просто завершується, коли острівець уже показує сеанс і коли вкладка термінала цього сеансу на передньому плані.",
        waitingSoundChoice: "Звук",
        playSound: "Відтворити",
        contentPreview: "Показувати попередній перегляд",
        contentPreviewHint: "Показує назви, команди, імена файлів і розмову. Вони зберігаються в пам’яті й очищуються, коли ви це вимикаєте.",
        hooksTitle: "Хуки Claude Code",
        hooksHint: "Хуки дають острівцю змогу показувати, який інструмент працює, відповідати на запити дозволів і на питання Claude. Вони додаються до settings.json кожного облікового запису Claude нижче, поруч із вашими власними хуками, після створення резервної копії. Коли програма не запущена, Claude Code питає в терміналі, як зазвичай.",
        hooksInstalled: "Встановлено",
        hooksMissing: "Не встановлено",
        installHooks: "Встановити хуки",
        removeHooks: "Видалити хуки",
        hooksFailedFormat: "Не вдалося змінити налаштування: %@",
        shortcutsHint: "⌘Y дозволяє, а ⌘N відхиляє, навіть коли попереду інша програма.",
        shortcutsHintAlways: "⌘Y дозволяє, ⌘T вибирає «Завжди», а ⌘N відхиляє, навіть коли попереду інша програма.",
        shortcutsHintPlanFormat: "⌘Y схвалює з варіантом «%@», а ⌘N продовжує планування, навіть коли попереду інша програма.",
        commandCut: "Задовга, щоб показати тут. Відкрийте всю команду, перш ніж дозволити її.",
        commandControls: "Містить невидимі символи. Відкрийте всю команду, щоб побачити їх, перш ніж дозволити її.",
        commandIncomplete: "Агент надіслав команду не повністю, тому її не можна дозволити тут. Відхиліть її або дайте відповідь в агенті.",
        commandTooLarge: "Завелика, щоб відкрити тут, тому її не можна дозволити тут. Відхиліть її або дайте відповідь в агенті.",
        commandOpen: "Уся команда. Невидимі символи показано як ⟦U+XXXX⟧.",
        showCommand: "Показати все",
        hideCommand: "Сховати",
        openingCommand: "Відкриття…",
        commandOpenFailed: "Не вдалося відкрити команду. «Дозволити» лишається вимкненим.",
        shortcutsHintInspect: "⌘N відхиляє. «Дозволити» працює з кнопок, коли всю команду відкрито.",
        shortcutsHintDenyOnly: "⌘N відхиляє, навіть коли попереду інша програма.",
        sendFailed: "Не вдалося зв’язатися з цим терміналом",
        sendWhileWaiting: "Зараз він чекає на відповідь на запит. Спочатку дайте її.",
        sendTypedAsked: "Сесія спершу почала щось питати. Ваші слова в її полі введення й не надіслані.",
        sendTypedNotSent: "Ваші слова в її полі введення, але натиснути Return не вдалося.",
        bridgeTitle: "Розширення для редактора",
        bridgeHint: "Відповіді сеансам у терміналі VS Code, Cursor, Windsurf або Antigravity проходять через невелике розширення, що входить до цієї програми. Воно показує термінал або друкує в ньому, лише коли ви про це просите.",
        codexHint: "Нічого встановлювати не треба. Острівець спілкується із сервером програми, який Codex запускає, поки відкритий, тож схвалення й відповіді надходять просто в Codex, а не через термінал.",
        codexConnected: "Підключено",
        codexNotRunning: "Запускається разом із Codex",
        codexNotFound: "Не знайдено на цьому Mac",
        installBridge: "Встановити розширення",
        updateBridge: "Оновити розширення",
        settingsUnreadable: "Не вдалося прочитати settings.json, тому його не змінено",
        settingsBusy: "Claude Code постійно змінював settings.json",
        settingsNoBackup: "Не вдалося зберегти копію settings.json, тому його не змінено",
        bridgeMissing: "У програмі немає розширення",
        editorMissingFormat: "%@ не встановлено",
        bridgePackageFailed: "Не вдалося запакувати розширення",
        bridgeRefusedFormat: "%@ не прийняв розширення",
        bridgeNoEditors: "На цьому Mac немає VS Code, Cursor, Windsurf або Antigravity",
        openFailed: "Не вдалося знайти це вікно",
        backgroundMark: "У фоні",
        backgroundHelp: "Працює у фоні без термінала. «Відкрити» під’єднує термінал.",
        backgroundStopped: "Зупинено",
        backgroundFailed: "Збій",
        backgroundNeedsReply: "Чекає відповіді",
        logs: "Журнал",
        logsTitle: "Останній вивід",
        logsEmpty: "Поки нічого не виведено",
        logsGone: "Зупинений сеанс не зберігає вивід. Відкрийте його, щоб повернути.",
        stopSession: "Зупинити",
        stopConfirm: "Зупинити цей сеанс? Розмову буде збережено, а «Відкрити» поверне його.",
        removeSession: "Видалити",
        removeConfirm: "Видалити цей сеанс назавжди? Claude Code видалить його, а також його worktree, якщо це безпечно.",
        keepSession: "Залишити",
        replyEnded: "Відкрийте цей сеанс, щоб продовжити його",
        commandFailed: "Claude Code не вдалося це зробити",
        newSession: "Новий сеанс",
        chooseFolder: "Папка",
        browseFolder: "Огляд…",
        noRecentFolders: "Поки немає нещодавніх проєктів",
        firstPrompt: "Перший запит (необов’язково)",
        firstPromptRequired: "Перший запит",
        runInBackground: "У фоні",
        runInTerminal: "У терміналі",
        backgroundOffHelp: "Agent View вимкнено в Claude Code, тому сеанси можна запускати лише в терміналі.",
        startSession: "Запустити",
        folderNotTrusted: "Claude Code ще не довіряє цій папці. Один раз запустіть його в терміналі й погодьтеся.",
        ownWorktree: "Окремий worktree",
        ownWorktreeHelp: "Запускає сеанс в окремому git worktree, щоб сеанси одного проєкту не змінювали файли одне одного.",
        worktreeNamePlaceholder: "Назва worktree",
        worktreeNotRepo: "Це не git-репозиторій, тому сеанс працює в самій папці.",
        worktreeFromHead: "Незакомічені зміни лишаються тут. Worktree починається з останнього коміту.",
        worktreeFailed: "Не вдалося створити worktree",
        worktreeMark: "Worktree",
        openWorktree: "Відкрити папку",
        copyBranch: "Скопіювати гілку",
        branchCopied: "Скопійовано",
        removeWorktree: "Видалити worktree",
        removeWorktreeConfirm: "Видалити цей worktree? Його гілка залишиться разом з усіма комітами.",
        worktreeUnsaved: "У цьому worktree є незбережені зміни. Усе одно видалити?",
        removeAnyway: "Усе одно видалити",
        agentPicker: "Агент",
        modelPicker: "Модель",
        defaultModel: "За замовчуванням",
        effortPicker: "Зусилля",
        defaultEffort: "За замовчуванням",
        backgroundNeedsPrompt: "Для сеансу у фоні потрібен перший запит.",
        codexNotStarted: "Фоновий сервер Codex не запустився. Спробуйте запустити в терміналі.",
        codexFailed: "Codex не вдалося запустити сеанс",
        background: "У фоновому режимі",
        buddies: "Компаньйон для кожного сеансу",
        buddiesHint: "Кожен сеанс і підагент отримує власного компаньйона у випадковому вбранні: Clawd для Claude Code, маленький робот для Codex. Клацніть компаньйона на сторінці його сеансу, щоб змінити вбрання.",
        wardrobe: "Гардероб",
        dressUp: "Змінити вбрання",
        dressUpFormat: "Змінити вбрання: %@",
        surpriseMe: "Здивуй мене",
        ownOutfit: "Повернути початкове вбрання",
        goToSession: "Перейти до сеансу",
        shellTitle: "Панцир",
        hatTitle: "Головний убір",
        eyewearTitle: "Окуляри й маски",
        extrasTitle: "Аксесуари",
        nothing: "Немає",
        shells: [
            .amber: "Бурштин",
            .clay: "Глина",
            .coral: "Корал",
            .iris: "Ірис",
            .midnight: "Опівніч",
            .mint: "М’ята",
            .moss: "Мох",
            .orchid: "Орхідея",
            .rose: "Троянда",
            .sky: "Небо",
            .teal: "Бірюза",
        ],
        hats: [
            .beanie: "Шапка-біні",
            .beret: "Берет",
            .bowEars: "Мишачі вушка з бантиком",
            .cap: "Кепка",
            .chef: "Кухарський ковпак",
            .crown: "Корона",
            .doomHood: "Каптур Доктора Дума",
            .lokiHorns: "Роги Локі",
            .mouseEars: "Мишачі вушка",
            .party: "Святковий ковпачок",
            .propeller: "Кепка з пропелером",
            .sorcererHat: "Капелюх чарівника",
            .santaHat: "Шапка Санти",
            .pirateHat: "Піратський капелюх",
            .cowboyHat: "Ковбойський капелюх",
            .graduationCap: "Академічна шапочка",
            .halo: "Німб",
            .bunnyEars: "Заячі вуха",
            .elfHat: "Ковпак ельфа",
            .antlers: "Оленячі роги",
            .earmuffs: "Хутряні навушники",
            .treeHat: "Ялинка",
            .snowPile: "Шапка снігу",
            .thorHelmet: "Шолом Тора",
            .topHat: "Циліндр",
            .wonderTiara: "Тіара Диво-жінки",
        ],
        eyewears: [
            .anaglyph: "3D-окуляри",
            .batmanMask: "Маска Бетмена",
            .blackPantherMask: "Маска Чорної Пантери",
            .captainMask: "Маска Капітана Америки",
            .daredevilMask: "Маска Шибайголови",
            .deadpoolMask: "Маска Дедпула",
            .doomMask: "Маска Доктора Дума",
            .flashMask: "Маска Флеша",
            .glasses: "Окуляри",
            .greenLanternMask: "Маска Зеленого Ліхтаря",
            .ironManMask: "Маска Залізної людини",
            .monocle: "Монокль",
            .robinMask: "Маска Робіна",
            .heartGlasses: "Окуляри-сердечка",
            .catEyeGlasses: "Окуляри «котяче око»",
            .pixelShades: "Піксельні окуляри",
            .skiGoggles: "Гірськолижна маска",
            .eyePatch: "Пов’язка на око",
            .redNose: "Червоний ніс",
            .whiteBeard: "Біла борода",
            .round: "Круглі окуляри",
            .shades: "Сонцезахисні окуляри",
            .spiderManMask: "Маска Людини-павука",
            .starLordMask: "Маска Стар-Лорда",
            .venomMask: "Маска Венома",
            .wolverineMask: "Маска Росомахи",
        ],
        extras: [
            .aquamanTrident: "Тризуб Аквамена",
            .batarang: "Бетаранг Бетмена",
            .batmanCape: "Плащ Бетмена",
            .bow: "Бантик",
            .bowTie: "Краватка-метелик",
            .captainShield: "Щит Капітана Америки",
            .coffee: "Кава",
            .doomCape: "Плащ Доктора Дума",
            .fairyWand: "Чарівна паличка",
            .flashEmblem: "Блискавка Флеша",
            .flower: "Квітка",
            .hawkeyeBow: "Лук Соколиного Ока",
            .headphones: "Навушники",
            .ironReactor: "Дуговий реактор Залізної людини",
            .lanternEmblem: "Емблема Зеленого Ліхтаря",
            .lanternRing: "Перстень Зеленого Ліхтаря",
            .magicLamp: "Чарівна лампа",
            .balloon: "Повітряна кулька",
            .iceCream: "Морозиво",
            .candyCane: "Льодяникова паличка",
            .lollipop: "Льодяник",
            .giftBox: "Подарунок",
            .pizza: "Шматок піци",
            .stringLights: "Гірлянда",
            .cocoa: "Какао",
            .snowball: "Сніжка",
            .sparkler: "Бенгальський вогонь",
            .mjolnir: "Тор / Мйольнір",
            .scarf: "Шарф",
            .strangeCape: "Плащ Доктора Стренджа",
            .strangeSpell: "Заклинання Доктора Стренджа",
            .supermanCape: "Плащ Супермена",
            .supermanEmblem: "Емблема Супермена",
            .thorCape: "Плащ Тора",
            .webShooter: "Павутина Людини-павука",
            .wolverineClaws: "Кігті Росомахи",
        ]
    ).with {
        $0.language = .uk
        $0.progressStyle = "Прогрес завдань"
        $0.progressStyleHint = "Як список завдань сеансу показується в його рядку."
        $0.progressRing = "Кільце"
        $0.progressDots = "Крапки"
        $0.progressBar = "Смуга"
        $0.awayCard = "Поки вас не було"
        $0.awayCardHint = "Коли ви повертаєтеся з екрана блокування чи після перерви, одна картка показує, що зробили ваші сеанси."
        $0.awayMinutes = "Перерва після"
        $0.autoExpandOpeningHint = "Коли це вимкнено, сеанси лише показують сповіщення, зокрема картку «Поки вас не було». Острівець відкривається, коли ви його клацнете."
        $0.contextUse = "Показувати заповнення контексту"
        $0.contextUseHint = "Невелике кільце на кожному сеансі показує, наскільки заповнена його розмова, і стає жовтим, а потім червоним, перш ніж агент її стисне."
        $0.contextLabel = "Контекст"
        $0.contextFullFormat = "Контекст заповнено на %d%%"
        $0.contextSoonFormat = "%@ незабаром стисне цю розмову"
        $0.compactedAtFormat = "Стиснуто о %@"
        $0.teamTitle = "Команда"
        $0.teamTasksTitle = "Завдання"
        $0.teamWorking = "Працює"
        $0.teamIdle = "Неактивно"
        $0.teamWaiting = "Чекає на вас"
        $0.teamFailed = "Збій"
        $0.teamShutDown = "Завершено"
        $0.teamTasksFormat = "Команда · завдань: %1$d з %2$d"
        $0.teamMembersOne = "Команда · %d учасник"
        $0.teamMembersFew = "Команда · %d учасники"
        $0.teamMembersMany = "Команда · %d учасників"
        $0.teamAsksFormat = "Просить використати %@"
        $0.teamFailedDetail = "Зупинено через помилку"
        $0.teamShutDownDetail = "Вийшов з команди"
        $0.teamFree = "Чекає на завдання"
        $0.teamBusy = "Зайнятий"
        $0.teamAskerAfter = " питає"
        $0.teamWantsToRunFormat = "%1$@ хоче запустити %2$@"
        $0.teamAnswerInLead = "Дайте відповідь у терміналі лідера."
        $0.teamReplyLeadOnly = "Щоб звернутися до учасника всередині лідера, відповідайте лідеру."
        $0.teamReplyToFormat = "Відповісти %@…"
        $0.teamOpenPaneFormat = "Відкрити панель %@"
        $0.teamReplyFailed = "Не вдалося дістатися до його панелі"
        $0.teamUnowned = "Поки нікого"
        $0.teamSend = "Надіслати"
        $0.hooksTeamEvents = "Також отримує події команд агентів: TeammateIdle, TaskCreated і TaskCompleted. Openbar пропускає кожну з них."
        $0.stop = "Зупинити"
        $0.stopHold = "Утримуйте, щоб зупинити цей хід"
        $0.stoppedByYou = "Зупинено вами"
        $0.compact = "Стиснути"
        $0.compactInstructions = "Що залишити в підсумку (необов’язково)"
        $0.stopFailed = "Не вдалося зв’язатися. Зробіть це в його терміналі."
        $0.stopInTerminal = "Зупиніть його в терміналі"
        $0.quietMenu = "Вимкнути звук або сховати"
        $0.quietMute = "Вимкнути звук"
        $0.quietUnmute = "Увімкнути звук"
        $0.quietHide = "Сховати"
        $0.quietUnhide = "Показати знову"
        $0.quietMuteFolder = "Вимкнути звук для цієї папки"
        $0.quietUnmuteFolder = "Увімкнути звук для цієї папки"
        $0.quietHideFolder = "Сховати цю папку"
        $0.quietUnhideFolder = "Більше не ховати цю папку"
        $0.quietMuted = "Без звуку"
        $0.quietMutedByFolder = "Без звуку разом із папкою"
        $0.quietHidden = "Приховано"
        $0.quietShowHidden = "Показати"
        $0.quietHideAgain = "Сховати знову"
        $0.quietHiddenCountFormat = "Приховано: %d"
        $0.noticeFromFormat = "Сповіщення від %@"
        $0.questionFromFormat = "Питання від %@"
        $0.noticeNow = "зараз"
        $0.noticeDismiss = "Закрити"
        $0.noticeYes = "Так"
        $0.noticeNo = "Ні"
        $0.noticeLeftFormat = "Залишилося: %@"
        $0.cliTitle = "Інструмент командного рядка"
        $0.cliCaption = "Скрипти й агенти можуть публікувати тут сповіщення й ставити питання за допомогою openbar notify, openbar ask і openbar mcp."
        $0.cliInstall = "Встановити"
        $0.cliUninstall = "Видалити"
        $0.cliNotInstalled = "Не встановлено"
        $0.cliInstalledFormat = "Встановлено в %@"
        $0.cliOccupiedFormat = "У %@ вже є щось інше"
        $0.cliCancelled = "Скасовано"
        $0.cliFailedFormat = "Не вдалося: %@"
        $0.cliMissing = "У цій копії Openbar немає інструмента командного рядка."
        $0.cliDocs = "Як це працює"
        $0.quietFolders = "Папки без звуку та приховані"
        $0.quietFoldersCaption = "Папка охоплює свої підпапки та git worktree. Сеанси без звуку лишаються в списку, але без звуків, острівця й нагадувань. Приховані зникають зі списку, а їхні запити дозволів ідуть у термінал."
        $0.quietFoldersEmpty = "Папок поки немає. Скористайтеся «Вимкнути звук для цієї папки» в меню сеансу або додайте папку нижче."
        $0.quietAddFolder = "Додати папку…"
        $0.quietRemove = "Прибрати папку"
        $0.quietHours = "Тихі години"
        $0.quietHoursCaption = "Без звуків, і острівець не відкривається сам. Сеанси й далі оновлюються в списку, а нагадування чекають."
        $0.quietFrom = "З"
        $0.quietTo = "До"
        $0.quietDays = "Дні"
        $0.quietAsksThrough = "Пропускати запити дозволів"
        $0.quietAsksThroughCaption = "Агент, що чекає на вас, однаково відкриває острівець. Завершені ходи й питання лишаються тихими."
        $0.quietFocus = "Також коли ввімкнено Зосередження"
        $0.quietFocusCaption = "Використовує те саме визначення, що й нагадування. Без дозволу «Доступність» враховується лише розклад."
        $0.detachedAttach = "Під’єднати"
        $0.detachedMark = "від’єднано"
        $0.detachedHelpFormat = "Жоден термінал не показує цей сеанс %@. «Під’єднати» відкриває його в новому вікні."
        $0.attachFailed = "Не вдалося відкрити термінал"
        $0.inMultiplexerFormat = "У панелі %@"
        $0.awayWaiting = "чекає на вас"
        $0.awayError = "зупинено через помилку"
        $0.awayLimited = "досягнуто ліміту"
        $0.awayFinished = "завершено"
        $0.awayWorking = "ще працює"
        $0.awayClose = "Закрити"
        $0.minutesFormat = "%d хв"
        $0.hoursMinutesFormat = "%1$d год %2$d хв"
        $0.awayFilesFormat = "Змінено файлів: %d"
        $0.handoff = "Звіт"
        $0.handoffWholeSession = "Увесь сеанс"
        $0.handoffNothingChecked = "Нічого не перевірено"
        $0.handoffTurnChanges = "Зміни за цей хід"
        $0.handoffBack = "Назад"
        $0.handoffOpenTask = "Незавершене завдання"
        $0.handoffPassed = "пройдено"
        $0.handoffFailed = "не пройдено"
        $0.handoffUnknown = "виконано, результат невідомий"
        $0.handoffRunning = "виконується"
        $0.handoffFilesOne = "%d файл"
        $0.handoffFilesFew = "%d файли"
        $0.handoffFilesMany = "%d файлів"
        $0.handoffOpenFormat = "Незавершених: %d"
        $0.checkTests = "Тести"
        $0.checkBuild = "Збірка"
        $0.checkLint = "Лінтер"
        $0.checkTypecheck = "Перевірка типів"
        $0.checkFormat = "Форматування"
        $0.handoffCheckFailedFormat = "%@: помилка"
        $0.groupSessions = "Групувати сеанси"
        $0.groupNone = "Один список"
        $0.groupByProject = "За проєктом"
        $0.groupByAgent = "За агентом"
        $0.groupingSetting = "Групувати список"
        $0.groupingSettingHint = "Сеанси одного проєкту або одного агента збираються разом під заголовком, який можна згорнути."
        $0.groupFolded = "Згорнуто"
        $0.groupOpen = "Розгорнуто"
        $0.groupOpenHint = "Показує його сеанси."
        $0.groupFoldHint = "Ховає його сеанси."
        $0.groupCountFormat = "Сеансів: %d"
        $0.groupWaitingFormat = "Чекають на вас: %d"
        $0.remindersSetting = "Нагадувати"
        $0.remindersSettingHint = "Коли сеанс чекає, а ніхто не реагує, острівець знову відкривається на ньому й відтворює його звук. Не нагадує, поки вкладка термінала цього сеансу на передньому плані або екран заблоковано."
        $0.remindPermission = "Дозвіл без відповіді"
        $0.remindQuestion = "Питання без відповіді"
        $0.remindFinished = "Завершений хід, який ніхто не переглянув"
        $0.remindAfter = "Нагадати через"
        $0.remindEvery = "Нагадувати знову"
        $0.remindOnce = "Один раз"
        $0.remindEveryFormat = "Кожні %d хв"
        $0.remindDuringFocus = "Також під час Зосередження"
        $0.remindDuringFocusHint = "Нагадує, коли ввімкнено Зосередження або «Не турбувати». Інакше нагадування чекає, доки режим не вимкнеться."
        $0.reminderStill = "Досі чекає"
        $0.reminderTitleFormat = "Сеансів, що чекають: %d"
        $0.placementSetting = "Де показувати сеанси"
        $0.placementSettingHint = "Сеанси показуються в острівці, на панелі під власним значком на смузі меню або в обох місцях. Смуга меню працює, навіть коли острівець вимкнено."
        $0.placementIsland = "Острівець"
        $0.placementMenuBar = "Смуга меню"
        $0.placementBoth = "Обидва"
        $0.menuBarOpens = "Відкривати панель, коли сеанс чекає на вас"
        $0.menuBarOpensHint = "Лише коли ви на робочому столі або в Openbar, як і острівець. Інакше значок пульсує, а запит чекає."
        $0.menuBarItemName = "Сеанси Openbar"
        $0.menuBarWaitingNone = "На вас нічого не чекає"
        $0.menuBarWaitingOne = "%d сеанс чекає на вас"
        $0.menuBarWaitingFew = "%d сеанси чекають на вас"
        $0.menuBarWaitingMany = "%d сеансів чекають на вас"
        $0.menuBarOpenSessions = "Відкрити сеанси"
        $0.menuBarOpenAsk = "Відкрити"
        $0.menuBarSettings = "Налаштування сеансів…"
        $0.menuBarAsksAction = "Показати запити, що чекають"
        $0.menuBarAnnouncementFormat = "%@ чекає на вас"
        $0.queueTitleFormat = "Чекають: %d"
        $0.allowAll = "Дозволити всі"
        $0.allowAllHelp = "Дозволяє запити, які виглядають безпечними. Решта чекає на вас тут."
        $0.batchApprovals = "Нещодавні пакетні дозволи"
        $0.batchApprovalsHint = "Кожен запит, який «Дозволити всі» пропустило в черзі, від найновішого, з повною командою або шляхами до файлів. Запити, які ви дозволили по одному, тут не показано. На цьому Mac зберігаються останні 500."
        $0.batchApprovalsEmpty = "Через «Дозволити всі» ще нічого не пройшло."
        $0.batchApprovalsClear = "Очистити"
        $0.batchApprovalsCountFormat = "Дозволено: %d"
        $0.queueHeldBackFormat = "Залишено вам: %d"
        $0.queueReview = "Переглянути"
        $0.queueOpenHelp = "Відкрити цей запит на сторінці його сеансу"
        $0.riskUnassessed = "Ще не перевірено"
        $0.riskRule = "Ваші налаштування вимагають запитувати"
        $0.riskDeletes = "Видаляє файли"
        $0.riskOutside = "Поза проєктом"
        $0.riskNetwork = "Використовує мережу"
        $0.riskSystem = "Змінює систему"
        $0.riskRunsCode = "Запускає код, який збирає"
        $0.riskUnfamiliar = "Незнайомий інструмент"
        $0.autoMark = "авто"
        $0.autoMarkHelpCodex = "Codex працює тут із вимкненими схваленнями. Острівець пропускає його запити дозволів і все одно передає вам його питання."
        $0.autoMarkHelpClaude = "Claude Code працює тут у режимі bypass permissions. Острівець пропускає його запити дозволів і все одно передає вам його питання."
        $0.letThroughTitle = "Пропущено"
        $0.letThroughAlways = "Завжди продовжувати"
        $0.moreLetThroughFormat = "Ще %d"
        $0.rulesTitle = "Правила"
        $0.rulesCaption = "Дозволяйте, уточнюйте або забороняйте запити будь-якого агента ще до появи картки. Заборона сильніша за дозвіл, а ланцюжок команд чи перенаправлення ніколи не підпадають під дозвіл. Правила зберігаються в Openbar і не змінюють налаштувань агентів."
        $0.rulesEmpty = "Правил поки немає."
        $0.ruleNew = "Нове правило"
        $0.ruleAdd = "Додати правило"
        $0.ruleRemove = "Видалити правило"
        $0.ruleFolder = "Тека"
        $0.ruleAgents = "Агенти"
        $0.ruleAllProjects = "Усі проєкти"
        $0.ruleAllAgents = "Усі агенти"
        $0.ruleOutside = "Лише поза проєктом"
        $0.ruleRefused = "Лише прості слова: без ; | & > < $, лапок і дужок."
        $0.ruleActionLabel = "Дія"
        $0.ruleWhat = "Збігається з"
        $0.makeRule = "Створити правило…"
        $0.byRuleTitle = "За правилом"
        $0.ruleAllow = "Дозволити"
        $0.ruleAsk = "Запитати"
        $0.ruleDeny = "Заборонити"
        $0.ruleCommand = "Команда"
        $0.ruleEdit = "Зміна файлу"
        $0.ruleTool = "Інструмент"
        $0.rulePatternCommand = "Перші слова, наприклад npm test"
        $0.rulePatternEdit = "Файл або тека, наприклад src чи *.env"
        $0.rulePatternTool = "Назва інструмента, наприклад WebFetch"
        $0.allowedByRuleFormat = "Дозволено правилом: %@"
        $0.deniedByRuleFormat = "Заборонено правилом: %@"
        $0.continueAtFormat = "Продовжити о %@"
        $0.continueTitle = "Продовжити після ліміту"
        $0.continueSwitch = "Продовжити самостійно"
        $0.continueInFormat = "Продовжить через %@"
        $0.continueSending = "Продовжуємо…"
        $0.continuedFormat = "Продовжено о %@."
        $0.continuedLateFormat = "Продовжено із запізненням, о %@: компʼютер спав під час скидання."
        $0.continueGaveUp = "Ліміт одразу спрацював знову, Openbar більше не пробує."
        $0.continueFailed = "Openbar не зміг ввести текст у сесію."
        $0.continueAfterLimitSetting = "Продовжувати після скидання ліміту"
        $0.continueAfterLimitCaption = "Коли сесія зупиняється на ліміті плану, Openbar вводить відповідь через хвилину після скидання ліміту."
        $0.continueAfterLimitOff = "Вимк."
        $0.continueAfterLimitAsk = "Питати для кожної сесії"
        $0.continueAfterLimitAlways = "Завжди"
        $0.continueAfterLimitText = "Відповідь"
        $0.continueAfterLimitTextCaption = "Що Openbar вводить у сесію."
        $0.laterStartNow = "Запустити зараз"
        $0.laterStartAt = "Запустити о…"
        $0.laterToday = "Сьогодні"
        $0.laterTomorrow = "Завтра"
        $0.laterLimitReset = "Коли скинеться мій ліміт"
        $0.laterHour = "Година"
        $0.laterMinute = "Хвилина"
        $0.laterScheduleFormat = "Запустити о %@"
        $0.laterCancel = "Скасувати"
        $0.laterPast = "Цей час уже минув."
        $0.laterFull = "Openbar не може запланувати більше сесій."
        $0.scheduledTitle = "Заплановано"
        $0.scheduledInFormat = "через %@"
        $0.scheduledAtResetFormat = "Під час скидання ліміту, %@"
        $0.scheduledMissedFormat = "Пропущено о %@"
        $0.scheduledMissedHelp = "У цей час Openbar був закритий або комп’ютер спав."
        $0.scheduledFailedFormat = "Не запустилася: %@"
        $0.scheduledStarting = "Запуск…"
        $0.scheduledNoPrompt = "Без першого запиту"
        $0.scheduledEdit = "Змінити"
        $0.scheduledSkip = "Пропустити"
        $0.scheduledSave = "Зберегти"
        $0.scheduledCountFormat = "Заплановано: %@"
        $0.worktreeCopyFiles = "Копійовані файли"
        $0.worktreeCopyFilesHelp = "Кожен новий worktree цього репозиторію отримує копію цих ігнорованих файлів."
        $0.worktreeCopyFilesNone = "Ігноровані файли, як-от .env, не потраплять у worktree, якщо їх не додати."
        $0.worktreeCopyFilesNoMatch = "Немає ігнорованих файлів, що відповідають цим шаблонам."
        $0.worktreeCopyShared = "Із .worktreeinclude у репозиторії"
        $0.worktreeCopyAdd = "Додати файл або шаблон"
        $0.worktreeCopyRemoveFormat = "Не копіювати %@"
        $0.worktreeCopyRefused = "Вкажіть шлях або шаблон усередині репозиторію."
        $0.worktreeSetupCommand = "Команда підготовки"
        $0.worktreeSetupCommandHelp = "Виконується в кожному новому worktree перед запуском агента."
        $0.worktreeSetupFromFormat = "Підказка з %@"
        $0.worktreeSetupClaudeHook = "Тут worktree для Claude Code створює хук WorktreeCreate, тому ці налаштування не діють."
        $0.worktreeSettingUpTitle = "Підготовка"
        $0.worktreeSettingUpFormat = "Підготовка: %@"
        $0.worktreeSetupFailedCodeFormat = "Підготовка завершилася з кодом %@"
        $0.worktreeSetupFailed = "Підготовку перервано"
        $0.worktreeSetupNotRun = "Не вдалося запустити команду підготовки"
        $0.worktreeSetupInterrupted = "Openbar закрився під час підготовки"
        $0.worktreeSetupCopyFailed = "Деякі файли не вдалося скопіювати"
        $0.worktreeSetupStartAnyway = "Усе одно запустити"
        $0.worktreeSetupTryAgain = "Спробувати ще раз"
        $0.worktreeSetupCopiedFormat = "Скопійовано: %@"
        $0.worktreeSetupMissedFormat = "Не скопійовано: %@"
        $0.worktreeSetupOutput = "Вивід підготовки"
        $0.sendWhenDone = "Надіслати, коли закінчить"
        $0.queuedTitle = "Піде, коли вона закінчить"
        $0.queuedSending = "Надсилання…"
        $0.queuedRemove = "Прибрати"
        $0.unsentTitle = "Ненадіслані запити"
        $0.unsentEnded = "Сесія закінчилася раніше, ніж він пішов."
        $0.unsentFailed = "Openbar не зміг його надіслати."
        $0.unsentCopy = "Копіювати"
        $0.unsentCopied = "Скопійовано"
        $0.autoModeSetting = "Дозволити сеансам в автоматичному режимі працювати без острівця"
        $0.autoModeSettingHint = "Сеанс, запущений у режимі агента без запитів, ніколи не чекає на острівці: Claude Code з bypass permissions, Codex із вимкненими схваленнями (yolo), Grok CLI у режимі always-approve. Його запити виконуються одразу й показуються на його сторінці. Питання однаково надходять вам."
        $0.alwaysProceedSetting = "Завжди продовжувати"
        $0.alwaysProceedSettingHint = "Острівець дозволяє кожен запит дозволу вибраних агентів у будь-якому режимі, не питаючи. Питання однаково надходять вам."
        $0.alwaysProceedConfirmTitleFormat = "Завжди продовжувати для %@?"
        $0.alwaysProceedConfirmMessageFormat = "Острівець дозволятиме кожну команду й зміну файлів, які запитує %@, у кожному сеансі й режимі, не показуючи їх вам. Це стосується й видалення файлів та доступу до мережі. Питання однаково надходитимуть вам, а кожен дозволений запит буде показано на сторінці сеансу."
        $0.alwaysProceedConfirm = "Завжди продовжувати"
        $0.cancel = "Скасувати"
        $0.alwaysProceedOnWarning = "Увімкнено: запити цього агента дозволяються без запитань."
        $0.waitingMinutesFormat = "чекає %d хв"
        $0.waitingHoursMinutesFormat = "чекає %1$d год %2$d хв"
        $0.diffNewFile = "Новий файл"
        $0.diffDeletedFile = "Видаляє файл"
        $0.diffReplacesFile = "Замінює весь файл"
        $0.diffNewCell = "Нова клітинка"
        $0.diffDeletedCell = "Видаляє клітинку"
        $0.diffEveryMatch = "Усі збіги"
        $0.diffCellFormat = "Клітинка %@"
        $0.diffPlacesFormat = "Місць: %d"
        $0.diffMovesToFormat = "Переміщується в %@"
        $0.diffMoreLinesOne = "… ще %d рядок"
        $0.diffMoreLinesFew = "… ще %d рядки"
        $0.diffMoreLinesMany = "… ще %d рядків"
        $0.diffHiddenLinesOne = "%d незмінений рядок"
        $0.diffHiddenLinesFew = "%d незмінені рядки"
        $0.diffHiddenLinesMany = "%d незмінених рядків"
        $0.diffShowLine = "Показати рядок"
        $0.diffShowAllOne = "Показати всі %d рядок"
        $0.diffShowAllFew = "Показати всі %d рядки"
        $0.diffShowAllMany = "Показати всі %d рядків"
        $0.diffShowBelowFormat = "Показати ще %d рядків нижче"
        $0.diffShowAboveFormat = "Показати ще %d рядків вище"
        $0.diffCountsFormat = "Додано: %1$d, вилучено: %2$d"
        $0.diffAdded = "Додано"
        $0.diffRemoved = "Вилучено"
        $0.diffUnchanged = "Без змін"
        $0.diffLineFormat = "%1$@, рядок %2$d"
        $0.answerInAgentFormat = "Дайте відповідь у %@."
        $0.onlyAgentAnswersFormat = "Відповісти на це може лише %@."
        $0.originHelpCowork = "Сеанс Cowork у Claude Desktop"
        $0.originHelpDesktop = "Сеанс у вкладці Code в Claude Desktop"
        $0.claudeDesktopCodeTab = "Сеанси вкладки Code"
        $0.claudeDesktopCodeTabHint = "Сеанси з вкладки Code у Claude Desktop, з міткою Desktop. Вони надходять через хуки Claude Code, тож на запити дозволів можна відповідати на острівці."
        $0.claudeDesktopCowork = "Читати сеанси Cowork"
        $0.claudeDesktopCoworkHint = "Читає файли сеансів, які Claude Desktop зберігає для Cowork, нічого в них не змінюючи, щоб показати сеанси, активні протягом останніх кількох хвилин. Cowork питає й приймає відповіді лише в Claude Desktop."
        $0.replyInAgentFormat = "Відповісти в %@"
        $0.agentHooksOutdated = "Потрібне оновлення"
        $0.tryAgain = "Спробувати ще раз"
        $0.agentOff = "Вимкнено"
        $0.agentTurningOff = "Вимкнення…"
        $0.agentConnected = "Підключено"
        $0.agentConnectedNotFound = "Підключено, але на цьому Mac не знайдено"
        $0.agentUpdating = "Оновлення…"
        $0.agentConnecting = "Підключення…"
        $0.opensInTerminalFormat = "%@ відкривається в терміналі з вашим першим запитом."
        $0.agentHooksUnreadable = "Не вдалося прочитати його налаштування"
        $0.agentsTitle = "Інші агенти"
        $0.agentsHint = "Кожен агент, встановлений на цьому Mac, підключається окремо: острівець додає його хуки або плагін поруч із вашими, після резервного копіювання. Вимкнення агента прибирає лише те, що додав острівець."
        $0.agentHintGemini = "Хуки в ~/.gemini/settings.json, поруч із вашими. Сеанси показують, що виконується і коли Gemini CLI чекає на вас. «Дозволити», «Завжди» й «Відхилити» натискають клавіші його запиту там, де термінал їх приймає (Gemini CLI 0.66 або новіший); деінде ви відповідаєте в Gemini CLI. Відповіді вводяться в його термінал."
        $0.agentHintCopilot = "Власний файл хуків острівця в ~/.copilot/hooks. Сеанси показують, що виконується і коли Copilot CLI чекає на вас. «Дозволити», «Завжди» й «Відхилити» натискають клавіші його запиту там, де термінал їх приймає (Copilot CLI 1.0.105 або новіший); деінде ви відповідаєте в Copilot CLI. Відповіді вводяться в його термінал."
        $0.agentHintOpenCode = "Власний плагін острівця в ~/.config/opencode/plugins. Він показує, що робить кожен сеанс, і дає змогу дозволяти чи відхиляти запити дозволів OpenCode та надсилати відповіді з острівця."
        $0.agentHintCursor = "Хуки в ~/.cursor/hooks.json, поруч із вашими, для агента Cursor і cursor-agent. Схвалення лишаються в Cursor; «Відкрити» переносить вас туди."
        $0.agentHintPi = "Власне розширення острівця в ~/.pi/agent/extensions. Воно показує, що робить кожен сеанс, і надсилає відповіді з острівця; Pi не запитує дозволів, а на діалог, відкритий іншим розширенням, відповідають у Pi."
        $0.agentHintVibe = "Хуки в ~/.vibe/hooks.toml, після ваших. Сеанси показують, що виконується і коли Mistral Vibe чекає на вас. У сеансах, запущених через «Новий сеанс», на його схвалення й питання можна відповідати тут, через сервер програми Vibe; у сеансах, які ви запускаєте самі, відповідають у терміналі, і відповіді вводяться туди."
        $0.agentHintDevin = "Хуки в ~/.config/devin/config.json, поруч із вашими. Сеанси показують, що виконується і коли Devin CLI чекає на вас; на його запити дозволів ви відповідаєте в терміналі, і відповіді вводяться туди."
        $0.agentHintGrok = "Хуки у власному файлі острівця в ~/.grok/hooks. Сеанси показують, що виконується і коли Grok CLI чекає на вас. «Дозволити» й «Відхилити» натискають Return або Ctrl-C у його запиті в Terminal, iTerm2, tmux, zellij, WezTerm або kitty; деінде ви відповідаєте в Grok CLI. На його питання відповідають там, а відповіді вводяться в його термінал."
        $0.agentHintZCode = "Хуки в ~/.zcode/cli/config.json, поруч із вашими, для zcode і програми ZCode. Сеанси показують, що виконується і коли ZCode чекає на вас. «Дозволити», «Відхилити» та відповіді на його питання можна вибрати тут або в ZCode, враховується перша відповідь; відповіді вводяться в термінал сеансу zcode."
        $0.agentHintQwen = "Хуки в ~/.qwen/settings.json, поруч із вашими, для qwen. Сеанси показують, що виконується і коли Qwen Code чекає на вас. «Дозволити» й «Відхилити» вибирають на острівці, який утримує запит Qwen Code, доки ви не відповісте: натисніть «Відкрити», щоб натомість відповісти в Qwen Code. На його питання й плани теж відповідають на острівці, клавішами, що вводяться в його термінал; відповіді вводяться туди ж."
        $0.agentInEditorFormat = "%@ у %@"
        $0.agentHintCline = "До Cline нічого не додається: острівець читає сеанси, які Cline зберігає в ~/.cline, з VS Code (і редакторів на його основі) та з cline. У CLI «Схвалити», «Відхилити» та його питання обробляються на острівці клавішами, що вводяться в його термінал, або через хаб Cline; відповіді йдуть так само. Розширення питає у власній панелі, куди вас переносить «Відкрити»."
        $0.agentHintKimi = "Хуки в ~/.kimi-code/config.toml, поруч із вашими, для kimi, kimi web і програми Kimi Code. Сеанси показують, що виконується і коли Kimi Code чекає на вас. «Дозволити», «Завжди», «Відхилити», його питання та плани обробляються на острівці: клавішами, що вводяться в його термінал у Terminal, iTerm2, tmux, zellij, WezTerm або kitty, і через власний сервер Kimi в kimi web і програмі. Відповіді йдуть так само. Kimi Code для VS Code питає у власній панелі, куди вас переносить «Відкрити»."
        $0.agentHintGoose = "До Goose нічого не додається: острівець читає сеанси, які Goose зберігає в ~/.local/share/goose, з goose session, goose run, його програми для комп’ютера та goose acp у вашому редакторі. У CLI «Дозволити», «Завжди» й «Відхилити» обробляються на острівці клавішами, що вводяться в його термінал, і відповіді йдуть так само. Програма для комп’ютера й редактори питають у власних вікнах, куди вас переносить «Відкрити»."
        $0.agentHintOpenClaw = "Власний плагін острівця в ~/.openclaw/extensions, увімкнений в openclaw.json поруч із вашими налаштуваннями. Сеанси з openclaw tui, Control UI та ваших чат-програм показують, що виконується і коли OpenClaw чекає на вас. «Дозволити», «Завжди» й «Відхилити» вибирають на острівці для команд, про які питає OpenClaw, щойно ви ввімкнете його exec approvals, а відповіді йдуть просто в сеанс."
        $0.agentHintAider = "До Aider нічого не додається: острівець знаходить aider за процесом і читає його історію чату та термінал. На його питання «так/ні» відповідають на острівці клавішами, що вводяться в його термінал у Terminal, iTerm2, tmux, WezTerm або kitty, де острівець може прочитати питання з екрана; деінде ви відповідаєте в Aider. Відповіді теж вводяться туди."
        $0.agentHintAmp = "Власний плагін острівця в ~/.config/amp/plugins, для amp і раннерів, що обслуговують ваші треди Amp. Треди показують, що виконується і коли Amp чекає на вас. За замовчуванням Amp нічого не питає; на те, про що питають ваші власні правила чи плагіни, відповідають в Amp, куди вас переносить «Відкрити». Відповіді йдуть просто в тред."
        $0.agentHintDeepSeek = "Власний плагін острівця в ~/.dsh, який завантажується одним рядком у ~/.dsh/cordis.patch.yml поруч із вашими, для dsh web, програми DeepSeek Harness, dsh headless і dsh acp. Сеанси показують, що виконується і коли DeepSeek Harness чекає на вас. «Дозволити», «Відхилити» та його питання обробляються на острівці або в його власному вікні, враховується перша відповідь, а відповіді йдуть просто в сеанс. Зміна плагіна дійде до вже запущеного dsh після його перезапуску."
        $0.agentHintCodeBuddy = "Хуки в ~/.codebuddy/settings.json, поруч із вашими, для codebuddy і CodeBuddy IDE. Сеанси показують, що виконується і коли CodeBuddy чекає на вас. «Дозволити» й «Відхилити» вибирають на острівці, який утримує запит CodeBuddy Code, доки ви не відповісте: натисніть «Відкрити», щоб натомість відповісти в CodeBuddy. На його питання й плани теж відповідають на острівці, клавішами в iTerm2, tmux, zellij, WezTerm, kitty або Alacritty; відповіді вводяться в його термінал. IDE питає у власному вікні."
        $0.agentHintCommandCode = "Власний мод острівця в ~/.commandcode/mods, для cmd, cmd -p і cmd acp. Сеанси показують, що виконується і коли Command Code чекає на вас. «Дозволити», «Відхилити» та його питання обробляються на острівці, який утримує запит Command Code, доки ви не відповісте: натисніть «Відкрити», щоб натомість відповісти в Command Code. На план і перевірки безпеки Command Code відповідають у Command Code. Відповіді йдуть просто в сеанс. Уже запущений сеанс підхопить мод після перезапуску."
        $0.agentHintMiniMax = "Хуки в ~/.minimax/hooks.json, поруч із вашими, для mcode. Сеанси показують, що виконується і коли MiniMax чекає на вас. «Дозволити» й «Відхилити» можна вибрати на острівці протягом кількох секунд, саме стільки MiniMax чекає на хук; після цього MiniMax питає у своєму терміналі, де острівець усе ще відповідає клавішами в iTerm2, tmux, zellij, WezTerm, kitty або Alacritty. На його питання й плани відповідають так само. Відповіді вводяться в його термінал."
        $0.agentHintMiMo = "Власний плагін острівця в ~/.config/mimocode/plugins, для mimo і програми Xiaomi MiMo, рушієм якої є MiMo Code. Сеанси показують, що виконується і коли MiMo чекає на вас. «Дозволити», «Відхилити» та його питання обробляються на острівці або в MiMo, враховується перша відповідь, а відповіді йдуть просто в сеанс. MiMo завантажує плагіни під час запуску: після «Встановити» один раз перезапустіть уже запущений mimo або Xiaomi MiMo."
        $0.agentHintOhMyPi = "Власне розширення острівця в ~/.omp/agent/extensions, для omp. Сеанси показують, що виконується і коли Oh My Pi чекає на вас. «Дозволити», «Відхилити», плани та його питання обробляються на острівці або в Oh My Pi, враховується перша відповідь; на форму, яку острівець не може показати, перевірку безпеки чи обмежену папку відповідають в Oh My Pi. Відповіді йдуть просто в сеанс. Уже запущений сеанс підхопить розширення після перезапуску."
        $0.agentHintQoder = "Хуки в ~/.qoder/settings.json, поруч із вашими, для qodercli і Qoder IDE. Сеанси показують, що виконується і коли Qoder чекає на вас. «Дозволити», «Відхилити», «Завжди», його питання та плани обробляються на острівці або в Qoder, враховується перша відповідь, а відповіді вводяться в його термінал. IDE питає у власному вікні. Для Qoder CN або QoderWork додайте ~/.qoder-cn або ~/.qoderwork на сторінці «Hooks»."
        $0.agentHintKilo = "Власний плагін острівця в ~/.config/kilo, для kilo, Kilo Desktop і Kilo Code у VS Code та JetBrains, які запускають kilo всередині. Сеанси показують, що виконується і коли Kilo чекає на вас. «Дозволити», «Відхилити», його питання та плани обробляються на острівці або в Kilo, враховується перша відповідь, а відповіді йдуть просто в сеанс. Kilo завантажує плагіни під час запуску: після «Встановити» один раз перезапустіть уже запущений kilo, Kilo Desktop або редактор."
        $0.agentHintTrae = "Хуки в ~/.trae/hooks.json, поруч із вашими, для TRAE IDE, його режиму SOLO та вікна Agent. Trae запускає їх, щойно ви ввімкнете Settings › Hooks › Global у Trae. Сеанси показують, що виконується і коли Trae чекає на вас; на його схвалення й питання відповідають у Trae. Для TRAE CN додайте ~/.trae-cn на сторінці «Hooks»."
        $0.agentHintTraeCli = "Хуки в ~/.trae/cli/hooks.json, поруч із вашими, для traecli. TRAE CLI один раз просить довіритися новим хукам: виберіть Trust all і продовжте. Сеанси показують, що виконується і коли TRAE CLI чекає на вас. «Дозволити» й «Відхилити» вибирають на острівці, який утримує запит TRAE CLI, доки ви не відповісте; відкрийте сеанс, і він запитає у своєму терміналі. На його питання й плани відповідають там, і відповіді вводяться туди ж."
        $0.agentHintKiro = "Власний файл хуків острівця в ~/.kiro/hooks, для kiro-cli. Сеанси показують, що виконується і коли Kiro CLI чекає на вас. «Дозволити» й «Відхилити» вибирають на острівці, який утримує запит Kiro, доки ви не відповісте; відкрийте сеанс, і Kiro запитає у своєму терміналі, де острівець усе ще може відповісти клавішами в Terminal, iTerm2, tmux, zellij, WezTerm або kitty. Відповіді теж вводяться туди."
        $0.agentHintDroid = "Хуки в ~/.factory, поруч із вашими, для droid. Сеанси показують, що виконується і коли Factory Droid чекає на вас. «Дозволити» й «Відхилити», його питання та специфікації обробляються на острівці клавішами, що вводяться в його термінал у Terminal, iTerm2, tmux, zellij, WezTerm або kitty; деінде ви відповідаєте у Factory Droid. Відповіді теж вводяться туди."
        $0.agentHintHermes = "Хуки в ~/.hermes/config.yaml, поруч із вашими, для hermes, його термінального інтерфейсу та програми. Hermes один раз просить дозволити кожен новий хук: відповідайте y в його терміналі або один раз виконайте hermes --accept-hooks. До того його програма й шлюз їх пропускають. «Дозволити», «Відхилити» та його питання обробляються на острівці для термінального інтерфейсу, Ink UI і програми. Пароль sudo все ще вводиться в Hermes. Чати, на які він відповідає в Telegram, Discord тощо, не показуються."
        $0.hermesOff = "Увімкнення додає хуки острівця в ~/.hermes/config.yaml, поруч із вашими. Потім Hermes один раз питає у своєму терміналі, перш ніж запустити кожен із них."
        $0.hermesWaitingFormat = "Hermes ще не дозволив хуки острівця (%d), тому пропускає їх. Відповідайте y, коли hermes питає в терміналі, або один раз виконайте hermes --accept-hooks."
        $0.hermesApproved = "Hermes запускає хуки острівця. Ви можете відповідати на його запити дозволів і питання на острівці."
        $0.agentHintAntigravity = "Хуки в ~/.gemini/config/hooks.json, поруч із вашими, для програми Antigravity, її IDE та agy. Сеанси показують, що запускає її агент; схвалення лишаються в Antigravity, а «Відкрити» переносить вас туди."
        $0.stepProject = "Проєкт"
        $0.stepAgent = "Агент"
        $0.stepOptions = "Параметри"
        $0.stepPrompt = "Запит"
        $0.stepsLabel = "Кроки"
        $0.stepLabelFormat = "Крок %1$d з %2$d: %3$@"
        $0.previousStep = "Назад"
        $0.nextStep = "Далі"
        $0.rememberedProject = "Запуститься, як минулого разу. Клацніть, щоб перейти до запиту."
        $0.safeCommands = "Безпечні команди"
        $0.safeCommandsHelp = "Виконуються без запитів, лише в цьому сеансі. Усе інше й далі запитується тут."
        $0.safeCountOne = "%d безпечна команда"
        $0.safeCountFew = "%d безпечні команди"
        $0.safeCountMany = "%d безпечних команд"
        $0.addCommand = "Додати команду"
        $0.removeCommand = "Видалити"
        $0.commandRefused = "Лише прості команди: без лапок, ; | & > $ або *."
        $0.replyWarpMultiplexer = "Відповіді доходять до Warp, коли сеанс працює всередині tmux або zellij"
        $0.unsureNotShownFormat = "Не вдалося переконатися, що вкладка %@ цього сеансу на передньому плані, тому нічого не введено"
        $0.unsureSeveralFormat = "Кілька вкладок %@ схожі на вкладку цього сеансу, тому нічого не введено"
        $0.unsureTakenFormat = "У вкладці %@ цього сеансу поверх нього працює щось інше, тому нічого не введено"
        $0.replyJetBrainsBridge = "Щоб відповідати, встановіть міст JetBrains"
        $0.replyJetBrainsRestartFormat = "Перезапустіть %@, щоб відповідати"
        $0.bridgeSettings = "Налаштування"
        $0.jetbrainsTitle = "Міст JetBrains"
        $0.jetbrainsNone = "IDE JetBrains не знайдено"
        $0.jetbrainsHint = "«Відкрити» знаходить вікно проєкту сеансу в будь-якій IDE JetBrains. З плагіном-мостом також вибирається вкладка термінала, і відповіді вводяться в неї. IDE завантажує плагін після перезапуску."
        $0.installPlugin = "Встановити плагін"
        $0.updatePlugin = "Оновити плагін"
        $0.removeBridge = "Видалити"
        $0.jetbrainsRestartFormat = "Перезапустіть %@, щоб завантажити його"
        $0.jetbrainsRestartRemovedFormat = "Перезапустіть %@, щоб вивантажити його"
        $0.jetbrainsMissing = "У цій збірці Openbar немає моста JetBrains."
        $0.recentShow = "Нещодавні сеанси"
        $0.recentBack = "Запущені сеанси"
        $0.recentSearch = "Пошук"
        $0.recentResume = "Продовжити"
        $0.recentBackground = "Продовжити у фоні"
        $0.recentFork = "Відгалузити"
        $0.recentFolder = "Відкрити папку"
        $0.recentCopy = "Скопіювати команду продовження"
        $0.recentCopied = "Скопійовано"
        $0.recentHide = "Сховати"
        $0.recentHidden = "Приховано"
        $0.recentUndo = "Скасувати"
        $0.recentClear = "Очистити нещодавні"
        $0.recentClearConfirmFormat = "Очистити (%d)"
        $0.recentEmptyTitle = "Нічого нещодавнього"
        $0.recentEmptyDetail = "Сеанси з’являються тут, коли завершуються."
        $0.recentNoMatches = "Нічого не знайдено"
        $0.recentFinished = "Завершено"
        $0.recentStopped = "Зупинено"
        $0.recentLimit = "Досягнуто ліміту"
        $0.recentLimitResetsFormat = "Скидання ліміту: %@"
        $0.recentWorktreeGone = "Worktree видалено"
        $0.recentRecreate = "Створити знову"
        $0.recentMainFolder = "Основна папка"
        $0.recentFolderGone = "Папки більше немає"
        $0.recentFailed = "Не вдалося"
        $0.recentMore = "Ще"
        $0.recentAskPlaceholder = "Що робити далі?"
        $0.recentSetting = "Нещодавні сеанси"
        $0.recentSettingHelp = "Завершені сеанси, готові до продовження. Приховування чи очищення ніколи не зачіпає власні файли агента."
        $0.recentDays = "Зберігати"
        $0.recentDaysOne = "%d день"
        $0.recentDaysFew = "%d дні"
        $0.recentDaysMany = "%d днів"
        $0.running = "Працює"
        $0.runningStop = "Зупинити"
        $0.runningStopHold = "Утримуйте, щоб зупинити разом з усім, що він запустив"
        $0.runningStopFailed = "Не вдалося зупинити. Утримуйте, щоб спробувати ще раз."
        $0.runningOpenPortFormat = "Відкрити %@ у браузері"
        $0.runningCountFormat = "Працює: %d"
        $0.endedMark = "Завершено"
        $0.endedReply = "Агент завершився; те, що він залишив працювати, нижче."
        $0.runningGuess = "Не під агентом: зіставлено за текою та часом початку сеансу. Зупиніть його там, де він працює."
        $0.asksYou = "Є запитання"
        $0.shortSummary = "Короткий підсумок"
        $0.shortSummaryCaption = "Одне речення про кожен завершений хід: що зроблено і що сесії потрібно від вас."
        $0.shortSummaryFound = "Коли він є"
        $0.shortSummaryAsk = "Просити агента"
        $0.shortSummaryAskCaption = "Кожен запит також просить агента завершити відповідь одним рядком для Openbar. Це витрачає трохи токенів, і рядок видно в терміналі."
        $0.shortSummaryPreviewsFormat = "Спершу ввімкніть «%@»."
    }
}
