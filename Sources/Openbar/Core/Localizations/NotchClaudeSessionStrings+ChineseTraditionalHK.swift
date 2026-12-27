// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let zhHK = NotchClaudeSessionStrings(
        title: "工作階段",
        summary: "執行中的 Claude Code 和 Codex 工作階段，以及每個工作階段需要你處理的事。",
        settingsDescription: "讀取 Claude Code 和 Codex 在這部 Mac 上為每個執行中工作階段保存的狀態。除非你開啟預覽，否則不會讀取提示和回覆，而且它們絕不會離開你的 Mac。",
        emptyTitle: "沒有執行中的工作階段",
        emptyDetail: "在終端機或編輯器中啟動 Claude Code 或 Codex，它就會在這裡出現。",
        generating: "工作中",
        runningTool: "執行中",
        waitingPermission: "需要權限",
        waitingInput: "需要你處理",
        finished: "完成",
        idle: "閒置",
        limited: "已達額度上限",
        resumesFormat: "%@ 恢復",
        limitsSetting: "顯示計劃額度",
        limitsSettingHint: "Claude、Codex 或 Grok 的額度快用完時，會在橫條上顯示，並告訴你因達到額度而停止的工作階段何時繼續。即使關閉了 AI 代理功能，動態島仍會為此繼續讀取額度。",
        allow: "允許",
        alwaysAllow: "永遠",
        alwaysOn: "永遠：開啟",
        alwaysOnHelp: "⌘T。自動允許此 Codex 任務的每個請求。任務結束時會關閉。",
        alwaysOffHelp: "正在允許此 Codex 任務的每個請求。按一下即可關閉。",
        cancelAlways: "取消",
        cancelAlwaysHelp: "停止自動允許此任務的請求。",
        deny: "拒絕",
        plan: "待批准的計劃",
        approvePlan: "批准",
        keepPlanning: "繼續規劃",
        planAuto: "自動模式",
        planAutoHelp: "批准計劃並切換到自動模式，由審查模型檢查 Claude 的操作，而不是詢問你。",
        planAcceptEdits: "接受編輯",
        planAcceptEditsHelp: "批准計劃，讓 Claude 不經詢問就編輯檔案。",
        planBypass: "略過權限",
        planBypassHelp: "批准計劃並使用 bypass permissions，Claude 不會再詢問任何事。",
        planManual: "手動",
        planManualHelp: "批准計劃，Claude 每次編輯前都會先詢問。",
        answerInTerminal: "請在終端機回答這個問題。",
        question: "Claude 問",
        questionCodex: "Codex 問",
        pickAny: "選擇所有適用的項目",
        ownAnswer: "或自行輸入答案…",
        sendAnswer: "回答",
        skip: "略過",
        questionHint: "你的答案會直接傳給 Claude。按 Return 傳送你寫的內容，按 ⌘N 略過問題。",
        questionHintCodex: "你的答案會直接傳給 Codex。按 Return 傳送你寫的內容，按 ⌘N 略過問題。",
        open: "打開",
        enlarge: "放大",
        leftRunningFormat: "%d 個服務仍在執行",
        showDetails: "顯示詳細資料",
        hideDetails: "隱藏詳細資料",
        rename: "重新命名",
        renamePlaceholder: "為此工作階段命名",
        conversation: "對話",
        noMessages: "尚未有任何對話。",
        answer: "摘要",
        showAllFormat: "顯示全部 %d 項",
        showLess: "顯示較少",
        shrink: "縮小",
        smallerText: "縮小文字",
        largerText: "放大文字",
        sendShortcut: "⌘↩ 傳送",
        pasteImages: "按 ⌘V 或拖放以加入圖片",
        removeImage: "移除圖片",
        imageFormat: "圖片 %d",
        imageUnavailable: "無法顯示圖片",
        send: "傳送",
        replyPlaceholder: "回覆 Claude…",
        replyPlaceholderCodex: "回覆 Codex…",
        replyUnavailable: "回覆暫時未能傳到此工作階段",
        replyUnavailableFormat: "暫時未能在 %@ 中回覆",
        replyKittyRemote: "在 kitty.conf 中開啟遙距控制即可回覆",
        openInFormat: "在 %@ 中打開",
        replyWhileWaiting: "請先回答提示",
        replyWhileDialog: "請先在終端機關閉對話框",
        tasksFormat: "%1$d/%2$d 個任務",
        subagents: "子代理",
        moreSubagentsFormat: "另外 %d 個",
        recentTools: "最近",
        lastReply: "最後回覆",
        previewsOff: "在設定中開啟預覽，即可查看 Claude 寫了甚麼。",
        previewsOffCodex: "在設定中開啟預覽，即可查看 Codex 寫了甚麼。",
        permissionNotice: "需要權限",
        inputNotice: "正在等你",
        finishedNotice: "完成",
        finishedAfterFormat: "%@ 後完成",
        liveActivity: "在相機旁顯示工作階段",
        autoExpand: "有工作階段需要你時打開動態島",
        autoExpandHint: "不會取代你已打開的頁面。",
        waitingSound: "工作階段等待時播放聲音",
        waitingSoundHint: "工作階段請求權限、提出問題或等你批准計劃時，會播放短促的提示音。如果只是一輪結束、動態島已在顯示該工作階段，或該工作階段的終端機分頁在最前面，就不會發出聲音。",
        waitingSoundChoice: "聲音",
        playSound: "播放",
        contentPreview: "顯示預覽",
        contentPreviewHint: "顯示標題、指令、檔案名稱和對話內容。這些內容只保留在記憶體中，關閉此選項時會被清除。",
        hooksTitle: "Claude Code hook",
        hooksHint: "動態島透過 hook 顯示正在執行的工具、回應權限提示及回答 Claude 的問題。hook 會先備份，再加入下方每個 Claude 帳戶的 settings.json，與你自己的 hook 並存。App 沒有執行時，Claude Code 會照常在終端機中詢問。",
        hooksInstalled: "已安裝",
        hooksMissing: "未安裝",
        installHooks: "安裝 hook",
        removeHooks: "移除 hook",
        hooksFailedFormat: "無法更改設定：%@",
        shortcutsHint: "⌘Y 允許，⌘N 拒絕，即使正在使用其他 App 也有效。",
        shortcutsHintAlways: "⌘Y 允許，⌘T 選擇「永遠」，⌘N 拒絕，即使正在使用其他 App 也有效。",
        shortcutsHintPlanFormat: "⌘Y 以「%@」批准，⌘N 繼續規劃，即使正在使用其他 App 也有效。",
        commandCut: "指令太長，無法在這裡完整顯示。允許前請打開完整指令。",
        commandControls: "含有不可見字元。允許前請打開完整指令查看。",
        commandIncomplete: "代理程式沒有傳送完整指令，因此無法在這裡允許。請拒絕，或在代理程式中回答。",
        commandTooLarge: "指令太大，無法在這裡打開，因此無法在這裡允許。請拒絕，或在代理程式中回答。",
        commandOpen: "完整指令。不可見字元會顯示為 ⟦U+XXXX⟧。",
        showCommand: "顯示全部",
        hideCommand: "隱藏",
        openingCommand: "正在打開…",
        commandOpenFailed: "無法打開指令。「允許」維持停用。",
        shortcutsHintInspect: "⌘N 拒絕。打開完整指令後，即可用按鈕允許。",
        shortcutsHintDenyOnly: "⌘N 拒絕，即使正在使用其他 App 也有效。",
        sendFailed: "無法連接該終端機",
        sendWhileWaiting: "它正在等待提示，請先回答。",
        sendTypedAsked: "它先開始詢問了。你的內容已在其輸入框中，尚未傳送。",
        sendTypedNotSent: "你的內容已在其輸入框中，但未能按下 Return。",
        bridgeTitle: "編輯器擴充功能",
        bridgeHint: "回覆 VS Code、Cursor、Windsurf 或 Antigravity 終端機中的工作階段時，會經過此 App 附帶的小型擴充功能。它只會在你要求時顯示終端機或在其中輸入。",
        codexHint: "毋須安裝任何東西。Codex 開啟時，動態島會與 Codex 執行的 App 伺服器通訊，因此批准和回覆會直接傳給 Codex 本身，而不經終端機。",
        codexConnected: "已連接",
        codexNotRunning: "隨 Codex 啟動",
        codexNotFound: "未在這部 Mac 上找到",
        installBridge: "安裝擴充功能",
        updateBridge: "更新擴充功能",
        settingsUnreadable: "無法讀取 settings.json，因此沒有更改它",
        settingsBusy: "Claude Code 不斷更改 settings.json",
        settingsNoBackup: "無法保留 settings.json 的副本，因此沒有更改它",
        bridgeMissing: "App 中缺少擴充功能",
        editorMissingFormat: "未安裝 %@",
        bridgePackageFailed: "無法封裝擴充功能",
        bridgeRefusedFormat: "%@ 拒絕了擴充功能",
        bridgeNoEditors: "這部 Mac 上沒有 VS Code、Cursor、Windsurf 或 Antigravity",
        openFailed: "找不到該視窗",
        backgroundMark: "背景",
        backgroundHelp: "在背景執行，沒有終端機。「打開」會為它連接一個終端機。",
        backgroundStopped: "已停止",
        backgroundFailed: "失敗",
        backgroundNeedsReply: "需要回覆",
        logs: "記錄",
        logsTitle: "最近輸出",
        logsEmpty: "尚未有輸出",
        logsGone: "已停止的工作階段不會保留輸出。打開即可恢復。",
        stopSession: "停止",
        stopConfirm: "要停止此工作階段嗎？對話會保留，「打開」即可恢復。",
        removeSession: "移除",
        removeConfirm: "要永久移除此工作階段嗎？Claude Code 會刪除它，並在安全時刪除其 worktree。",
        keepSession: "保留",
        replyEnded: "打開此工作階段以繼續",
        commandFailed: "Claude Code 無法完成此操作",
        newSession: "新工作階段",
        chooseFolder: "資料夾",
        browseFolder: "瀏覽…",
        noRecentFolders: "尚未有最近的項目",
        firstPrompt: "第一個提示（可選）",
        firstPromptRequired: "第一個提示",
        runInBackground: "背景",
        runInTerminal: "終端機",
        backgroundOffHelp: "Claude Code 已關閉 Agent View，因此工作階段只能在終端機中啟動。",
        startSession: "開始",
        folderNotTrusted: "Claude Code 尚未信任此資料夾。請先在終端機中啟動一次並選擇「是」。",
        ownWorktree: "獨立 worktree",
        ownWorktreeHelp: "在獨立的 git worktree 中執行工作階段，令同一項目的工作階段不會改動彼此的檔案。",
        worktreeNamePlaceholder: "Worktree 名稱",
        worktreeNotRepo: "不是 git 儲存庫，因此工作階段會在該資料夾中執行。",
        worktreeFromHead: "未提交的變更會留在這裡。worktree 會從最後一次提交開始。",
        worktreeFailed: "無法建立 worktree",
        worktreeMark: "Worktree",
        openWorktree: "打開資料夾",
        copyBranch: "拷貝分支",
        branchCopied: "已拷貝",
        removeWorktree: "移除 worktree",
        removeWorktreeConfirm: "要移除此 worktree 嗎？其分支及上面的提交會保留。",
        worktreeUnsaved: "此 worktree 有未儲存的變更。仍要移除嗎？",
        removeAnyway: "仍要移除",
        agentPicker: "代理程式",
        modelPicker: "模型",
        defaultModel: "預設",
        effortPicker: "推理強度",
        defaultEffort: "預設",
        backgroundNeedsPrompt: "在背景執行時，工作階段需要第一個提示。",
        codexNotStarted: "Codex 的背景伺服器未能啟動。請改用終端機。",
        codexFailed: "Codex 無法啟動工作階段",
        background: "在背景",
        buddies: "每個工作階段都有小夥伴",
        buddiesHint: "每個工作階段和子代理都有自己的小夥伴，服裝隨機搭配：Claude Code 是 Clawd，Codex 是小機械人。在工作階段頁面上按一下小夥伴即可更換服裝。",
        wardrobe: "衣櫃",
        dressUp: "更換服裝",
        dressUpFormat: "更換 %@ 的服裝",
        surpriseMe: "給我驚喜",
        ownOutfit: "換回原本的服裝",
        goToSession: "前往工作階段",
        shellTitle: "外殼",
        hatTitle: "帽子",
        eyewearTitle: "眼鏡與面具",
        extrasTitle: "配件",
        nothing: "無",
        shells: [
            .amber: "琥珀",
            .clay: "黏土",
            .coral: "珊瑚",
            .iris: "鳶尾花色",
            .midnight: "午夜色",
            .mint: "薄荷",
            .moss: "苔蘚",
            .orchid: "蘭花色",
            .rose: "玫瑰",
            .sky: "天空",
            .teal: "青綠色",
        ],
        hats: [
            .beanie: "冷帽",
            .beret: "貝雷帽",
            .bowEars: "蝴蝶結老鼠耳",
            .cap: "鴨舌帽",
            .chef: "廚師帽",
            .crown: "皇冠",
            .doomHood: "毀滅博士頭罩",
            .lokiHorns: "洛基頭角",
            .mouseEars: "老鼠耳",
            .party: "派對帽",
            .propeller: "螺旋槳帽",
            .sorcererHat: "魔法師帽",
            .santaHat: "聖誕帽",
            .pirateHat: "海盜帽",
            .cowboyHat: "牛仔帽",
            .graduationCap: "學士帽",
            .halo: "光環",
            .bunnyEars: "兔耳朵",
            .elfHat: "精靈帽",
            .antlers: "馴鹿角",
            .earmuffs: "耳罩",
            .treeHat: "聖誕樹",
            .snowPile: "積雪",
            .thorHelmet: "雷神奇俠頭盔",
            .topHat: "高禮帽",
            .wonderTiara: "神奇女俠頭冠",
        ],
        eyewears: [
            .anaglyph: "3D 眼鏡",
            .batmanMask: "蝙蝠俠面具",
            .blackPantherMask: "黑豹面具",
            .captainMask: "美國隊長面具",
            .daredevilMask: "夜魔俠面具",
            .deadpoolMask: "死侍面具",
            .doomMask: "毀滅博士面具",
            .flashMask: "閃電俠面具",
            .glasses: "眼鏡",
            .greenLanternMask: "綠燈俠面具",
            .ironManMask: "鐵甲奇俠面具",
            .monocle: "單片眼鏡",
            .robinMask: "羅賓面具",
            .heartGlasses: "愛心眼鏡",
            .catEyeGlasses: "貓眼眼鏡",
            .pixelShades: "像素墨鏡",
            .skiGoggles: "滑雪護目鏡",
            .eyePatch: "眼罩",
            .redNose: "紅鼻子",
            .whiteBeard: "白鬍子",
            .round: "圓框眼鏡",
            .shades: "太陽眼鏡",
            .spiderManMask: "蜘蛛俠面具",
            .starLordMask: "星爵面具",
            .venomMask: "毒魔面具",
            .wolverineMask: "狼人面具",
        ],
        extras: [
            .aquamanTrident: "水行俠三叉戟",
            .batarang: "蝙蝠俠蝙蝠鏢",
            .batmanCape: "蝙蝠俠披風",
            .bow: "弓",
            .bowTie: "領結",
            .captainShield: "美國隊長盾牌",
            .coffee: "咖啡",
            .doomCape: "毀滅博士披風",
            .fairyWand: "仙子魔法棒",
            .flashEmblem: "閃電俠閃電",
            .flower: "花",
            .hawkeyeBow: "鷹眼弓",
            .headphones: "耳筒",
            .ironReactor: "鐵甲奇俠方舟反應爐",
            .lanternEmblem: "綠燈俠徽章",
            .lanternRing: "綠燈俠戒指",
            .magicLamp: "神燈",
            .balloon: "氣球",
            .iceCream: "雪糕",
            .candyCane: "拐杖糖",
            .lollipop: "棒棒糖",
            .giftBox: "禮物盒",
            .pizza: "薄餅",
            .stringLights: "燈飾",
            .cocoa: "熱朱古力",
            .snowball: "雪球",
            .sparkler: "仙女棒",
            .mjolnir: "雷神奇俠 / 雷神之鎚",
            .scarf: "頸巾",
            .strangeCape: "奇異博士斗篷",
            .strangeSpell: "奇異博士法術",
            .supermanCape: "超人披風",
            .supermanEmblem: "超人標誌",
            .thorCape: "雷神奇俠披風",
            .webShooter: "蜘蛛俠蛛網",
            .wolverineClaws: "狼人爪",
        ]
    ).with {
        $0.language = .zhHK
        $0.progressStyle = "任務進度"
        $0.progressStyleHint = "工作階段的任務清單在列上的顯示方式。"
        $0.progressRing = "圓環"
        $0.progressDots = "圓點"
        $0.progressBar = "進度條"
        $0.awayCard = "你離開期間"
        $0.awayCardHint = "從鎖定畫面或休息回來後，一張卡片會顯示工作階段做了甚麼。"
        $0.awayMinutes = "離開超過"
        $0.autoExpandOpeningHint = "關閉此選項時，工作階段只會顯示通知，包括「你離開期間」卡片。按一下通知才會打開動態島。"
        $0.contextUse = "顯示上下文用量"
        $0.contextUseHint = "每個工作階段上的小圓環顯示對話有多滿，在代理程式壓縮對話之前會先變成琥珀色，再變成紅色。"
        $0.contextLabel = "上下文"
        $0.contextFullFormat = "上下文已用 %d%%"
        $0.contextSoonFormat = "%@ 即將壓縮這段對話"
        $0.compactedAtFormat = "已於 %@ 壓縮"
        $0.teamTitle = "團隊"
        $0.teamTasksTitle = "任務"
        $0.teamWorking = "工作中"
        $0.teamIdle = "閒置"
        $0.teamWaiting = "需要你處理"
        $0.teamFailed = "失敗"
        $0.teamShutDown = "已關閉"
        $0.teamTasksFormat = "團隊 · %1$d/%2$d 個任務"
        $0.teamMembersOne = "團隊 · %d 名成員"
        $0.teamMembersFew = "團隊 · %d 名成員"
        $0.teamMembersMany = "團隊 · %d 名成員"
        $0.teamAsksFormat = "請求使用 %@"
        $0.teamFailedDetail = "因錯誤而停止"
        $0.teamShutDownDetail = "已離開團隊"
        $0.teamFree = "等待任務"
        $0.teamBusy = "忙碌"
        $0.teamAskerAfter = " 問"
        $0.teamWantsToRunFormat = "%1$@ 想執行 %2$@"
        $0.teamAnswerInLead = "請在負責人的終端機中回答。"
        $0.teamReplyLeadOnly = "要聯絡負責人內的成員，請回覆負責人。"
        $0.teamReplyToFormat = "回覆 %@…"
        $0.teamOpenPaneFormat = "打開 %@ 的窗格"
        $0.teamReplyFailed = "無法連接它的窗格"
        $0.teamUnowned = "暫時沒有人"
        $0.teamSend = "傳送"
        $0.hooksTeamEvents = "也會接收代理程式團隊事件：TeammateIdle、TaskCreated 和 TaskCompleted。Openbar 會讓每個事件通過。"
        $0.stop = "停止"
        $0.stopHold = "按住以停止這一輪"
        $0.stoppedByYou = "已由你停止"
        $0.compact = "壓縮"
        $0.compactInstructions = "摘要中要保留甚麼（可選）"
        $0.stopFailed = "無法連接。請在它的終端機中操作。"
        $0.stopInTerminal = "請在它的終端機中停止"
        $0.quietMenu = "靜音或隱藏"
        $0.quietMute = "靜音"
        $0.quietUnmute = "取消靜音"
        $0.quietHide = "隱藏"
        $0.quietUnhide = "重新顯示"
        $0.quietMuteFolder = "將此資料夾靜音"
        $0.quietUnmuteFolder = "取消此資料夾靜音"
        $0.quietHideFolder = "隱藏此資料夾"
        $0.quietUnhideFolder = "停止隱藏此資料夾"
        $0.quietMuted = "已靜音"
        $0.quietMutedByFolder = "已隨資料夾靜音"
        $0.quietHidden = "已隱藏"
        $0.quietShowHidden = "顯示"
        $0.quietHideAgain = "再次隱藏"
        $0.quietHiddenCountFormat = "已隱藏 %d 個"
        $0.noticeFromFormat = "來自 %@ 的通知"
        $0.questionFromFormat = "來自 %@ 的問題"
        $0.noticeNow = "現在"
        $0.noticeDismiss = "關閉"
        $0.noticeYes = "是"
        $0.noticeNo = "否"
        $0.noticeLeftFormat = "剩餘 %@"
        $0.cliTitle = "命令列工具"
        $0.cliCaption = "腳本和代理程式可以透過 openbar notify、openbar ask 和 openbar mcp 在這裡發出通知及提出問題。"
        $0.cliInstall = "安裝"
        $0.cliUninstall = "解除安裝"
        $0.cliNotInstalled = "未安裝"
        $0.cliInstalledFormat = "已安裝於 %@"
        $0.cliOccupiedFormat = "%@ 已有其他項目"
        $0.cliCancelled = "已取消"
        $0.cliFailedFormat = "無法完成：%@"
        $0.cliMissing = "此版本的 Openbar 沒有命令列工具。"
        $0.cliDocs = "運作方式"
        $0.quietFolders = "已靜音和已隱藏的資料夾"
        $0.quietFoldersCaption = "資料夾包括其子資料夾和 git worktree。已靜音的工作階段會留在清單中，但沒有聲音、動態島或提醒。已隱藏的工作階段會從清單中移除，其權限請求會交由終端機處理。"
        $0.quietFoldersEmpty = "尚未有資料夾。在工作階段的選單中使用「將此資料夾靜音」，或在下方加入。"
        $0.quietAddFolder = "加入資料夾…"
        $0.quietRemove = "移除資料夾"
        $0.quietHours = "安靜時段"
        $0.quietHoursCaption = "沒有聲音，動態島也不會自動打開。工作階段仍會在清單中更新，提醒會延後。"
        $0.quietFrom = "由"
        $0.quietTo = "至"
        $0.quietDays = "星期"
        $0.quietAsksThrough = "放行權限請求"
        $0.quietAsksThroughCaption = "等待你回應的代理程式仍會打開動態島。已完成的回合和問題則保持安靜。"
        $0.quietFocus = "專注模式開啟時也適用"
        $0.quietFocusCaption = "使用與提醒相同的偵測方式。沒有輔助使用權限時，只會依照時間表。"
        $0.detachedAttach = "連接"
        $0.detachedMark = "已分離"
        $0.detachedHelpFormat = "沒有終端機顯示這個 %@ 工作階段。「連接」會在新視窗中打開它。"
        $0.attachFailed = "無法打開終端機"
        $0.inMultiplexerFormat = "在 %@ 窗格中"
        $0.awayWaiting = "正在等你"
        $0.awayError = "因錯誤而停止"
        $0.awayLimited = "已達額度上限"
        $0.awayFinished = "已完成"
        $0.awayWorking = "仍在工作"
        $0.awayClose = "關閉"
        $0.minutesFormat = "%d 分鐘"
        $0.hoursMinutesFormat = "%1$d 小時 %2$d 分"
        $0.awayFilesFormat = "已變更 %d 個檔案"
        $0.handoff = "交接"
        $0.handoffWholeSession = "整個工作階段"
        $0.handoffNothingChecked = "未做任何檢查"
        $0.handoffTurnChanges = "這一輪的變更"
        $0.handoffBack = "返回"
        $0.handoffOpenTask = "一項未完成的任務"
        $0.handoffPassed = "通過"
        $0.handoffFailed = "失敗"
        $0.handoffUnknown = "已執行，結果不明"
        $0.handoffRunning = "執行中"
        $0.handoffFilesOne = "%d 個檔案"
        $0.handoffFilesFew = "%d 個檔案"
        $0.handoffFilesMany = "%d 個檔案"
        $0.handoffOpenFormat = "%d 項待辦"
        $0.checkTests = "測試"
        $0.checkBuild = "建置"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "類型檢查"
        $0.checkFormat = "格式化"
        $0.handoffCheckFailedFormat = "%@ 失敗"
        $0.groupSessions = "工作階段分組"
        $0.groupNone = "單一清單"
        $0.groupByProject = "按項目"
        $0.groupByAgent = "按代理程式"
        $0.groupingSetting = "清單分組"
        $0.groupingSettingHint = "同一項目或同一代理程式的工作階段會歸在可收合的標題下。"
        $0.groupFolded = "已收合"
        $0.groupOpen = "已展開"
        $0.groupOpenHint = "顯示其工作階段。"
        $0.groupFoldHint = "隱藏其工作階段。"
        $0.groupCountFormat = "工作階段：%d"
        $0.groupWaitingFormat = "等你處理：%d"
        $0.remindersSetting = "提醒我"
        $0.remindersSettingHint = "工作階段在等待但沒有人回應時，動態島會再次打開該工作階段並播放其提示音。如果它的終端機分頁在最前面或螢幕已鎖定，則不會提醒。"
        $0.remindPermission = "未回應的權限請求"
        $0.remindQuestion = "未回應的問題"
        $0.remindFinished = "沒有人查看的已完成回合"
        $0.remindAfter = "多久後提醒"
        $0.remindEvery = "再次提醒"
        $0.remindOnce = "一次"
        $0.remindEveryFormat = "每 %d 分鐘"
        $0.remindDuringFocus = "專注模式期間也提醒"
        $0.remindDuringFocusHint = "在專注模式或請勿打擾開啟時也會提醒。否則提醒會等到它結束。"
        $0.reminderStill = "仍在等待"
        $0.reminderTitleFormat = "%d 個工作階段在等待"
        $0.placementSetting = "工作階段顯示位置"
        $0.placementSettingHint = "工作階段可顯示在動態島、其選單列圖示下的面板，或兩者都顯示。即使關閉動態島，選單列仍可使用。"
        $0.placementIsland = "動態島"
        $0.placementMenuBar = "選單列"
        $0.placementBoth = "兩者"
        $0.menuBarOpens = "有工作階段需要你時打開面板"
        $0.menuBarOpensHint = "只在你位於桌面或 Openbar 時打開，與動態島相同。否則圖示會閃動，請求會繼續等待。"
        $0.menuBarItemName = "Openbar 工作階段"
        $0.menuBarWaitingNone = "沒有需要你處理的事"
        $0.menuBarWaitingOne = "%d 個工作階段正在等你"
        $0.menuBarWaitingFew = "%d 個工作階段正在等你"
        $0.menuBarWaitingMany = "%d 個工作階段正在等你"
        $0.menuBarOpenSessions = "打開工作階段"
        $0.menuBarOpenAsk = "打開"
        $0.menuBarSettings = "工作階段設定…"
        $0.menuBarAsksAction = "顯示等待中的請求"
        $0.menuBarAnnouncementFormat = "%@ 需要你處理"
        $0.queueTitleFormat = "%d 個等待中"
        $0.allowAll = "全部允許"
        $0.allowAllHelp = "允許看來安全的請求。其餘的會留在這裡等你處理。"
        $0.batchApprovals = "最近的批次允許"
        $0.batchApprovalsHint = "佇列中經「全部允許」放行的每個請求，最新的排在最前，並附上完整指令或檔案路徑。你逐一允許的請求不會列出。最近 500 項會保留在這部 Mac 上。"
        $0.batchApprovalsEmpty = "尚未有請求經「全部允許」放行。"
        $0.batchApprovalsClear = "清除"
        $0.batchApprovalsCountFormat = "已允許 %d 個"
        $0.queueHeldBackFormat = "留給你：%d"
        $0.queueReview = "查看"
        $0.queueOpenHelp = "在其工作階段頁面上打開此請求"
        $0.riskUnassessed = "尚未檢查"
        $0.riskRule = "你的設定要求先詢問"
        $0.riskDeletes = "刪除檔案"
        $0.riskOutside = "在項目以外"
        $0.riskNetwork = "使用網絡"
        $0.riskSystem = "更改系統"
        $0.riskRunsCode = "執行自行建置的程式碼"
        $0.riskUnfamiliar = "不熟悉的工具"
        $0.autoMark = "自動"
        $0.autoMarkHelpCodex = "Codex 在這裡以關閉批准的方式執行。動態島會放行它的權限請求，但仍會把它的問題交給你。"
        $0.autoMarkHelpClaude = "Claude Code 在這裡以 bypass permissions 模式執行。動態島會放行它的權限請求，但仍會把它的問題交給你。"
        $0.letThroughTitle = "已放行"
        $0.letThroughAlways = "一律繼續"
        $0.moreLetThroughFormat = "另外 %d 個"
        $0.rulesTitle = "規則"
        $0.rulesCaption = "在顯示卡片之前，允許、詢問或拒絕任何代理程式的請求。拒絕優先於允許，串接或重新導向的命令永遠不會符合允許。規則只儲存在 Openbar 中，不會更改任何代理程式的設定。"
        $0.rulesEmpty = "尚未有規則。"
        $0.ruleNew = "新規則"
        $0.ruleAdd = "加入規則"
        $0.ruleRemove = "移除規則"
        $0.ruleFolder = "資料夾"
        $0.ruleAgents = "代理程式"
        $0.ruleAllProjects = "所有專案"
        $0.ruleAllAgents = "所有代理程式"
        $0.ruleOutside = "只限專案之外"
        $0.ruleRefused = "只可使用一般字詞：不可有 ; | & > < $、引號或括號。"
        $0.ruleActionLabel = "動作"
        $0.ruleWhat = "符合"
        $0.makeRule = "建立規則…"
        $0.byRuleTitle = "按規則"
        $0.ruleAllow = "允許"
        $0.ruleAsk = "詢問"
        $0.ruleDeny = "拒絕"
        $0.ruleCommand = "命令"
        $0.ruleEdit = "檔案編輯"
        $0.ruleTool = "工具"
        $0.rulePatternCommand = "開頭的字詞，例如 npm test"
        $0.rulePatternEdit = "檔案或資料夾，例如 src 或 *.env"
        $0.rulePatternTool = "工具名稱，例如 WebFetch"
        $0.allowedByRuleFormat = "按規則允許：%@"
        $0.deniedByRuleFormat = "按規則拒絕：%@"
        $0.continueAtFormat = "%@ 繼續"
        $0.continueTitle = "額度重設後繼續"
        $0.continueSwitch = "自動繼續"
        $0.continueInFormat = "%@ 後繼續"
        $0.continueSending = "正在繼續…"
        $0.continuedFormat = "已於 %@ 繼續。"
        $0.continuedLateFormat = "已於 %@ 延遲繼續：重設時電腦處於睡眠狀態。"
        $0.continueGaveUp = "剛繼續就再次達到額度，Openbar 已停止嘗試。"
        $0.continueFailed = "Openbar 無法在工作階段中輸入。"
        $0.continueAfterLimitSetting = "額度重設後繼續"
        $0.continueAfterLimitCaption = "工作階段因計劃額度停止時，Openbar 會在額度重設一分鐘後輸入回覆。"
        $0.continueAfterLimitOff = "關閉"
        $0.continueAfterLimitAsk = "每個工作階段詢問"
        $0.continueAfterLimitAlways = "一律"
        $0.continueAfterLimitText = "回覆"
        $0.continueAfterLimitTextCaption = "Openbar 在工作階段中輸入的內容。"
        $0.laterStartNow = "立即開始"
        $0.laterStartAt = "定時開始…"
        $0.laterToday = "今天"
        $0.laterTomorrow = "明天"
        $0.laterLimitReset = "在我的限額重設時"
        $0.laterHour = "時"
        $0.laterMinute = "分"
        $0.laterScheduleFormat = "在 %@ 開始"
        $0.laterCancel = "取消"
        $0.laterPast = "這個時間已經過了。"
        $0.laterFull = "Openbar 無法再安排更多工作階段。"
        $0.scheduledTitle = "已安排"
        $0.scheduledInFormat = "%@ 後"
        $0.scheduledAtResetFormat = "限額重設時，%@"
        $0.scheduledMissedFormat = "錯過了 %@"
        $0.scheduledMissedHelp = "當時 Openbar 已關閉或電腦處於睡眠狀態。"
        $0.scheduledFailedFormat = "未能開始：%@"
        $0.scheduledStarting = "正在開始…"
        $0.scheduledNoPrompt = "沒有第一則提示"
        $0.scheduledEdit = "編輯"
        $0.scheduledSkip = "略過"
        $0.scheduledSave = "儲存"
        $0.scheduledCountFormat = "已安排 %@ 個"
        $0.worktreeCopyFiles = "複製的檔案"
        $0.worktreeCopyFilesHelp = "此儲存庫的每個新 worktree 都會得到這些被忽略檔案的副本。"
        $0.worktreeCopyFilesNone = "像 .env 這類被忽略的檔案，不新增就不會進入 worktree。"
        $0.worktreeCopyFilesNoMatch = "沒有被忽略的檔案符合這些模式。"
        $0.worktreeCopyShared = "來自儲存庫中的 .worktreeinclude"
        $0.worktreeCopyAdd = "新增檔案或模式"
        $0.worktreeCopyRemoveFormat = "不再複製 %@"
        $0.worktreeCopyRefused = "請使用儲存庫內的路徑或模式。"
        $0.worktreeSetupCommand = "準備指令"
        $0.worktreeSetupCommandHelp = "在代理程式啟動前，於每個新 worktree 中執行。"
        $0.worktreeSetupFromFormat = "來自 %@ 的建議"
        $0.worktreeSetupClaudeHook = "這裡由 WorktreeCreate 掛鈎建立 Claude Code 的 worktree，因此這些設定不適用。"
        $0.worktreeSettingUpTitle = "正在準備"
        $0.worktreeSettingUpFormat = "正在準備：%@"
        $0.worktreeSetupFailedCodeFormat = "準備失敗，代碼 %@"
        $0.worktreeSetupFailed = "準備提前停止"
        $0.worktreeSetupNotRun = "無法啟動準備指令"
        $0.worktreeSetupInterrupted = "Openbar 在準備期間結束"
        $0.worktreeSetupCopyFailed = "部分檔案無法複製"
        $0.worktreeSetupStartAnyway = "仍要開始"
        $0.worktreeSetupTryAgain = "再試一次"
        $0.worktreeSetupCopiedFormat = "已複製：%@"
        $0.worktreeSetupMissedFormat = "未複製：%@"
        $0.worktreeSetupOutput = "準備輸出"
        $0.sendWhenDone = "完成後傳送"
        $0.queuedTitle = "完成後就會傳送"
        $0.queuedSending = "正在傳送…"
        $0.queuedRemove = "移除"
        $0.unsentTitle = "未傳送的提示"
        $0.unsentEnded = "工作階段在傳送前已結束。"
        $0.unsentFailed = "Openbar 未能傳送。"
        $0.unsentCopy = "複製"
        $0.unsentCopied = "已複製"
        $0.autoModeSetting = "讓自動模式的工作階段無需經過動態島"
        $0.autoModeSettingHint = "在代理程式免詢問模式中啟動的工作階段，永遠不會在動態島上等待：Claude Code 使用 bypass permissions，Codex 關閉批准（yolo），Grok CLI 處於 always-approve。其請求會立即執行，並列在其頁面上。問題仍會交給你。"
        $0.alwaysProceedSetting = "一律繼續"
        $0.alwaysProceedSettingHint = "動態島會在任何模式下直接允許你所選代理程式的所有權限請求，不會詢問。問題仍會交給你。"
        $0.alwaysProceedConfirmTitleFormat = "要對 %@ 一律繼續嗎？"
        $0.alwaysProceedConfirmMessageFormat = "動態島會允許 %@ 要求的每個指令和檔案變更，適用於所有工作階段和模式，而且不會先顯示給你。這包括刪除檔案和連接網絡。問題仍會交給你，而每個獲允許的請求都會列在工作階段的頁面上。"
        $0.alwaysProceedConfirm = "一律繼續"
        $0.cancel = "取消"
        $0.alwaysProceedOnWarning = "已開啟：此代理程式的請求會直接允許，不會詢問。"
        $0.waitingMinutesFormat = "已等待 %d 分鐘"
        $0.waitingHoursMinutesFormat = "已等待 %1$d 小時 %2$d 分"
        $0.diffNewFile = "新檔案"
        $0.diffDeletedFile = "刪除此檔案"
        $0.diffReplacesFile = "取代整個檔案"
        $0.diffNewCell = "新儲存格"
        $0.diffDeletedCell = "刪除此儲存格"
        $0.diffEveryMatch = "所有相符項目"
        $0.diffCellFormat = "儲存格 %@"
        $0.diffPlacesFormat = "%d 處"
        $0.diffMovesToFormat = "移至 %@"
        $0.diffMoreLinesOne = "… 另有 %d 行"
        $0.diffMoreLinesFew = "… 另有 %d 行"
        $0.diffMoreLinesMany = "… 另有 %d 行"
        $0.diffHiddenLinesOne = "%d 行未變更"
        $0.diffHiddenLinesFew = "%d 行未變更"
        $0.diffHiddenLinesMany = "%d 行未變更"
        $0.diffShowLine = "顯示該行"
        $0.diffShowAllOne = "顯示全部 %d 行"
        $0.diffShowAllFew = "顯示全部 %d 行"
        $0.diffShowAllMany = "顯示全部 %d 行"
        $0.diffShowBelowFormat = "向下多顯示 %d 行"
        $0.diffShowAboveFormat = "向上多顯示 %d 行"
        $0.diffCountsFormat = "新增 %1$d 行，刪除 %2$d 行"
        $0.diffAdded = "新增"
        $0.diffRemoved = "刪除"
        $0.diffUnchanged = "未變更"
        $0.diffLineFormat = "%1$@，第 %2$d 行"
        $0.answerInAgentFormat = "請在 %@ 中回答這個請求。"
        $0.onlyAgentAnswersFormat = "只有 %@ 能回答這個請求。"
        $0.originHelpCowork = "Claude Desktop 中的 Cowork 工作階段"
        $0.originHelpDesktop = "Claude Desktop Code 分頁中的工作階段"
        $0.claudeDesktopCodeTab = "Code 分頁工作階段"
        $0.claudeDesktopCodeTabHint = "來自 Claude Desktop Code 分頁的工作階段，會加上 Desktop 標籤。它們經 Claude Code 的 hook 傳入，因此可以在動態島中回應權限請求。"
        $0.claudeDesktopCowork = "讀取 Cowork 工作階段"
        $0.claudeDesktopCoworkHint = "讀取 Claude Desktop 為 Cowork 保存的工作階段檔案（不作任何更改），列出最近幾分鐘內活躍的工作階段。Cowork 只會在 Claude Desktop 中提問和接收回覆。"
        $0.replyInAgentFormat = "在 %@ 中回覆"
        $0.agentHooksOutdated = "需要更新"
        $0.tryAgain = "再試一次"
        $0.agentOff = "關閉"
        $0.agentTurningOff = "正在關閉…"
        $0.agentConnected = "已連接"
        $0.agentConnectedNotFound = "已連接，但未在這部 Mac 上找到"
        $0.agentUpdating = "正在更新…"
        $0.agentConnecting = "正在連接…"
        $0.opensInTerminalFormat = "%@ 會在終端機中打開，並帶上你的第一個提示。"
        $0.agentHooksUnreadable = "無法讀取其設定"
        $0.agentsTitle = "更多代理程式"
        $0.agentsHint = "這部 Mac 上安裝的每個代理程式都會各自連接：動態島會先備份，再把它的 hook 或插件加在你自己的旁邊。關閉某個代理程式時，只會移除動態島加入的內容。"
        $0.agentHintGemini = "hook 位於 ~/.gemini/settings.json，與你自己的 hook 並存。工作階段會顯示正在執行的內容，以及 Gemini CLI 何時在等你。在終端機接受按鍵的地方（Gemini CLI 0.66 或以上），「允許」、「永遠」和「拒絕」會按下其提示的對應按鍵；在其他地方則需在 Gemini CLI 中回答。回覆會輸入到它的終端機。"
        $0.agentHintCopilot = "動態島自己的 hook 檔案位於 ~/.copilot/hooks。工作階段會顯示正在執行的內容，以及 Copilot CLI 何時在等你。在終端機接受按鍵的地方（Copilot CLI 1.0.105 或以上），「允許」、「永遠」和「拒絕」會按下其提示的對應按鍵；在其他地方則需在 Copilot CLI 中回答。回覆會輸入到它的終端機。"
        $0.agentHintOpenCode = "動態島自己的插件位於 ~/.config/opencode/plugins。它會顯示每個工作階段在做甚麼，並讓你在動態島中允許或拒絕 OpenCode 的權限請求及傳送回覆。"
        $0.agentHintCursor = "hook 位於 ~/.cursor/hooks.json，與你自己的 hook 並存，適用於 Cursor 的代理程式和 cursor-agent。批准仍在 Cursor 中進行；「打開」會帶你前往。"
        $0.agentHintPi = "動態島自己的擴充功能位於 ~/.pi/agent/extensions。它會顯示每個工作階段在做甚麼，並從動態島傳送回覆；Pi 不會要求權限，而其他擴充功能打開的對話框需在 Pi 中回答。"
        $0.agentHintVibe = "hook 位於 ~/.vibe/hooks.toml，排在你自己的 hook 之後。工作階段會顯示正在執行的內容，以及 Mistral Vibe 何時在等你。用「新工作階段」啟動的工作階段，可透過 Vibe App 伺服器在這裡回答其批准和問題；你自行啟動的則需在終端機中回答，回覆也會輸入到那裡。"
        $0.agentHintDevin = "hook 位於 ~/.config/devin/config.json，與你自己的 hook 並存。工作階段會顯示正在執行的內容，以及 Devin CLI 何時在等你；你需在終端機中回答其權限提示，回覆也會輸入到那裡。"
        $0.agentHintGrok = "hook 位於動態島自己在 ~/.grok/hooks 中的檔案。工作階段會顯示正在執行的內容，以及 Grok CLI 何時在等你。在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中，「允許」和「拒絕」會在其提示按下 Return 或 Ctrl-C；在其他地方則需在 Grok CLI 中回答。它的問題需在那裡回答，回覆會輸入到它的終端機。"
        $0.agentHintZCode = "hook 位於 ~/.zcode/cli/config.json，與你自己的 hook 並存，適用於 zcode 和 ZCode App。工作階段會顯示正在執行的內容，以及 ZCode 何時在等你。「允許」、「拒絕」和它的問題可在這裡或 ZCode 中回答，以先回答者為準；回覆會輸入到 zcode 工作階段的終端機。"
        $0.agentHintQwen = "hook 位於 ~/.qwen/settings.json，與你自己的 hook 並存，適用於 qwen。工作階段會顯示正在執行的內容，以及 Qwen Code 何時在等你。「允許」和「拒絕」在動態島上回答，動態島會保留 Qwen Code 的請求直到你回答：如要改在 Qwen Code 中回答，請按「打開」。它的問題和計劃也可在動態島上回答，方法是向它的終端機輸入按鍵；回覆同樣會輸入到那裡。"
        $0.agentInEditorFormat = "%2$@ 中的 %1$@"
        $0.agentHintCline = "不會在 Cline 中加入任何東西：動態島會讀取 Cline 在 ~/.cline 中保存的工作階段，包括來自 VS Code（及基於它的編輯器）和 cline 的工作階段。在 CLI 中，「批准」、「拒絕」和它的問題可在動態島上回答，方法是向它的終端機輸入按鍵，或經由 Cline 的 hub；回覆也是一樣。擴充功能會在自己的面板中詢問，「打開」會帶你前往。"
        $0.agentHintKimi = "hook 位於 ~/.kimi-code/config.toml，與你自己的 hook 並存，適用於 kimi、kimi web 和 Kimi Code App。工作階段會顯示正在執行的內容，以及 Kimi Code 何時在等你。「允許」、「永遠」、「拒絕」、它的問題和計劃都可在動態島上回答：在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中會向它的終端機輸入按鍵，在 kimi web 和 App 中則經由 Kimi 自己的伺服器。回覆也是一樣。Kimi Code for VS Code 會在自己的面板中詢問，「打開」會帶你前往。"
        $0.agentHintGoose = "不會在 Goose 中加入任何東西：動態島會讀取 Goose 在 ~/.local/share/goose 中保存的工作階段，包括來自 goose session、goose run、其桌面 App 和編輯器中 goose acp 的工作階段。在 CLI 中，「允許」、「永遠」和「拒絕」可在動態島上回答，方法是向它的終端機輸入按鍵，回覆也是一樣。桌面 App 和編輯器會在自己的視窗中詢問，「打開」會帶你前往。"
        $0.agentHintOpenClaw = "動態島自己的插件位於 ~/.openclaw/extensions，並在 openclaw.json 中與你自己的設定並列啟用。來自 openclaw tui、Control UI 和你的聊天 App 的工作階段會顯示正在執行的內容，以及 OpenClaw 何時在等你。開啟 OpenClaw 的 exec approvals 後，它詢問的指令可在動態島上以「允許」、「永遠」和「拒絕」回答，回覆會直接傳入工作階段。"
        $0.agentHintAider = "不會在 Aider 中加入任何東西：動態島會透過程序找到 aider，並讀取它的聊天記錄和終端機。在 Terminal、iTerm2、tmux、WezTerm 或 kitty 中，動態島可以從畫面讀取問題，因此它的是非題可在動態島上回答，方法是向它的終端機輸入按鍵；在其他地方則需在 Aider 中回答。回覆同樣會輸入到那裡。"
        $0.agentHintAmp = "動態島自己的插件位於 ~/.config/amp/plugins，適用於 amp 及處理你 Amp 對話串的執行器。對話串會顯示正在執行的內容，以及 Amp 何時在等你。Amp 預設不會詢問任何事；你自己的規則或插件提出的詢問需在 Amp 中回答，「打開」會帶你前往。回覆會直接傳入對話串。"
        $0.agentHintDeepSeek = "動態島自己的插件位於 ~/.dsh，由 ~/.dsh/cordis.patch.yml 中與你自己設定並列的一行載入，適用於 dsh web、DeepSeek Harness App、dsh headless 和 dsh acp。工作階段會顯示正在執行的內容，以及 DeepSeek Harness 何時在等你。「允許」、「拒絕」和它的問題可在動態島或它自己的視窗中回答，以先回答者為準，回覆會直接傳入工作階段。插件有變更時，已在執行的 dsh 需重新啟動才會套用。"
        $0.agentHintCodeBuddy = "hook 位於 ~/.codebuddy/settings.json，與你自己的 hook 並存，適用於 codebuddy 和 CodeBuddy IDE。工作階段會顯示正在執行的內容，以及 CodeBuddy 何時在等你。「允許」和「拒絕」在動態島上回答，動態島會保留 CodeBuddy Code 的請求直到你回答：如要改在 CodeBuddy 中回答，請按「打開」。在 iTerm2、tmux、zellij、WezTerm、kitty 或 Alacritty 中，它的問題和計劃也可在動態島上透過按鍵回答；回覆會輸入到它的終端機。IDE 會在自己的視窗中詢問。"
        $0.agentHintCommandCode = "動態島自己的 mod 位於 ~/.commandcode/mods，適用於 cmd、cmd -p 和 cmd acp。工作階段會顯示正在執行的內容，以及 Command Code 何時在等你。「允許」、「拒絕」和它的問題在動態島上回答，動態島會保留 Command Code 的請求直到你回答：如要改在 Command Code 中回答，請按「打開」。計劃和 Command Code 的安全檢查需在 Command Code 中回答。回覆會直接傳入工作階段。已在執行的工作階段需重新啟動才會載入 mod。"
        $0.agentHintMiniMax = "hook 位於 ~/.minimax/hooks.json，與你自己的 hook 並存，適用於 mcode。工作階段會顯示正在執行的內容，以及 MiniMax 何時在等你。「允許」和「拒絕」可在動態島上回答幾秒，這是 MiniMax 等待 hook 的時間上限；之後 MiniMax 會在終端機中詢問，而在 iTerm2、tmux、zellij、WezTerm、kitty 或 Alacritty 中，動態島仍可透過按鍵回答。它的問題和計劃也以相同方式回答。回覆會輸入到它的終端機。"
        $0.agentHintMiMo = "動態島自己的插件位於 ~/.config/mimocode/plugins，適用於 mimo 和以 MiMo Code 為引擎的 Xiaomi MiMo App。工作階段會顯示正在執行的內容，以及 MiMo 何時在等你。「允許」、「拒絕」和它的問題可在動態島或 MiMo 中回答，以先回答者為準，回覆會直接傳入工作階段。MiMo 會在啟動時載入插件：按「安裝」後，請將已在執行的 mimo 或 Xiaomi MiMo 重新啟動一次。"
        $0.agentHintOhMyPi = "動態島自己的擴充功能位於 ~/.omp/agent/extensions，適用於 omp。工作階段會顯示正在執行的內容，以及 Oh My Pi 何時在等你。「允許」、「拒絕」、計劃和它的問題可在動態島或 Oh My Pi 中回答，以先回答者為準；動態島無法顯示的表單、安全檢查或受限資料夾需在 Oh My Pi 中回答。回覆會直接傳入工作階段。已在執行的工作階段需重新啟動才會載入擴充功能。"
        $0.agentHintQoder = "hook 位於 ~/.qoder/settings.json，與你自己的 hook 並存，適用於 qodercli 和 Qoder IDE。工作階段會顯示正在執行的內容，以及 Qoder 何時在等你。「允許」、「拒絕」、「永遠」、它的問題和計劃可在動態島或 Qoder 中回答，以先回答者為準，回覆會輸入到它的終端機。IDE 會在自己的視窗中詢問。如使用 Qoder CN 或 QoderWork，請在 Hooks 頁面加入 ~/.qoder-cn 或 ~/.qoderwork。"
        $0.agentHintKilo = "動態島自己的插件位於 ~/.config/kilo，適用於 kilo，以及內部執行 kilo 的 Kilo Desktop 和 VS Code、JetBrains 中的 Kilo Code。工作階段會顯示正在執行的內容，以及 Kilo 何時在等你。「允許」、「拒絕」、它的問題和計劃可在動態島或 Kilo 中回答，以先回答者為準，回覆會直接傳入工作階段。Kilo 會在啟動時載入插件：按「安裝」後，請將已在執行的 kilo、Kilo Desktop 或編輯器重新啟動一次。"
        $0.agentHintTrae = "hook 位於 ~/.trae/hooks.json，與你自己的 hook 並存，適用於 TRAE IDE、其 SOLO 模式和 Agent 視窗。在 Trae 中開啟 Settings › Hooks › Global 後，Trae 就會執行這些 hook。工作階段會顯示正在執行的內容，以及 Trae 何時在等你；它的批准和問題需在 Trae 中回答。如使用 TRAE CN，請在 Hooks 頁面加入 ~/.trae-cn。"
        $0.agentHintTraeCli = "hook 位於 ~/.trae/cli/hooks.json，與你自己的 hook 並存，適用於 traecli。TRAE CLI 會請你信任新的 hook 一次：選擇 Trust all 並繼續。工作階段會顯示正在執行的內容，以及 TRAE CLI 何時在等你。「允許」和「拒絕」在動態島上回答，動態島會保留 TRAE CLI 的請求直到你回答；打開工作階段後，它會在終端機中詢問。它的問題和計劃需在那裡回答，回覆也會輸入到那裡。"
        $0.agentHintKiro = "動態島自己的 hook 檔案位於 ~/.kiro/hooks，適用於 kiro-cli。工作階段會顯示正在執行的內容，以及 Kiro CLI 何時在等你。「允許」和「拒絕」在動態島上回答，動態島會保留 Kiro 的請求直到你回答；打開工作階段後，Kiro 會在終端機中詢問，而在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中，動態島仍可透過按鍵回答。回覆同樣會輸入到那裡。"
        $0.agentHintDroid = "hook 位於 ~/.factory，與你自己的 hook 並存，適用於 droid。工作階段會顯示正在執行的內容，以及 Factory Droid 何時在等你。在 Terminal、iTerm2、tmux、zellij、WezTerm 或 kitty 中，「允許」和「拒絕」、它的問題和規格都可在動態島上回答，方法是向它的終端機輸入按鍵；在其他地方則需在 Factory Droid 中回答。回覆同樣會輸入到那裡。"
        $0.agentHintHermes = "hook 位於 ~/.hermes/config.yaml，與你自己的 hook 並存，適用於 hermes、其終端機介面和 App。Hermes 會就每個新 hook 詢問你一次是否允許：在它的終端機回答 y，或執行一次 hermes --accept-hooks。在此之前，它的 App 和 gateway 會略過這些 hook。「允許」、「拒絕」和它的問題可在動態島上回答，適用於它的終端機介面、Ink 介面和 App。sudo 密碼仍需在 Hermes 中輸入。它在 Telegram、Discord 等平台回答的聊天不會列出。"
        $0.hermesOff = "開啟後，動態島的 hook 會加入 ~/.hermes/config.yaml，與你的 hook 並存。之後 Hermes 會在執行每個 hook 前，先在終端機中詢問一次。"
        $0.hermesWaitingFormat = "Hermes 尚未允許動態島的 %d 個 hook，因此會略過它們。當 hermes 在終端機中詢問時回答 y，或執行一次 hermes --accept-hooks。"
        $0.hermesApproved = "Hermes 會執行動態島的 hook。你可以在動態島上回答它的權限提示和問題。"
        $0.agentHintAntigravity = "hook 位於 ~/.gemini/config/hooks.json，與你自己的 hook 並存，適用於 Antigravity 的 App、IDE 和 agy。工作階段會顯示其代理程式正在執行的內容；批准仍在 Antigravity 中進行，「打開」會帶你前往。"
        $0.stepProject = "項目"
        $0.stepAgent = "代理程式"
        $0.stepOptions = "選項"
        $0.stepPrompt = "提示"
        $0.stepsLabel = "步驟"
        $0.stepLabelFormat = "第 %1$d 步，共 %2$d 步：%3$@"
        $0.previousStep = "上一步"
        $0.nextStep = "下一步"
        $0.rememberedProject = "按上次的設定開始。按一下前往提示。"
        $0.safeCommands = "安全指令"
        $0.safeCommandsHelp = "只在此工作階段中免詢問即可執行。其他操作仍會在這裡詢問。"
        $0.safeCountOne = "%d 個安全指令"
        $0.safeCountFew = "%d 個安全指令"
        $0.safeCountMany = "%d 個安全指令"
        $0.addCommand = "加入指令"
        $0.removeCommand = "移除"
        $0.commandRefused = "只限簡單指令：不可含引號、; | & > $ 或 *。"
        $0.replyWarpMultiplexer = "工作階段在 tmux 或 zellij 內執行時，回覆才能傳到 Warp"
        $0.unsureNotShownFormat = "無法確定此工作階段的 %@ 分頁在最前面，因此沒有輸入任何內容"
        $0.unsureSeveralFormat = "有多個 %@ 分頁看似屬於此工作階段，因此沒有輸入任何內容"
        $0.unsureTakenFormat = "此工作階段的 %@ 分頁中有其他程式在前景執行，因此沒有輸入任何內容"
        $0.replyJetBrainsBridge = "安裝 JetBrains 橋接即可回覆"
        $0.replyJetBrainsRestartFormat = "重新啟動 %@ 即可回覆"
        $0.bridgeSettings = "設定"
        $0.jetbrainsTitle = "JetBrains 橋接"
        $0.jetbrainsNone = "找不到 JetBrains IDE"
        $0.jetbrainsHint = "「打開」可在任何 JetBrains IDE 中找到工作階段的項目視窗。安裝橋接插件後，還會選取終端機分頁，回覆也會輸入到其中。IDE 會在重新啟動時載入插件。"
        $0.installPlugin = "安裝插件"
        $0.updatePlugin = "更新插件"
        $0.removeBridge = "移除"
        $0.jetbrainsRestartFormat = "重新啟動 %@ 以載入"
        $0.jetbrainsRestartRemovedFormat = "重新啟動 %@ 以卸載"
        $0.jetbrainsMissing = "此版本的 Openbar 沒有 JetBrains 橋接。"
        $0.recentShow = "最近的工作階段"
        $0.recentBack = "執行中的工作階段"
        $0.recentSearch = "搜尋"
        $0.recentResume = "繼續"
        $0.recentBackground = "在背景繼續"
        $0.recentFork = "分叉"
        $0.recentFolder = "打開資料夾"
        $0.recentCopy = "拷貝繼續指令"
        $0.recentCopied = "已拷貝"
        $0.recentHide = "隱藏"
        $0.recentHidden = "已隱藏"
        $0.recentUndo = "復原"
        $0.recentClear = "清除最近項目"
        $0.recentClearConfirmFormat = "清除 %d 個"
        $0.recentEmptyTitle = "沒有最近的工作階段"
        $0.recentEmptyDetail = "工作階段結束後會在這裡顯示。"
        $0.recentNoMatches = "沒有相符項目"
        $0.recentFinished = "已完成"
        $0.recentStopped = "已停止"
        $0.recentLimit = "已達額度上限"
        $0.recentLimitResetsFormat = "額度重設：%@"
        $0.recentWorktreeGone = "Worktree 已移除"
        $0.recentRecreate = "重新建立"
        $0.recentMainFolder = "主資料夾"
        $0.recentFolderGone = "資料夾已不存在"
        $0.recentFailed = "未能完成"
        $0.recentMore = "更多"
        $0.recentAskPlaceholder = "接下來要做甚麼？"
        $0.recentSetting = "最近的工作階段"
        $0.recentSettingHelp = "已結束、可隨時繼續的工作階段。隱藏或清除工作階段絕不會影響代理程式自己的檔案。"
        $0.recentDays = "保留"
        $0.recentDaysOne = "%d 天"
        $0.recentDaysFew = "%d 天"
        $0.recentDaysMany = "%d 天"
        $0.running = "執行中"
        $0.runningStop = "停止"
        $0.runningStopHold = "按住以停止它及其啟動的程序"
        $0.runningStopFailed = "無法停止。按住以重試。"
        $0.runningOpenPortFormat = "在瀏覽器中開啟 %@"
        $0.runningCountFormat = "%d 個執行中"
        $0.endedMark = "已結束"
        $0.endedReply = "其代理已結束；它留下仍在執行的內容見下方。"
        $0.runningGuess = "不在其代理之下：依工作階段的資料夾與開始時間比對。請在其執行處停止它。"
        $0.asksYou = "有問題要問你"
        $0.shortSummary = "簡短摘要"
        $0.shortSummaryCaption = "每個結束的回合用一句話說明：做了甚麼，以及工作階段需要你做甚麼。"
        $0.shortSummaryFound = "有的時候顯示"
        $0.shortSummaryAsk = "請代理撰寫"
        $0.shortSummaryAskCaption = "每則提示詞還會請代理在回覆結尾為 Openbar 寫一行。這會消耗少量 token，這一行亦會顯示在終端機內。"
        $0.shortSummaryPreviewsFormat = "請先開啟「%@」。"
    }
}
