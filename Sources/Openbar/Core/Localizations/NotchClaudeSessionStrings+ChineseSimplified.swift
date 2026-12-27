// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let zhHans = NotchClaudeSessionStrings(
        title: "会话",
        summary: "正在运行的 Claude Code 和 Codex 会话，以及每个会话需要你做什么。",
        settingsDescription: "读取 Claude Code 和 Codex 为这台 Mac 上每个运行中会话保存的状态。除非你开启预览，否则不会读取提示词和回复，它们也绝不会离开你的 Mac。",
        emptyTitle: "没有正在运行的会话",
        emptyDetail: "在终端或编辑器中启动 Claude Code 或 Codex，它就会显示在这里。",
        generating: "工作中",
        runningTool: "正在运行",
        waitingPermission: "需要权限",
        waitingInput: "需要你",
        finished: "已完成",
        idle: "空闲",
        limited: "已达额度上限",
        resumesFormat: "%@ 恢复",
        limitsSetting: "显示套餐额度",
        limitsSettingHint: "Claude、Codex 或 Grok 的额度快用完时，在收起的 Dynamic Island 上显示，并告诉你因额度停止的会话何时继续。即使关闭 AI 分区，Dynamic Island 也会为此继续读取额度。",
        allow: "允许",
        alwaysAllow: "始终",
        alwaysOn: "始终：开启",
        alwaysOnHelp: "⌘T。在请求到来时允许此 Codex 任务的每个请求。任务结束时关闭。",
        alwaysOffHelp: "正在允许此 Codex 任务的每个请求。点按即可关闭。",
        cancelAlways: "取消",
        cancelAlwaysHelp: "不再自动允许此任务的请求。",
        deny: "拒绝",
        plan: "待批准的计划",
        approvePlan: "批准",
        keepPlanning: "继续规划",
        planAuto: "自动模式",
        planAutoHelp: "批准计划并切换到自动模式，由一个审查模型代替你审核 Claude 的操作，不再询问你。",
        planAcceptEdits: "接受编辑",
        planAcceptEditsHelp: "批准计划，并让 Claude 无需询问即可编辑文件。",
        planBypass: "绕过权限",
        planBypassHelp: "批准计划并绕过权限（bypass permissions），Claude 不再询问任何事。",
        planManual: "手动",
        planManualHelp: "批准计划，并让 Claude 在每次编辑前询问。",
        answerInTerminal: "请在终端中回答这个问题。",
        question: "Claude 提问",
        questionCodex: "Codex 提问",
        pickAny: "选择所有适用项",
        ownAnswer: "或自己写一个答案…",
        sendAnswer: "回答",
        skip: "跳过",
        questionHint: "你的回答会直接发给 Claude。按回车键发送你写的内容，按 ⌘N 跳过此问题。",
        questionHintCodex: "你的回答会直接发给 Codex。按回车键发送你写的内容，按 ⌘N 跳过此问题。",
        open: "打开",
        enlarge: "放大",
        leftRunningFormat: "%d 个仍在运行",
        showDetails: "显示详情",
        hideDetails: "隐藏详情",
        rename: "重命名",
        renamePlaceholder: "为此会话命名",
        conversation: "对话",
        noMessages: "还没有对话。",
        answer: "总结",
        showAllFormat: "显示全部 %d 项",
        showLess: "收起",
        shrink: "缩小",
        smallerText: "缩小文字",
        largerText: "放大文字",
        sendShortcut: "⌘↩ 发送",
        pasteImages: "按 ⌘V 或拖放以添加图像",
        removeImage: "移除图像",
        imageFormat: "图像 %d",
        imageUnavailable: "图像不可用",
        send: "发送",
        replyPlaceholder: "回复 Claude…",
        replyPlaceholderCodex: "回复 Codex…",
        replyUnavailable: "暂时无法回复此会话",
        replyUnavailableFormat: "暂时无法在 %@ 中回复",
        replyKittyRemote: "在 kitty.conf 中开启远程控制即可回复",
        openInFormat: "在 %@ 中打开",
        replyWhileWaiting: "请先回答提示",
        replyWhileDialog: "请先关闭终端中的对话框",
        tasksFormat: "%1$d / %2$d 个任务",
        subagents: "子智能体",
        moreSubagentsFormat: "还有 %d 个",
        recentTools: "最近",
        lastReply: "最后回复",
        previewsOff: "在设置中开启预览，即可查看 Claude 写了什么。",
        previewsOffCodex: "在设置中开启预览，即可查看 Codex 写了什么。",
        permissionNotice: "需要权限",
        inputNotice: "正在等你",
        finishedNotice: "已完成",
        finishedAfterFormat: "已完成，用时 %@",
        liveActivity: "在摄像头旁显示会话",
        autoExpand: "会话需要你时打开 Dynamic Island",
        autoExpandHint: "不会替换你已经打开的页面。",
        waitingSound: "会话等待时播放提示音",
        waitingSoundHint: "会话请求权限、提出问题或等你批准计划时，播放一段简短的提示音。回合只是正常结束、Dynamic Island 已在显示该会话，或该会话自己的终端标签页位于前台时，不会发出声音。",
        waitingSoundChoice: "声音",
        playSound: "播放",
        contentPreview: "显示预览",
        contentPreviewHint: "显示标题、命令、文件名和对话内容。这些内容只保存在内存中，关闭此选项时会被清除。",
        hooksTitle: "Claude Code 钩子",
        hooksHint: "钩子让 Dynamic Island 能显示正在运行的工具、回应权限提示并回答 Claude 的问题。它们会先做备份，再添加到下方每个 Claude 账户的 settings.json 中，与你自己的钩子并列。App 未运行时，Claude Code 会照常在终端中询问。",
        hooksInstalled: "已安装",
        hooksMissing: "未安装",
        installHooks: "安装钩子",
        removeHooks: "移除钩子",
        hooksFailedFormat: "无法更改设置：%@",
        shortcutsHint: "⌘Y 允许，⌘N 拒绝，即使其他 App 位于前台也有效。",
        shortcutsHintAlways: "⌘Y 允许，⌘T 选择“始终”，⌘N 拒绝，即使其他 App 位于前台也有效。",
        shortcutsHintPlanFormat: "⌘Y 以“%@”批准，⌘N 继续规划，即使其他 App 位于前台也有效。",
        commandCut: "太长，无法在这里完整显示。允许前请打开完整命令。",
        commandControls: "含有不可见字符。允许前请打开完整命令查看。",
        commandIncomplete: "智能体没有发送完整命令，因此无法在这里允许。请拒绝，或在智能体中回答。",
        commandTooLarge: "太大，无法在这里打开，因此无法在这里允许。请拒绝，或在智能体中回答。",
        commandOpen: "完整命令。不可见字符显示为 ⟦U+XXXX⟧。",
        showCommand: "显示全部",
        hideCommand: "隐藏",
        openingCommand: "正在打开…",
        commandOpenFailed: "无法打开命令。“允许”仍不可用。",
        shortcutsHintInspect: "⌘N 拒绝。打开完整命令后，可通过按钮使用“允许”。",
        shortcutsHintDenyOnly: "⌘N 拒绝，即使其他 App 位于前台也有效。",
        sendFailed: "无法连接到该终端",
        sendWhileWaiting: "它正在等你回答提示。请先回答。",
        sendTypedAsked: "它先开始询问了。你的内容已在其输入框中，尚未发送。",
        sendTypedNotSent: "你的内容已在其输入框中，但无法按下回车。",
        bridgeTitle: "编辑器扩展",
        bridgeHint: "回复 VS Code、Cursor、Windsurf 或 Antigravity 终端中的会话时，会通过此 App 附带的一个小扩展进行。它只会在你要求时显示终端或向其中输入。",
        codexHint: "无需安装任何内容。Codex 打开时会运行一个 App 服务器，Dynamic Island 直接与它通信，因此批准和回复会直接发给 Codex 本身，而不经过终端。",
        codexConnected: "已连接",
        codexNotRunning: "随 Codex 启动",
        codexNotFound: "未在这台 Mac 上找到",
        installBridge: "安装扩展",
        updateBridge: "更新扩展",
        settingsUnreadable: "无法读取 settings.json，因此未做改动",
        settingsBusy: "Claude Code 一直在更改 settings.json",
        settingsNoBackup: "无法保留 settings.json 的副本，因此未做改动",
        bridgeMissing: "App 中缺少该扩展",
        editorMissingFormat: "%@ 未安装",
        bridgePackageFailed: "无法打包扩展",
        bridgeRefusedFormat: "%@ 拒绝了该扩展",
        bridgeNoEditors: "这台 Mac 上没有 VS Code、Cursor、Windsurf 或 Antigravity",
        openFailed: "找不到该窗口",
        backgroundMark: "后台",
        backgroundHelp: "在后台运行，没有终端。“打开”会为它连接一个终端。",
        backgroundStopped: "已停止",
        backgroundFailed: "失败",
        backgroundNeedsReply: "需要回复",
        logs: "日志",
        logsTitle: "最近输出",
        logsEmpty: "暂无输出",
        logsGone: "已停止的会话不保留输出。打开即可恢复。",
        stopSession: "停止",
        stopConfirm: "要停止此会话吗？对话会保留，“打开”可将其恢复。",
        removeSession: "移除",
        removeConfirm: "要永久移除此会话吗？Claude Code 会删除它，在安全时也会删除其 worktree。",
        keepSession: "保留",
        replyEnded: "打开此会话以继续",
        commandFailed: "Claude Code 无法完成此操作",
        newSession: "新建会话",
        chooseFolder: "文件夹",
        browseFolder: "浏览…",
        noRecentFolders: "暂无最近项目",
        firstPrompt: "第一条提示词（可选）",
        firstPromptRequired: "第一条提示词",
        runInBackground: "后台",
        runInTerminal: "终端",
        backgroundOffHelp: "Claude Code 中的 Agent View 已关闭，因此会话只能在终端中启动。",
        startSession: "开始",
        folderNotTrusted: "Claude Code 尚未信任此文件夹。请先在终端中启动一次并选择同意。",
        ownWorktree: "独立 worktree",
        ownWorktreeHelp: "在单独的 git worktree 中运行会话，这样同一项目的多个会话不会改动彼此的文件。",
        worktreeNamePlaceholder: "Worktree 名称",
        worktreeNotRepo: "不是 git 仓库，因此会话将在该文件夹中运行。",
        worktreeFromHead: "未提交的更改会留在这里。worktree 从最近一次提交开始。",
        worktreeFailed: "无法创建 worktree",
        worktreeMark: "Worktree",
        openWorktree: "打开文件夹",
        copyBranch: "拷贝分支",
        branchCopied: "已拷贝",
        removeWorktree: "移除 worktree",
        removeWorktreeConfirm: "要移除此 worktree 吗？它的分支及其中的提交都会保留。",
        worktreeUnsaved: "此 worktree 有未保存的更改。仍要移除吗？",
        removeAnyway: "仍要移除",
        agentPicker: "智能体",
        modelPicker: "模型",
        defaultModel: "默认",
        effortPicker: "推理强度",
        defaultEffort: "默认",
        backgroundNeedsPrompt: "在后台运行时，会话需要第一条提示词。",
        codexNotStarted: "Codex 的后台服务器没有启动。请改用终端。",
        codexFailed: "Codex 无法启动会话",
        background: "在后台",
        buddies: "每个会话都有一个伙伴",
        buddiesHint: "每个会话和子智能体都有自己的伙伴，服装随机搭配：Claude Code 是 Clawd，Codex 是一个小机器人。在会话页面上点按它即可更换服装。",
        wardrobe: "衣柜",
        dressUp: "更换服装",
        dressUpFormat: "更换 %@ 的服装",
        surpriseMe: "给我惊喜",
        ownOutfit: "换回原本的服装",
        goToSession: "前往",
        shellTitle: "外壳",
        hatTitle: "帽子",
        eyewearTitle: "眼镜与面具",
        extrasTitle: "配件",
        nothing: "无",
        shells: [
            .amber: "琥珀色",
            .clay: "陶土色",
            .coral: "珊瑚色",
            .iris: "鸢尾紫",
            .midnight: "午夜蓝",
            .mint: "薄荷绿",
            .moss: "苔藓绿",
            .orchid: "兰花紫",
            .rose: "玫瑰色",
            .sky: "天蓝色",
            .teal: "青绿色",
        ],
        hats: [
            .beanie: "毛线帽",
            .beret: "贝雷帽",
            .bowEars: "带蝴蝶结的老鼠耳朵",
            .cap: "鸭舌帽",
            .chef: "厨师帽",
            .crown: "王冠",
            .doomHood: "毁灭博士兜帽",
            .lokiHorns: "洛基角盔",
            .mouseEars: "老鼠耳朵",
            .party: "派对帽",
            .propeller: "螺旋桨帽",
            .sorcererHat: "魔法师帽",
            .santaHat: "圣诞帽",
            .pirateHat: "海盗帽",
            .cowboyHat: "牛仔帽",
            .graduationCap: "学位帽",
            .halo: "光环",
            .bunnyEars: "兔耳朵",
            .elfHat: "精灵帽",
            .antlers: "驯鹿角",
            .earmuffs: "耳罩",
            .treeHat: "圣诞树",
            .snowPile: "积雪",
            .thorHelmet: "雷神头盔",
            .topHat: "高顶礼帽",
            .wonderTiara: "神奇女侠头冠",
        ],
        eyewears: [
            .anaglyph: "3D 眼镜",
            .batmanMask: "蝙蝠侠面具",
            .blackPantherMask: "黑豹面具",
            .captainMask: "美国队长面具",
            .daredevilMask: "夜魔侠面具",
            .deadpoolMask: "死侍面具",
            .doomMask: "毁灭博士面具",
            .flashMask: "闪电侠面具",
            .glasses: "眼镜",
            .greenLanternMask: "绿灯侠面具",
            .ironManMask: "钢铁侠面具",
            .monocle: "单片眼镜",
            .robinMask: "罗宾面具",
            .heartGlasses: "爱心眼镜",
            .catEyeGlasses: "猫眼眼镜",
            .pixelShades: "像素墨镜",
            .skiGoggles: "滑雪护目镜",
            .eyePatch: "眼罩",
            .redNose: "红鼻子",
            .whiteBeard: "白胡子",
            .round: "圆框眼镜",
            .shades: "太阳镜",
            .spiderManMask: "蜘蛛侠面具",
            .starLordMask: "星爵面具",
            .venomMask: "毒液面具",
            .wolverineMask: "金刚狼面具",
        ],
        extras: [
            .aquamanTrident: "海王三叉戟",
            .batarang: "蝙蝠侠蝙蝠镖",
            .batmanCape: "蝙蝠侠斗篷",
            .bow: "弓",
            .bowTie: "领结",
            .captainShield: "美国队长盾牌",
            .coffee: "咖啡",
            .doomCape: "毁灭博士斗篷",
            .fairyWand: "仙女魔杖",
            .flashEmblem: "闪电侠闪电",
            .flower: "花",
            .hawkeyeBow: "鹰眼弓",
            .headphones: "耳机",
            .ironReactor: "钢铁侠方舟反应堆",
            .lanternEmblem: "绿灯侠徽章",
            .lanternRing: "绿灯侠戒指",
            .magicLamp: "神灯",
            .balloon: "气球",
            .iceCream: "冰淇淋",
            .candyCane: "拐杖糖",
            .lollipop: "棒棒糖",
            .giftBox: "礼物盒",
            .pizza: "披萨",
            .stringLights: "彩灯",
            .cocoa: "热可可",
            .snowball: "雪球",
            .sparkler: "仙女棒",
            .mjolnir: "雷神 / 雷神之锤",
            .scarf: "围巾",
            .strangeCape: "奇异博士斗篷",
            .strangeSpell: "奇异博士法术",
            .supermanCape: "超人斗篷",
            .supermanEmblem: "超人标志",
            .thorCape: "雷神斗篷",
            .webShooter: "蜘蛛侠蛛网",
            .wolverineClaws: "金刚狼爪",
        ]
    ).with {
        $0.language = .zhHans
        $0.progressStyle = "任务进度"
        $0.progressStyleHint = "会话的任务列表在其所在行上的显示方式。"
        $0.progressRing = "圆环"
        $0.progressDots = "圆点"
        $0.progressBar = "进度条"
        $0.awayCard = "你离开期间"
        $0.awayCardHint = "从锁屏或休息回来后，用一张卡片展示你的会话做了什么。"
        $0.awayMinutes = "休息判定时间"
        $0.autoExpandOpeningHint = "关闭后，会话只会显示通知，包括“你离开期间”卡片。点按通知后 Dynamic Island 才会打开。"
        $0.contextUse = "显示上下文用量"
        $0.contextUseHint = "每个会话上的小圆环显示对话已占满多少，在智能体压缩对话之前会先变为琥珀色，再变为红色。"
        $0.contextLabel = "上下文"
        $0.contextFullFormat = "上下文已用 %d%%"
        $0.contextSoonFormat = "%@ 即将压缩此对话"
        $0.compactedAtFormat = "已于 %@ 压缩"
        $0.teamTitle = "团队"
        $0.teamTasksTitle = "任务"
        $0.teamWorking = "工作中"
        $0.teamIdle = "空闲"
        $0.teamWaiting = "需要你"
        $0.teamFailed = "失败"
        $0.teamShutDown = "已关闭"
        $0.teamTasksFormat = "团队 · %1$d / %2$d 个任务"
        $0.teamMembersOne = "团队 · %d 名队友"
        $0.teamMembersFew = "团队 · %d 名队友"
        $0.teamMembersMany = "团队 · %d 名队友"
        $0.teamAsksFormat = "请求使用 %@"
        $0.teamFailedDetail = "因错误停止"
        $0.teamShutDownDetail = "已离开团队"
        $0.teamFree = "等待任务"
        $0.teamBusy = "忙碌"
        $0.teamAskerAfter = " 请求"
        $0.teamWantsToRunFormat = "%1$@ 想运行 %2$@"
        $0.teamAnswerInLead = "请在负责人的终端中回答。"
        $0.teamReplyLeadOnly = "要联系负责人内部的队友，请回复负责人。"
        $0.teamReplyToFormat = "回复 %@…"
        $0.teamOpenPaneFormat = "打开 %@ 的窗格"
        $0.teamReplyFailed = "无法连接到它的窗格"
        $0.teamUnowned = "暂无人认领"
        $0.teamSend = "发送"
        $0.hooksTeamEvents = "也会接收智能体团队事件：TeammateIdle、TaskCreated 和 TaskCompleted。Openbar 会放行每一个事件。"
        $0.stop = "停止"
        $0.stopHold = "按住以停止本轮"
        $0.stoppedByYou = "已由你停止"
        $0.compact = "压缩"
        $0.compactInstructions = "摘要中要保留的内容（可选）"
        $0.stopFailed = "无法连接到它。请在它的终端中操作。"
        $0.stopInTerminal = "请在它的终端中停止"
        $0.quietMenu = "静音或隐藏"
        $0.quietMute = "静音"
        $0.quietUnmute = "取消静音"
        $0.quietHide = "隐藏"
        $0.quietUnhide = "重新显示"
        $0.quietMuteFolder = "将此文件夹静音"
        $0.quietUnmuteFolder = "取消此文件夹静音"
        $0.quietHideFolder = "隐藏此文件夹"
        $0.quietUnhideFolder = "停止隐藏此文件夹"
        $0.quietMuted = "已静音"
        $0.quietMutedByFolder = "随文件夹静音"
        $0.quietHidden = "已隐藏"
        $0.quietShowHidden = "显示"
        $0.quietHideAgain = "再次隐藏"
        $0.quietHiddenCountFormat = "已隐藏 %d 个"
        $0.noticeFromFormat = "来自 %@ 的通知"
        $0.questionFromFormat = "来自 %@ 的问题"
        $0.noticeNow = "刚刚"
        $0.noticeDismiss = "忽略"
        $0.noticeYes = "是"
        $0.noticeNo = "否"
        $0.noticeLeftFormat = "剩余 %@"
        $0.cliTitle = "命令行工具"
        $0.cliCaption = "脚本和智能体可以通过 openbar notify、openbar ask 和 openbar mcp 在这里发布通知和提问。"
        $0.cliInstall = "安装"
        $0.cliUninstall = "卸载"
        $0.cliNotInstalled = "未安装"
        $0.cliInstalledFormat = "已安装在 %@"
        $0.cliOccupiedFormat = "%@ 已被其他内容占用"
        $0.cliCancelled = "已取消"
        $0.cliFailedFormat = "无法完成：%@"
        $0.cliMissing = "此 Openbar 副本不含命令行工具。"
        $0.cliDocs = "工作原理"
        $0.quietFolders = "已静音和已隐藏的文件夹"
        $0.quietFoldersCaption = "文件夹设置同样适用于其子文件夹和 git worktree。已静音的会话留在列表中，但没有声音、Dynamic Island 或提醒。已隐藏的会话会离开列表，其权限请求会交给终端。"
        $0.quietFoldersEmpty = "还没有文件夹。在会话菜单中使用“将此文件夹静音”，或在下方添加。"
        $0.quietAddFolder = "添加文件夹…"
        $0.quietRemove = "移除文件夹"
        $0.quietHours = "安静时段"
        $0.quietHoursCaption = "没有声音，Dynamic Island 也不会自动打开。会话仍会在列表中更新，提醒会延后。"
        $0.quietFrom = "开始"
        $0.quietTo = "结束"
        $0.quietDays = "星期"
        $0.quietAsksThrough = "放行权限请求"
        $0.quietAsksThroughCaption = "卡在等你的智能体仍会打开 Dynamic Island。已完成的回合和问题保持安静。"
        $0.quietFocus = "专注模式开启时也生效"
        $0.quietFocusCaption = "使用与提醒相同的检测方式。没有辅助功能权限时，只按时间表判断。"
        $0.detachedAttach = "连接"
        $0.detachedMark = "已分离"
        $0.detachedHelpFormat = "没有终端显示此 %@ 会话。“连接”会在新窗口中打开它。"
        $0.attachFailed = "无法打开终端"
        $0.inMultiplexerFormat = "在 %@ 窗格中"
        $0.awayWaiting = "正在等你"
        $0.awayError = "因错误停止"
        $0.awayLimited = "已达额度上限"
        $0.awayFinished = "已完成"
        $0.awayWorking = "仍在工作"
        $0.awayClose = "关闭"
        $0.minutesFormat = "%d 分钟"
        $0.hoursMinutesFormat = "%1$d 小时 %2$d 分"
        $0.awayFilesFormat = "更改了 %d 个文件"
        $0.handoff = "交接"
        $0.handoffWholeSession = "整个会话"
        $0.handoffNothingChecked = "未做检查"
        $0.handoffTurnChanges = "本轮的更改"
        $0.handoffBack = "返回"
        $0.handoffOpenTask = "一项未完成的任务"
        $0.handoffPassed = "通过"
        $0.handoffFailed = "失败"
        $0.handoffUnknown = "已运行，结果未知"
        $0.handoffRunning = "运行中"
        $0.handoffFilesOne = "%d 个文件"
        $0.handoffFilesFew = "%d 个文件"
        $0.handoffFilesMany = "%d 个文件"
        $0.handoffOpenFormat = "%d 项未完成"
        $0.checkTests = "测试"
        $0.checkBuild = "构建"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "类型检查"
        $0.checkFormat = "格式化"
        $0.handoffCheckFailedFormat = "%@失败"
        $0.groupSessions = "会话分组"
        $0.groupNone = "单一列表"
        $0.groupByProject = "按项目"
        $0.groupByAgent = "按智能体"
        $0.groupingSetting = "列表分组"
        $0.groupingSettingHint = "同一项目或同一智能体的会话归在一个可折叠的标题下。"
        $0.groupFolded = "已折叠"
        $0.groupOpen = "已展开"
        $0.groupOpenHint = "显示其中的会话。"
        $0.groupFoldHint = "隐藏其中的会话。"
        $0.groupCountFormat = "会话：%d"
        $0.groupWaitingFormat = "等你处理：%d"
        $0.remindersSetting = "提醒我"
        $0.remindersSettingHint = "会话在等待而无人回应时，Dynamic Island 会再次打开该会话并播放其提示音。该会话自己的终端标签页位于前台或屏幕已锁定时不会提醒。"
        $0.remindPermission = "未回应的权限请求"
        $0.remindQuestion = "未回答的问题"
        $0.remindFinished = "无人查看的已完成回合"
        $0.remindAfter = "多久后提醒"
        $0.remindEvery = "再次提醒"
        $0.remindOnce = "仅一次"
        $0.remindEveryFormat = "每 %d 分钟"
        $0.remindDuringFocus = "专注模式期间也提醒"
        $0.remindDuringFocusHint = "专注模式或勿扰模式开启时也会提醒。否则提醒会等到其结束后。"
        $0.reminderStill = "仍在等待"
        $0.reminderTitleFormat = "%d 个会话在等待"
        $0.placementSetting = "会话显示位置"
        $0.placementSettingHint = "会话可以显示在 Dynamic Island 中、其菜单栏图标下方的面板中，或同时显示在两处。即使关闭 Dynamic Island，菜单栏也能使用。"
        $0.placementIsland = "Dynamic Island"
        $0.placementMenuBar = "菜单栏"
        $0.placementBoth = "两者"
        $0.menuBarOpens = "会话需要你时打开面板"
        $0.menuBarOpensHint = "仅当你在桌面上或在 Openbar 中时才会打开，与 Dynamic Island 相同。否则图标会闪动，请求会继续等待。"
        $0.menuBarItemName = "Openbar 会话"
        $0.menuBarWaitingNone = "没有等你处理的内容"
        $0.menuBarWaitingOne = "%d 个会话正在等你"
        $0.menuBarWaitingFew = "%d 个会话正在等你"
        $0.menuBarWaitingMany = "%d 个会话正在等你"
        $0.menuBarOpenSessions = "打开会话"
        $0.menuBarOpenAsk = "打开"
        $0.menuBarSettings = "会话设置…"
        $0.menuBarAsksAction = "显示等待中的请求"
        $0.menuBarAnnouncementFormat = "%@ 需要你"
        $0.queueTitleFormat = "%d 个等待中"
        $0.allowAll = "全部允许"
        $0.allowAllHelp = "允许看起来安全的请求。其余的留在这里等你处理。"
        $0.batchApprovals = "最近的批量允许"
        $0.batchApprovalsHint = "队列中经“全部允许”放行的每个请求，最新的在前，并附有完整命令或文件路径。你逐个允许的请求不会列出。这台 Mac 上保留最近 500 条。"
        $0.batchApprovalsEmpty = "还没有请求经“全部允许”放行。"
        $0.batchApprovalsClear = "清除"
        $0.batchApprovalsCountFormat = "已允许 %d 个"
        $0.queueHeldBackFormat = "留给你：%d"
        $0.queueReview = "查看"
        $0.queueOpenHelp = "在会话页面上打开此请求"
        $0.riskUnassessed = "尚未检查"
        $0.riskRule = "你的设置要求先询问"
        $0.riskDeletes = "删除文件"
        $0.riskOutside = "在项目之外"
        $0.riskNetwork = "使用网络"
        $0.riskSystem = "更改系统"
        $0.riskRunsCode = "运行自己生成的代码"
        $0.riskUnfamiliar = "陌生工具"
        $0.autoMark = "自动"
        $0.autoMarkHelpCodex = "此处的 Codex 在关闭审批的情况下运行。Dynamic Island 会直接放行它的权限请求，但仍会把它的问题交给你。"
        $0.autoMarkHelpClaude = "此处的 Claude Code 以 bypass permissions 模式运行。Dynamic Island 会直接放行它的权限请求，但仍会把它的问题交给你。"
        $0.letThroughTitle = "已放行"
        $0.letThroughAlways = "始终继续"
        $0.moreLetThroughFormat = "还有 %d 个"
        $0.rulesTitle = "规则"
        $0.rulesCaption = "在显示卡片之前，允许、询问或拒绝任何代理的请求。拒绝优先于允许，串联或重定向的命令永远不会匹配允许。规则只保存在 Openbar 中，不会更改任何代理的设置。"
        $0.rulesEmpty = "还没有规则。"
        $0.ruleNew = "新规则"
        $0.ruleAdd = "添加规则"
        $0.ruleRemove = "移除规则"
        $0.ruleFolder = "文件夹"
        $0.ruleAgents = "代理"
        $0.ruleAllProjects = "所有项目"
        $0.ruleAllAgents = "所有代理"
        $0.ruleOutside = "仅限项目之外"
        $0.ruleRefused = "只能使用普通词语：不能有 ; | & > < $、引号或括号。"
        $0.ruleActionLabel = "操作"
        $0.ruleWhat = "匹配"
        $0.makeRule = "创建规则…"
        $0.byRuleTitle = "按规则"
        $0.ruleAllow = "允许"
        $0.ruleAsk = "询问"
        $0.ruleDeny = "拒绝"
        $0.ruleCommand = "命令"
        $0.ruleEdit = "文件编辑"
        $0.ruleTool = "工具"
        $0.rulePatternCommand = "开头的词，如 npm test"
        $0.rulePatternEdit = "文件或文件夹，如 src 或 *.env"
        $0.rulePatternTool = "工具名称，如 WebFetch"
        $0.allowedByRuleFormat = "按规则允许：%@"
        $0.deniedByRuleFormat = "按规则拒绝：%@"
        $0.continueAtFormat = "%@ 继续"
        $0.continueTitle = "额度重置后继续"
        $0.continueSwitch = "自动继续"
        $0.continueInFormat = "%@ 后继续"
        $0.continueSending = "正在继续…"
        $0.continuedFormat = "已于 %@ 继续。"
        $0.continuedLateFormat = "已于 %@ 延迟继续：重置时电脑处于睡眠状态。"
        $0.continueGaveUp = "刚继续就再次达到额度，Openbar 已停止尝试。"
        $0.continueFailed = "Openbar 无法在会话中输入。"
        $0.continueAfterLimitSetting = "额度重置后继续"
        $0.continueAfterLimitCaption = "会话因套餐额度停止时，Openbar 会在额度重置一分钟后向其输入回复。"
        $0.continueAfterLimitOff = "关闭"
        $0.continueAfterLimitAsk = "每个会话询问"
        $0.continueAfterLimitAlways = "始终"
        $0.continueAfterLimitText = "回复"
        $0.continueAfterLimitTextCaption = "Openbar 在会话中输入的内容。"
        $0.laterStartNow = "立即开始"
        $0.laterStartAt = "定时开始…"
        $0.laterToday = "今天"
        $0.laterTomorrow = "明天"
        $0.laterLimitReset = "在我的限额重置时"
        $0.laterHour = "时"
        $0.laterMinute = "分"
        $0.laterScheduleFormat = "在 %@ 开始"
        $0.laterCancel = "取消"
        $0.laterPast = "这个时间已经过了。"
        $0.laterFull = "Openbar 无法再安排更多会话。"
        $0.scheduledTitle = "已安排"
        $0.scheduledInFormat = "%@ 后"
        $0.scheduledAtResetFormat = "限额重置时，%@"
        $0.scheduledMissedFormat = "错过了 %@"
        $0.scheduledMissedHelp = "当时 Openbar 已关闭或电脑处于睡眠状态。"
        $0.scheduledFailedFormat = "未能开始：%@"
        $0.scheduledStarting = "正在开始…"
        $0.scheduledNoPrompt = "没有第一条提示"
        $0.scheduledEdit = "编辑"
        $0.scheduledSkip = "跳过"
        $0.scheduledSave = "保存"
        $0.scheduledCountFormat = "已安排 %@ 个"
        $0.worktreeCopyFiles = "复制的文件"
        $0.worktreeCopyFilesHelp = "此仓库的每个新 worktree 都会得到这些被忽略文件的副本。"
        $0.worktreeCopyFilesNone = "像 .env 这样被忽略的文件，不添加就不会进入 worktree。"
        $0.worktreeCopyFilesNoMatch = "没有被忽略的文件匹配这些模式。"
        $0.worktreeCopyShared = "来自仓库中的 .worktreeinclude"
        $0.worktreeCopyAdd = "添加文件或模式"
        $0.worktreeCopyRemoveFormat = "不再复制 %@"
        $0.worktreeCopyRefused = "请使用仓库内的路径或模式。"
        $0.worktreeSetupCommand = "准备命令"
        $0.worktreeSetupCommandHelp = "在代理启动前，于每个新 worktree 中运行。"
        $0.worktreeSetupFromFormat = "来自 %@ 的建议"
        $0.worktreeSetupClaudeHook = "这里由 WorktreeCreate 钩子创建 Claude Code 的 worktree，因此这些设置不适用。"
        $0.worktreeSettingUpTitle = "正在准备"
        $0.worktreeSettingUpFormat = "正在准备：%@"
        $0.worktreeSetupFailedCodeFormat = "准备失败，代码 %@"
        $0.worktreeSetupFailed = "准备提前停止"
        $0.worktreeSetupNotRun = "无法启动准备命令"
        $0.worktreeSetupInterrupted = "Openbar 在准备期间退出"
        $0.worktreeSetupCopyFailed = "部分文件无法复制"
        $0.worktreeSetupStartAnyway = "仍然启动"
        $0.worktreeSetupTryAgain = "重试"
        $0.worktreeSetupCopiedFormat = "已复制：%@"
        $0.worktreeSetupMissedFormat = "未复制：%@"
        $0.worktreeSetupOutput = "准备输出"
        $0.sendWhenDone = "完成后发送"
        $0.queuedTitle = "完成后发送出去"
        $0.queuedSending = "正在发送…"
        $0.queuedRemove = "移除"
        $0.unsentTitle = "未发送的提示"
        $0.unsentEnded = "会话在发送前已结束。"
        $0.unsentFailed = "Openbar 无法发送。"
        $0.unsentCopy = "复制"
        $0.unsentCopied = "已复制"
        $0.autoModeSetting = "让自动模式的会话无需经过 Dynamic Island"
        $0.autoModeSettingHint = "以智能体的免询问模式启动的会话从不在 Dynamic Island 上等待：Claude Code 使用 bypass permissions，Codex 关闭审批（yolo），Grok CLI 处于 always-approve。它的请求会立即执行，并列在其页面上。问题仍会交给你。"
        $0.alwaysProceedSetting = "始终继续"
        $0.alwaysProceedSettingHint = "Dynamic Island 会在任何模式下直接允许你所选智能体的所有权限请求，不再询问。问题仍会交给你。"
        $0.alwaysProceedConfirmTitleFormat = "要对 %@ 始终继续吗？"
        $0.alwaysProceedConfirmMessageFormat = "Dynamic Island 将允许 %@ 请求的每个命令和文件更改，适用于所有会话和模式，且不会先向你显示。这包括删除文件和访问网络。问题仍会交给你，每个被允许的请求都会列在会话页面上。"
        $0.alwaysProceedConfirm = "始终继续"
        $0.cancel = "取消"
        $0.alwaysProceedOnWarning = "已开启：此智能体的请求会直接允许，不再询问。"
        $0.waitingMinutesFormat = "已等待 %d 分钟"
        $0.waitingHoursMinutesFormat = "已等待 %1$d 小时 %2$d 分"
        $0.diffNewFile = "新文件"
        $0.diffDeletedFile = "删除该文件"
        $0.diffReplacesFile = "替换整个文件"
        $0.diffNewCell = "新单元格"
        $0.diffDeletedCell = "删除该单元格"
        $0.diffEveryMatch = "所有匹配项"
        $0.diffCellFormat = "单元格 %@"
        $0.diffPlacesFormat = "%d 处"
        $0.diffMovesToFormat = "移动到 %@"
        $0.diffMoreLinesOne = "… 还有 %d 行"
        $0.diffMoreLinesFew = "… 还有 %d 行"
        $0.diffMoreLinesMany = "… 还有 %d 行"
        $0.diffHiddenLinesOne = "%d 行未更改"
        $0.diffHiddenLinesFew = "%d 行未更改"
        $0.diffHiddenLinesMany = "%d 行未更改"
        $0.diffShowLine = "显示该行"
        $0.diffShowAllOne = "显示全部 %d 行"
        $0.diffShowAllFew = "显示全部 %d 行"
        $0.diffShowAllMany = "显示全部 %d 行"
        $0.diffShowBelowFormat = "向下再显示 %d 行"
        $0.diffShowAboveFormat = "向上再显示 %d 行"
        $0.diffCountsFormat = "新增 %1$d 行，删除 %2$d 行"
        $0.diffAdded = "新增"
        $0.diffRemoved = "删除"
        $0.diffUnchanged = "未更改"
        $0.diffLineFormat = "%1$@，第 %2$d 行"
        $0.answerInAgentFormat = "请在 %@ 中回应此请求。"
        $0.onlyAgentAnswersFormat = "只有 %@ 能回应此请求。"
        $0.originHelpCowork = "Claude Desktop 中的 Cowork 会话"
        $0.originHelpDesktop = "Claude Desktop 的 Code 标签页中的会话"
        $0.claudeDesktopCodeTab = "Code 标签页会话"
        $0.claudeDesktopCodeTabHint = "Claude Desktop 的 Code 标签页中的会话，带有 Desktop 标签。它们通过 Claude Code 的钩子传入，因此可以在 Dynamic Island 上回应权限请求。"
        $0.claudeDesktopCowork = "读取 Cowork 会话"
        $0.claudeDesktopCoworkHint = "在不修改的情况下读取 Claude Desktop 为 Cowork 保存的会话文件，列出最近几分钟内活跃的会话。Cowork 只在 Claude Desktop 中提问和接收回复。"
        $0.replyInAgentFormat = "在 %@ 中回复"
        $0.agentHooksOutdated = "需要更新"
        $0.tryAgain = "重试"
        $0.agentOff = "已关闭"
        $0.agentTurningOff = "正在关闭…"
        $0.agentConnected = "已连接"
        $0.agentConnectedNotFound = "已连接，但未在这台 Mac 上找到"
        $0.agentUpdating = "正在更新…"
        $0.agentConnecting = "正在连接…"
        $0.opensInTerminalFormat = "%@ 会在终端中打开，并带上你的第一条提示词。"
        $0.agentHooksUnreadable = "无法读取其设置"
        $0.agentsTitle = "更多智能体"
        $0.agentsHint = "这台 Mac 上安装的每个智能体都会单独连接：Dynamic Island 会先做备份，再把它的钩子或插件添加到你自己的旁边。关闭某个智能体只会移除 Dynamic Island 添加的内容。"
        $0.agentHintGemini = "钩子位于 ~/.gemini/settings.json，与你自己的钩子并列。会话会显示正在运行的内容，以及 Gemini CLI 何时在等你。在其终端可以接收按键的地方，“允许”、“始终”和“拒绝”会替你按下提示中对应的键（需要 Gemini CLI 0.66 或更高版本）；在其他地方请在 Gemini CLI 中回答。回复会输入到其终端中。"
        $0.agentHintCopilot = "Dynamic Island 自己的钩子文件，位于 ~/.copilot/hooks。会话会显示正在运行的内容，以及 Copilot CLI 何时在等你。在其终端可以接收按键的地方，“允许”、“始终”和“拒绝”会替你按下提示中对应的键（需要 Copilot CLI 1.0.105 或更高版本）；在其他地方请在 Copilot CLI 中回答。回复会输入到其终端中。"
        $0.agentHintOpenCode = "Dynamic Island 自己的插件，位于 ~/.config/opencode/plugins。它会显示每个会话在做什么，并让你在 Dynamic Island 上允许或拒绝 OpenCode 的权限请求、发送回复。"
        $0.agentHintCursor = "钩子位于 ~/.cursor/hooks.json，与你自己的钩子并列，用于 Cursor 的智能体和 cursor-agent。批准仍在 Cursor 中进行；“打开”会带你前往。"
        $0.agentHintPi = "Dynamic Island 自己的扩展，位于 ~/.pi/agent/extensions。它会显示每个会话在做什么，并从 Dynamic Island 发送回复；Pi 不请求权限，其他扩展打开的对话框需在 Pi 中回答。"
        $0.agentHintVibe = "钩子位于 ~/.vibe/hooks.toml，排在你自己的钩子之后。会话会显示正在运行的内容，以及 Mistral Vibe 何时在等你。通过“新建会话”启动的会话，其批准和问题会经由 Vibe App 服务器在这里回答；你自己启动的会话需在终端中回答，回复也会输入到那里。"
        $0.agentHintDevin = "钩子位于 ~/.config/devin/config.json，与你自己的钩子并列。会话会显示正在运行的内容，以及 Devin CLI 何时在等你；其权限提示需在终端中回答，回复也会输入到那里。"
        $0.agentHintGrok = "钩子位于 ~/.grok/hooks 中 Dynamic Island 自己的文件里。会话会显示正在运行的内容，以及 Grok CLI 何时在等你。在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中，“允许”和“拒绝”会在其提示处按下 Return 或 Ctrl-C；在其他地方请在 Grok CLI 中回答。其问题需在 Grok CLI 中回答，回复会输入到其终端中。"
        $0.agentHintZCode = "钩子位于 ~/.zcode/cli/config.json，与你自己的钩子并列，用于 zcode 和 ZCode App。会话会显示正在运行的内容，以及 ZCode 何时在等你。“允许”、“拒绝”及其问题可在这里或 ZCode 中回答，以先回答的为准；回复会输入到 zcode 会话的终端中。"
        $0.agentHintQwen = "钩子位于 ~/.qwen/settings.json，与你自己的钩子并列，用于 qwen。会话会显示正在运行的内容，以及 Qwen Code 何时在等你。“允许”和“拒绝”在 Dynamic Island 上回答，Dynamic Island 会保留 Qwen Code 的请求直到你回答：如要改在 Qwen Code 中回答，请按“打开”。其问题和计划也在 Dynamic Island 上回答，方式是向其终端输入按键；回复同样会输入到那里。"
        $0.agentInEditorFormat = "%2$@ 中的 %1$@"
        $0.agentHintCline = "不会向 Cline 添加任何内容：Dynamic Island 读取 Cline 保存在 ~/.cline 中的会话，来源包括 VS Code（及基于它的编辑器）和 cline。在 CLI 中，“批准”、“拒绝”及其问题可在 Dynamic Island 上回答，方式是向其终端输入按键，或通过 Cline 的 hub；回复也是如此。扩展会在自己的面板中询问，“打开”会带你前往。"
        $0.agentHintKimi = "钩子位于 ~/.kimi-code/config.toml，与你自己的钩子并列，用于 kimi、kimi web 和 Kimi Code App。会话会显示正在运行的内容，以及 Kimi Code 何时在等你。“允许”、“始终”、“拒绝”、其问题和计划都在 Dynamic Island 上回答：在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中通过向其终端输入按键，在 kimi web 和 App 中则通过 Kimi 自己的服务器。回复也是如此。Kimi Code for VS Code 会在自己的面板中询问，“打开”会带你前往。"
        $0.agentHintGoose = "不会向 Goose 添加任何内容：Dynamic Island 读取 Goose 保存在 ~/.local/share/goose 中的会话，来源包括 goose session、goose run、其桌面 App，以及你编辑器中的 goose acp。在 CLI 中，“允许”、“始终”和“拒绝”在 Dynamic Island 上回答，方式是向其终端输入按键，回复也是如此。桌面 App 和编辑器会在自己的窗口中询问，“打开”会带你前往。"
        $0.agentHintOpenClaw = "Dynamic Island 自己的插件，位于 ~/.openclaw/extensions，并在 openclaw.json 中与你自己的设置并列启用。来自 openclaw tui、Control UI 和你的聊天 App 的会话会显示正在运行的内容，以及 OpenClaw 何时在等你。打开 OpenClaw 的 exec 审批后，它询问的命令可在 Dynamic Island 上用“允许”、“始终”和“拒绝”回答，回复会直接进入会话。"
        $0.agentHintAider = "不会向 Aider 添加任何内容：Dynamic Island 通过进程找到 aider，并读取其聊天记录和终端。在 Terminal、iTerm2、tmux、WezTerm 或 kitty 中，Dynamic Island 能从屏幕上读到问题，其是/否问题可在 Dynamic Island 上回答，方式是向其终端输入按键；在其他地方请在 Aider 中回答。回复也会输入到那里。"
        $0.agentHintAmp = "Dynamic Island 自己的插件，位于 ~/.config/amp/plugins，用于 amp 以及为你的 Amp 线程提供服务的运行器。线程会显示正在运行的内容，以及 Amp 何时在等你。Amp 默认不询问任何事；你自己的规则或插件发出的询问需在 Amp 中回答，“打开”会带你前往。回复会直接进入线程。"
        $0.agentHintDeepSeek = "Dynamic Island 自己的插件，位于 ~/.dsh，由 ~/.dsh/cordis.patch.yml 中与你自己的配置并列的一行加载，用于 dsh web、DeepSeek Harness App、dsh headless 和 dsh acp。会话会显示正在运行的内容，以及 DeepSeek Harness 何时在等你。“允许”、“拒绝”及其问题可在 Dynamic Island 上或其自己的窗口中回答，以先回答的为准，回复会直接进入会话。已在运行的 dsh 要重启后才会用上插件的更改。"
        $0.agentHintCodeBuddy = "钩子位于 ~/.codebuddy/settings.json，与你自己的钩子并列，用于 codebuddy 和 CodeBuddy IDE。会话会显示正在运行的内容，以及 CodeBuddy 何时在等你。“允许”和“拒绝”在 Dynamic Island 上回答，Dynamic Island 会保留 CodeBuddy Code 的请求直到你回答：如要改在 CodeBuddy 中回答，请按“打开”。其问题和计划也在 Dynamic Island 上回答，方式是在 iTerm2、tmux、zellij、WezTerm、kitty 或 Alacritty 中输入按键；回复会输入到其终端中。IDE 会在自己的窗口中询问。"
        $0.agentHintCommandCode = "Dynamic Island 自己的 mod，位于 ~/.commandcode/mods，用于 cmd、cmd -p 和 cmd acp。会话会显示正在运行的内容，以及 Command Code 何时在等你。“允许”、“拒绝”及其问题在 Dynamic Island 上回答，Dynamic Island 会保留 Command Code 的请求直到你回答：如要改在 Command Code 中回答，请按“打开”。计划和 Command Code 的安全检查需在 Command Code 中回答。回复会直接进入会话。已在运行的会话要重启后才会加载该 mod。"
        $0.agentHintMiniMax = "钩子位于 ~/.minimax/hooks.json，与你自己的钩子并列，用于 mcode。会话会显示正在运行的内容，以及 MiniMax 何时在等你。“允许”和“拒绝”只能在 Dynamic Island 上回答几秒钟，这是 MiniMax 等待钩子的时长；之后 MiniMax 会在其终端中询问，Dynamic Island 仍可在 iTerm2、tmux、zellij、WezTerm、kitty 或 Alacritty 中通过按键回答。其问题和计划也以同样方式回答。回复会输入到其终端中。"
        $0.agentHintMiMo = "Dynamic Island 自己的插件，位于 ~/.config/mimocode/plugins，用于 mimo 和 Xiaomi MiMo App，其引擎是 MiMo Code。会话会显示正在运行的内容，以及 MiMo 何时在等你。“允许”、“拒绝”及其问题可在 Dynamic Island 上或 MiMo 中回答，以先回答的为准，回复会直接进入会话。MiMo 在启动时加载插件：点按“安装”后，请将已在运行的 mimo 或 Xiaomi MiMo 重启一次。"
        $0.agentHintOhMyPi = "Dynamic Island 自己的扩展，位于 ~/.omp/agent/extensions，用于 omp。会话会显示正在运行的内容，以及 Oh My Pi 何时在等你。“允许”、“拒绝”、计划及其问题可在 Dynamic Island 上或 Oh My Pi 中回答，以先回答的为准；Dynamic Island 无法显示的表单、安全检查或受限文件夹需在 Oh My Pi 中回答。回复会直接进入会话。已在运行的会话要重启后才会加载该扩展。"
        $0.agentHintQoder = "钩子位于 ~/.qoder/settings.json，与你自己的钩子并列，用于 qodercli 和 Qoder IDE。会话会显示正在运行的内容，以及 Qoder 何时在等你。“允许”、“拒绝”、“始终”、其问题和计划可在 Dynamic Island 上或 Qoder 中回答，以先回答的为准，回复会输入到其终端中。IDE 会在自己的窗口中询问。如需 Qoder CN 或 QoderWork，请在“钩子”页面添加 ~/.qoder-cn 或 ~/.qoderwork。"
        $0.agentHintKilo = "Dynamic Island 自己的插件，位于 ~/.config/kilo，用于 kilo、Kilo Desktop 以及 VS Code 和 JetBrains 中的 Kilo Code（它们内部运行 kilo）。会话会显示正在运行的内容，以及 Kilo 何时在等你。“允许”、“拒绝”、其问题和计划可在 Dynamic Island 上或 Kilo 中回答，以先回答的为准，回复会直接进入会话。Kilo 在启动时加载插件：点按“安装”后，请将已在运行的 kilo、Kilo Desktop 或编辑器重启一次。"
        $0.agentHintTrae = "钩子位于 ~/.trae/hooks.json，与你自己的钩子并列，用于 TRAE IDE、其 SOLO 模式和 Agent 窗口。在 Trae 中打开 Settings › Hooks › Global 后，Trae 才会运行这些钩子。会话会显示正在运行的内容，以及 Trae 何时在等你；其批准和问题需在 Trae 中回答。如需 TRAE CN，请在“钩子”页面添加 ~/.trae-cn。"
        $0.agentHintTraeCli = "钩子位于 ~/.trae/cli/hooks.json，与你自己的钩子并列，用于 traecli。TRAE CLI 会要求你对新钩子确认一次信任：选择 Trust all 并继续。会话会显示正在运行的内容，以及 TRAE CLI 何时在等你。“允许”和“拒绝”在 Dynamic Island 上回答，Dynamic Island 会保留 TRAE CLI 的请求直到你回答；打开会话后，它会在其终端中询问。其问题和计划需在终端中回答，回复也会输入到那里。"
        $0.agentHintKiro = "Dynamic Island 自己的钩子文件，位于 ~/.kiro/hooks，用于 kiro-cli。会话会显示正在运行的内容，以及 Kiro CLI 何时在等你。“允许”和“拒绝”在 Dynamic Island 上回答，Dynamic Island 会保留 Kiro 的请求直到你回答；打开会话后，Kiro 会在其终端中询问，Dynamic Island 仍可在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中通过按键回答。回复也会输入到那里。"
        $0.agentHintDroid = "钩子位于 ~/.factory，与你自己的钩子并列，用于 droid。会话会显示正在运行的内容，以及 Factory Droid 何时在等你。“允许”和“拒绝”、其问题和规格说明都在 Dynamic Island 上回答，方式是在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中向其终端输入按键；在其他地方请在 Factory Droid 中回答。回复也会输入到那里。"
        $0.agentHintHermes = "钩子位于 ~/.hermes/config.yaml，与你自己的钩子并列，用于 hermes、其终端界面和 App。Hermes 会要求你逐个允许每个新钩子一次：在其终端中回答 y，或运行一次 hermes --accept-hooks。在此之前，其 App 和网关会跳过这些钩子。“允许”、“拒绝”及其问题可在 Dynamic Island 上回答，适用于其终端界面、Ink 界面和 App。sudo 密码仍需在 Hermes 中输入。它在 Telegram、Discord 等平台上回复的聊天不会列出。"
        $0.hermesOff = "开启后会将 Dynamic Island 的钩子添加到 ~/.hermes/config.yaml，与你的钩子并列。之后 Hermes 会在首次运行每个钩子前，在其终端中询问一次。"
        $0.hermesWaitingFormat = "Hermes 尚未允许 Dynamic Island 的 %d 个钩子，因此会跳过它们。hermes 在终端中询问时请回答 y，或运行一次 hermes --accept-hooks。"
        $0.hermesApproved = "Hermes 会运行 Dynamic Island 的钩子。你可以在 Dynamic Island 上回答其权限提示和问题。"
        $0.agentHintAntigravity = "钩子位于 ~/.gemini/config/hooks.json，与你自己的钩子并列，用于 Antigravity 的 App、IDE 和 agy。会话会显示其智能体正在运行的内容；批准仍在 Antigravity 中进行，“打开”会带你前往。"
        $0.stepProject = "项目"
        $0.stepAgent = "智能体"
        $0.stepOptions = "选项"
        $0.stepPrompt = "提示词"
        $0.stepsLabel = "步骤"
        $0.stepLabelFormat = "第 %1$d 步，共 %2$d 步：%3$@"
        $0.previousStep = "返回"
        $0.nextStep = "下一步"
        $0.rememberedProject = "按上次的设置开始。点按即可前往提示词。"
        $0.safeCommands = "安全命令"
        $0.safeCommandsHelp = "仅在本会话中无需询问即可运行。其他操作仍会在这里询问。"
        $0.safeCountOne = "%d 条安全命令"
        $0.safeCountFew = "%d 条安全命令"
        $0.safeCountMany = "%d 条安全命令"
        $0.addCommand = "添加命令"
        $0.removeCommand = "移除"
        $0.commandRefused = "仅限简单命令：不能包含引号、; | & > $ 或 *。"
        $0.replyWarpMultiplexer = "会话在 tmux 或 zellij 中运行时，回复才能送到 Warp"
        $0.unsureNotShownFormat = "无法确定此会话的 %@ 标签页是否位于前台，因此没有输入任何内容"
        $0.unsureSeveralFormat = "有多个 %@ 标签页看起来都像此会话的标签页，因此没有输入任何内容"
        $0.unsureTakenFormat = "此会话的 %@ 标签页中有其他程序在前台运行，因此没有输入任何内容"
        $0.replyJetBrainsBridge = "安装 JetBrains 桥接即可回复"
        $0.replyJetBrainsRestartFormat = "重启 %@ 即可回复"
        $0.bridgeSettings = "设置"
        $0.jetbrainsTitle = "JetBrains 桥接"
        $0.jetbrainsNone = "未找到 JetBrains IDE"
        $0.jetbrainsHint = "“打开”会在任何 JetBrains IDE 中找到会话的项目窗口。安装桥接插件后，它还会选中终端标签页，回复也会输入其中。IDE 会在重启时加载插件。"
        $0.installPlugin = "安装插件"
        $0.updatePlugin = "更新插件"
        $0.removeBridge = "移除"
        $0.jetbrainsRestartFormat = "重启 %@ 以加载"
        $0.jetbrainsRestartRemovedFormat = "重启 %@ 以卸载"
        $0.jetbrainsMissing = "此 Openbar 版本不含 JetBrains 桥接。"
        $0.recentShow = "最近的会话"
        $0.recentBack = "运行中的会话"
        $0.recentSearch = "搜索"
        $0.recentResume = "继续"
        $0.recentBackground = "在后台继续"
        $0.recentFork = "分叉"
        $0.recentFolder = "打开文件夹"
        $0.recentCopy = "拷贝继续命令"
        $0.recentCopied = "已拷贝"
        $0.recentHide = "隐藏"
        $0.recentHidden = "已隐藏"
        $0.recentUndo = "撤销"
        $0.recentClear = "清除最近会话"
        $0.recentClearConfirmFormat = "清除 %d 个"
        $0.recentEmptyTitle = "暂无最近会话"
        $0.recentEmptyDetail = "会话结束后会显示在这里。"
        $0.recentNoMatches = "无匹配项"
        $0.recentFinished = "已完成"
        $0.recentStopped = "已停止"
        $0.recentLimit = "已达额度上限"
        $0.recentLimitResetsFormat = "额度于 %@ 重置"
        $0.recentWorktreeGone = "worktree 已移除"
        $0.recentRecreate = "重新创建"
        $0.recentMainFolder = "主文件夹"
        $0.recentFolderGone = "文件夹已不存在"
        $0.recentFailed = "操作失败"
        $0.recentMore = "更多"
        $0.recentAskPlaceholder = "接下来要它做什么？"
        $0.recentSetting = "最近的会话"
        $0.recentSettingHelp = "已结束、可随时继续的会话。隐藏或清除会话绝不会触碰智能体自己的文件。"
        $0.recentDays = "保留时长"
        $0.recentDaysOne = "%d 天"
        $0.recentDaysFew = "%d 天"
        $0.recentDaysMany = "%d 天"
        $0.running = "运行中"
        $0.runningStop = "停止"
        $0.runningStopHold = "按住以停止它及其启动的进程"
        $0.runningStopFailed = "无法停止。按住以重试。"
        $0.runningOpenPortFormat = "在浏览器中打开 %@"
        $0.runningCountFormat = "%d 个运行中"
        $0.endedMark = "已结束"
        $0.endedReply = "其代理已退出；它留下仍在运行的内容见下方。"
        $0.runningGuess = "不在其代理之下：按会话的文件夹和开始时间匹配。请在其运行处停止它。"
        $0.asksYou = "有问题要问你"
        $0.shortSummary = "简短总结"
        $0.shortSummaryCaption = "每个结束的回合用一句话说明：做了什么，以及会话需要你做什么。"
        $0.shortSummaryFound = "有的时候显示"
        $0.shortSummaryAsk = "让代理来写"
        $0.shortSummaryAskCaption = "每条提示词还会请代理在回复末尾为 Openbar 写一行。这会消耗少量 token，这一行也会显示在终端里。"
        $0.shortSummaryPreviewsFormat = "请先打开“%@”。"
    }
}
