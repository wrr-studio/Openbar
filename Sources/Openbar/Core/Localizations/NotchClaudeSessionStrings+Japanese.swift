// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let ja = NotchClaudeSessionStrings(
        title: "セッション",
        summary: "実行中の Claude Code と Codex のセッションと、それぞれがあなたに求めていること。",
        settingsDescription: "Claude Code と Codex がこの Mac で実行中の各セッションについて保存している状態を読み取ります。プロンプトと返信は、プレビューをオンにしない限り読み取られず、Mac の外に出ることもありません。",
        emptyTitle: "実行中のセッションはありません",
        emptyDetail: "ターミナルまたはエディタで Claude Code か Codex を起動すると、ここに表示されます。",
        generating: "作業中",
        runningTool: "実行中",
        waitingPermission: "許可が必要",
        waitingInput: "あなたの対応待ち",
        finished: "完了",
        idle: "待機中",
        limited: "上限に到達",
        resumesFormat: "%@ に再開",
        limitsSetting: "プランの上限を表示",
        limitsSettingHint: "Claude、Codex、Grok の上限が近づくと一覧の上部に表示し、上限で止まったセッションがいつ再開するかを示します。「AIエージェント」セクションがオフでも、アイランドはこのために上限を読み取り続けます。",
        allow: "許可",
        alwaysAllow: "常に許可",
        alwaysOn: "常に許可：オン",
        alwaysOnHelp: "⌘T。この Codex タスクのリクエストを、届くたびにすべて許可します。タスクが終わるとオフになります。",
        alwaysOffHelp: "この Codex タスクのリクエストをすべて許可しています。クリックするとオフになります。",
        cancelAlways: "キャンセル",
        cancelAlwaysHelp: "このタスクのリクエストの自動許可をやめます。",
        deny: "拒否",
        plan: "承認待ちのプラン",
        approvePlan: "承認",
        keepPlanning: "計画を続ける",
        planAuto: "自動モード",
        planAutoHelp: "プランを承認して自動モードに切り替えます。Claude の操作は、あなたに確認する代わりにレビュー用のモデルがチェックします。",
        planAcceptEdits: "編集を許可",
        planAcceptEditsHelp: "プランを承認し、Claude が確認なしでファイルを編集できるようにします。",
        planBypass: "バイパス",
        planBypassHelp: "プランを承認して bypass permissions に切り替え、Claude が何も確認しないようにします。",
        planManual: "手動",
        planManualHelp: "プランを承認し、編集のたびに Claude が確認するようにします。",
        answerInTerminal: "この質問にはターミナルで答えてください。",
        question: "Claude からの質問",
        questionCodex: "Codex からの質問",
        pickAny: "当てはまるものをすべて選んでください",
        ownAnswer: "または自分で回答を入力…",
        sendAnswer: "回答",
        skip: "スキップ",
        questionHint: "回答は Claude に直接届きます。Return で入力した内容を送信し、⌘N で質問をスキップします。",
        questionHintCodex: "回答は Codex に直接届きます。Return で入力した内容を送信し、⌘N で質問をスキップします。",
        open: "開く",
        enlarge: "拡大",
        leftRunningFormat: "%d 件が実行中のまま",
        showDetails: "詳細を表示",
        hideDetails: "詳細を隠す",
        rename: "名前を変更",
        renamePlaceholder: "このセッションの名前",
        conversation: "会話",
        noMessages: "まだ会話はありません。",
        answer: "要約",
        showAllFormat: "%d 件をすべて表示",
        showLess: "表示を減らす",
        shrink: "縮小",
        smallerText: "文字を小さく",
        largerText: "文字を大きく",
        sendShortcut: "⌘↩ で送信",
        pasteImages: "⌘V またはドロップで画像を追加",
        removeImage: "画像を削除",
        imageFormat: "画像 %d",
        imageUnavailable: "画像を表示できません",
        send: "送信",
        replyPlaceholder: "Claude に返信…",
        replyPlaceholderCodex: "Codex に返信…",
        replyUnavailable: "このセッションにはまだ返信できません",
        replyUnavailableFormat: "%@ ではまだ返信を利用できません",
        replyKittyRemote: "返信するには kitty.conf でリモートコントロールをオンにしてください",
        openInFormat: "%@ で開く",
        replyWhileWaiting: "先にプロンプトに答えてください",
        replyWhileDialog: "先にターミナルのダイアログを閉じてください",
        tasksFormat: "%2$d 件中 %1$d 件のタスク",
        subagents: "サブエージェント",
        moreSubagentsFormat: "ほか %d 件",
        recentTools: "最近",
        lastReply: "最後の返信",
        previewsOff: "設定でプレビューをオンにすると、Claude が書いた内容を確認できます。",
        previewsOffCodex: "設定でプレビューをオンにすると、Codex が書いた内容を確認できます。",
        permissionNotice: "許可が必要",
        inputNotice: "あなたを待っています",
        finishedNotice: "完了",
        finishedAfterFormat: "%@ で完了",
        liveActivity: "カメラの横にセッションを表示",
        autoExpand: "セッションに対応が必要なときにアイランドを開く",
        autoExpandHint: "すでに開いているページは置き換えません。",
        waitingSound: "セッションが待っているときに音を鳴らす",
        waitingSoundHint: "セッションが許可を求めたとき、質問したとき、プランの承認を待っているときに短い音を鳴らします。ターンが終わっただけのとき、アイランドにそのセッションがすでに表示されているとき、そのセッションのターミナルタブが前面にあるときは鳴りません。",
        waitingSoundChoice: "サウンド",
        playSound: "再生",
        contentPreview: "プレビューを表示",
        contentPreviewHint: "タイトル、コマンド、ファイル名、会話を表示します。これらはメモリ内にだけ保持され、オフにすると消去されます。",
        hooksTitle: "Claude Code のフック",
        hooksHint: "フックを使うと、アイランドで実行中のツールを表示し、許可の確認や Claude の質問に答えられます。フックは下の各 Claude アカウントの settings.json に、先にバックアップを取ってから、あなたのフックと並べて追加されます。アプリが動いていないときは、Claude Code はいつもどおりターミナルで確認します。",
        hooksInstalled: "インストール済み",
        hooksMissing: "未インストール",
        installHooks: "フックをインストール",
        removeHooks: "フックを削除",
        hooksFailedFormat: "設定を変更できませんでした：%@",
        shortcutsHint: "⌘Y で許可、⌘N で拒否。ほかのアプリが前面にあっても使えます。",
        shortcutsHintAlways: "⌘Y で許可、⌘T で常に許可、⌘N で拒否。ほかのアプリが前面にあっても使えます。",
        shortcutsHintPlanFormat: "⌘Y で「%@」を選んで承認、⌘N で計画を続けます。ほかのアプリが前面にあっても使えます。",
        commandCut: "長すぎてここには表示できません。許可する前にコマンド全体を開いてください。",
        commandControls: "見えない文字が含まれています。許可する前にコマンド全体を開いて確認してください。",
        commandIncomplete: "エージェントがコマンド全体を送らなかったため、ここでは許可できません。拒否するか、エージェント側で答えてください。",
        commandTooLarge: "大きすぎてここでは開けないため、ここでは許可できません。拒否するか、エージェント側で答えてください。",
        commandOpen: "コマンド全体です。見えない文字は ⟦U+XXXX⟧ と表示されます。",
        showCommand: "すべて表示",
        hideCommand: "隠す",
        openingCommand: "開いています…",
        commandOpenFailed: "コマンドを開けませんでした。「許可」はオフのままです。",
        shortcutsHintInspect: "⌘N で拒否。コマンド全体を開くと、ボタンから許可できます。",
        shortcutsHintDenyOnly: "⌘N で拒否。ほかのアプリが前面にあっても使えます。",
        sendFailed: "そのターミナルに接続できませんでした",
        sendWhileWaiting: "現在プロンプトの入力待ちです。先にそれに答えてください。",
        sendTypedAsked: "先に何かを尋ね始めました。入力した文はプロンプトにあり、まだ送信されていません。",
        sendTypedNotSent: "入力した文はプロンプトにありますが、Return を押せませんでした。",
        bridgeTitle: "エディタ拡張機能",
        bridgeHint: "VS Code、Cursor、Windsurf、Antigravity のターミナルで動くセッションへの返信は、このアプリに含まれる小さな拡張機能を通じて送られます。拡張機能がターミナルを表示したり入力したりするのは、あなたが求めたときだけです。",
        codexHint: "インストールは不要です。アイランドは Codex が起動中に動かすアプリサーバーと通信するため、承認と返信はターミナルを経由せず Codex 本体に届きます。",
        codexConnected: "接続済み",
        codexNotRunning: "Codex の起動時に開始",
        codexNotFound: "この Mac に見つかりません",
        installBridge: "拡張機能をインストール",
        updateBridge: "拡張機能をアップデート",
        settingsUnreadable: "settings.json を読み取れないため、変更しませんでした",
        settingsBusy: "Claude Code が settings.json を変更し続けていました",
        settingsNoBackup: "settings.json のコピーを保存できなかったため、変更しませんでした",
        bridgeMissing: "アプリに拡張機能が含まれていません",
        editorMissingFormat: "%@ はインストールされていません",
        bridgePackageFailed: "拡張機能をパッケージ化できませんでした",
        bridgeRefusedFormat: "%@ が拡張機能を拒否しました",
        bridgeNoEditors: "この Mac に VS Code、Cursor、Windsurf、Antigravity が見つかりません",
        openFailed: "そのウインドウが見つかりませんでした",
        backgroundMark: "バックグラウンド",
        backgroundHelp: "ターミナルなしでバックグラウンドで実行しています。「開く」でターミナルに接続します。",
        backgroundStopped: "停止済み",
        backgroundFailed: "失敗",
        backgroundNeedsReply: "返信待ち",
        logs: "ログ",
        logsTitle: "最近の出力",
        logsEmpty: "まだ出力はありません",
        logsGone: "停止したセッションは出力を保持しません。開くと再開します。",
        stopSession: "停止",
        stopConfirm: "このセッションを停止しますか？会話は保持され、「開く」で再開できます。",
        removeSession: "削除",
        removeConfirm: "このセッションを完全に削除しますか？Claude Code がセッションを削除し、安全な場合は worktree も削除します。",
        keepSession: "残す",
        replyEnded: "続けるにはこのセッションを開いてください",
        commandFailed: "Claude Code はその操作を実行できませんでした",
        newSession: "新しいセッション",
        chooseFolder: "フォルダ",
        browseFolder: "参照…",
        noRecentFolders: "最近のプロジェクトはまだありません",
        firstPrompt: "最初のプロンプト（任意）",
        firstPromptRequired: "最初のプロンプト",
        runInBackground: "バックグラウンド",
        runInTerminal: "ターミナル",
        backgroundOffHelp: "Claude Code の Agent View がオフのため、セッションはターミナルでしか開始できません。",
        startSession: "開始",
        folderNotTrusted: "Claude Code はまだこのフォルダを信頼していません。一度ターミナルで起動して許可してください。",
        ownWorktree: "専用の worktree",
        ownWorktreeHelp: "セッションを専用の git worktree で実行し、同じプロジェクトのセッション同士がファイルを変更し合わないようにします。",
        worktreeNamePlaceholder: "worktree の名前",
        worktreeNotRepo: "git リポジトリではないため、セッションはこのフォルダで実行されます。",
        worktreeFromHead: "コミットしていない変更はここに残ります。worktree は最後のコミットから始まります。",
        worktreeFailed: "worktree を作成できませんでした",
        worktreeMark: "worktree",
        openWorktree: "フォルダを開く",
        copyBranch: "ブランチをコピー",
        branchCopied: "コピーしました",
        removeWorktree: "worktree を削除",
        removeWorktreeConfirm: "この worktree を削除しますか？ブランチは、そのコミットとともに残ります。",
        worktreeUnsaved: "この worktree には保存されていない変更があります。それでも削除しますか？",
        removeAnyway: "それでも削除",
        agentPicker: "エージェント",
        modelPicker: "モデル",
        defaultModel: "デフォルト",
        effortPicker: "推論レベル",
        defaultEffort: "デフォルト",
        backgroundNeedsPrompt: "バックグラウンドでは、セッションに最初のプロンプトが必要です。",
        codexNotStarted: "Codex のバックグラウンドサーバーが起動しませんでした。「ターミナル」を試してください。",
        codexFailed: "Codex はセッションを開始できませんでした",
        background: "バックグラウンドで実行中",
        buddies: "セッションごとのバディ",
        buddiesHint: "各セッションとサブエージェントに専用のバディが付き、服装はランダムに決まります。Claude Code には Clawd、Codex には小さなロボットが付きます。セッションのページでバディをクリックすると服装を変えられます。",
        wardrobe: "ワードローブ",
        dressUp: "服装を変更",
        dressUpFormat: "%@ の服装を変更",
        surpriseMe: "おまかせ",
        ownOutfit: "元の服装に戻す",
        goToSession: "セッションへ移動",
        shellTitle: "シェル",
        hatTitle: "帽子",
        eyewearTitle: "メガネとマスク",
        extrasTitle: "小物",
        nothing: "なし",
        shells: [
            .amber: "アンバー",
            .clay: "クレイ",
            .coral: "コーラル",
            .iris: "アイリス",
            .midnight: "ミッドナイト",
            .mint: "ミント",
            .moss: "モス",
            .orchid: "オーキッド",
            .rose: "ローズ",
            .sky: "スカイ",
            .teal: "ティール",
        ],
        hats: [
            .beanie: "ニット帽",
            .beret: "ベレー帽",
            .bowEars: "リボン付きネズミの耳",
            .cap: "キャップ",
            .chef: "コック帽",
            .crown: "王冠",
            .doomHood: "ドクター・ドゥームのフード",
            .lokiHorns: "ロキの角",
            .mouseEars: "ネズミの耳",
            .party: "パーティーハット",
            .propeller: "プロペラキャップ",
            .sorcererHat: "魔法使いの帽子",
            .santaHat: "サンタ帽",
            .pirateHat: "海賊帽",
            .cowboyHat: "カウボーイハット",
            .graduationCap: "角帽",
            .halo: "天使の輪",
            .bunnyEars: "うさ耳",
            .elfHat: "エルフの帽子",
            .antlers: "トナカイの角",
            .earmuffs: "イヤーマフ",
            .treeHat: "クリスマスツリー",
            .snowPile: "積もった雪",
            .thorHelmet: "ソーのヘルメット",
            .topHat: "シルクハット",
            .wonderTiara: "ワンダーウーマンのティアラ",
        ],
        eyewears: [
            .anaglyph: "3Dメガネ",
            .batmanMask: "バットマンのマスク",
            .blackPantherMask: "ブラックパンサーのマスク",
            .captainMask: "キャプテン・アメリカのマスク",
            .daredevilMask: "デアデビルのマスク",
            .deadpoolMask: "デッドプールのマスク",
            .doomMask: "ドクター・ドゥームのマスク",
            .flashMask: "フラッシュのマスク",
            .glasses: "メガネ",
            .greenLanternMask: "グリーン・ランタンのマスク",
            .ironManMask: "アイアンマンのマスク",
            .monocle: "モノクル",
            .robinMask: "ロビンのマスク",
            .heartGlasses: "ハートメガネ",
            .catEyeGlasses: "キャットアイメガネ",
            .pixelShades: "ドットサングラス",
            .skiGoggles: "スキーゴーグル",
            .eyePatch: "眼帯",
            .redNose: "赤い鼻",
            .whiteBeard: "白いひげ",
            .round: "丸メガネ",
            .shades: "サングラス",
            .spiderManMask: "スパイダーマンのマスク",
            .starLordMask: "スター・ロードのマスク",
            .venomMask: "ヴェノムのマスク",
            .wolverineMask: "ウルヴァリンのマスク",
        ],
        extras: [
            .aquamanTrident: "アクアマンのトライデント",
            .batarang: "バットマンのバットラング",
            .batmanCape: "バットマンのマント",
            .bow: "弓",
            .bowTie: "蝶ネクタイ",
            .captainShield: "キャプテン・アメリカの盾",
            .coffee: "コーヒー",
            .doomCape: "ドクター・ドゥームのマント",
            .fairyWand: "妖精の杖",
            .flashEmblem: "フラッシュの稲妻",
            .flower: "花",
            .hawkeyeBow: "ホークアイの弓",
            .headphones: "ヘッドホン",
            .ironReactor: "アイアンマンのアーク・リアクター",
            .lanternEmblem: "グリーン・ランタンのエンブレム",
            .lanternRing: "グリーン・ランタンの指輪",
            .magicLamp: "魔法のランプ",
            .balloon: "風船",
            .iceCream: "アイスクリーム",
            .candyCane: "キャンディケーン",
            .lollipop: "ペロペロキャンディ",
            .giftBox: "プレゼント",
            .pizza: "ピザ",
            .stringLights: "イルミネーション",
            .cocoa: "ココア",
            .snowball: "雪玉",
            .sparkler: "手持ち花火",
            .mjolnir: "ソー / ミョルニル",
            .scarf: "マフラー",
            .strangeCape: "ドクター・ストレンジのマント",
            .strangeSpell: "ドクター・ストレンジの呪文",
            .supermanCape: "スーパーマンのマント",
            .supermanEmblem: "スーパーマンのエンブレム",
            .thorCape: "ソーのマント",
            .webShooter: "スパイダーマンのウェブ",
            .wolverineClaws: "ウルヴァリンの爪",
        ]
    ).with {
        $0.language = .ja
        $0.progressStyle = "タスクの進捗"
        $0.progressStyleHint = "セッションの行にタスクリストをどう表示するかを選びます。"
        $0.progressRing = "リング"
        $0.progressDots = "ドット"
        $0.progressBar = "バー"
        $0.awayCard = "離席中の出来事"
        $0.awayCardHint = "ロック画面や休憩から戻ると、セッションが何をしたかを1枚のカードで表示します。"
        $0.awayMinutes = "休憩とみなす時間"
        $0.autoExpandOpeningHint = "オフにすると、セッションは「離席中の出来事」カードも含めて通知だけを表示します。アイランドはクリックしたときに開きます。"
        $0.contextUse = "コンテキスト使用量を表示"
        $0.contextUseHint = "各セッションの小さなリングで会話がどれだけ埋まっているかを示します。エージェントが圧縮する前に、黄色、続いて赤に変わります。"
        $0.contextLabel = "コンテキスト"
        $0.contextFullFormat = "コンテキスト使用量 %d%%"
        $0.contextSoonFormat = "%@ はまもなくこの会話を圧縮します"
        $0.compactedAtFormat = "%@ に圧縮"
        $0.teamTitle = "チーム"
        $0.teamTasksTitle = "タスク"
        $0.teamWorking = "作業中"
        $0.teamIdle = "待機中"
        $0.teamWaiting = "あなたの対応待ち"
        $0.teamFailed = "失敗"
        $0.teamShutDown = "終了"
        $0.teamTasksFormat = "チーム · %2$d 件中 %1$d 件のタスク"
        $0.teamMembersOne = "チーム · メンバー %d 人"
        $0.teamMembersFew = "チーム · メンバー %d 人"
        $0.teamMembersMany = "チーム · メンバー %d 人"
        $0.teamAsksFormat = "%@ の使用を求めています"
        $0.teamFailedDetail = "エラーで停止しました"
        $0.teamShutDownDetail = "チームを離れました"
        $0.teamFree = "タスク待ち"
        $0.teamBusy = "取り込み中"
        $0.teamAskerAfter = " が尋ねています"
        $0.teamWantsToRunFormat = "%1$@ が %2$@ を実行しようとしています"
        $0.teamAnswerInLead = "リーダーのターミナルで答えてください。"
        $0.teamReplyLeadOnly = "リーダー内のメンバーに伝えるには、リーダーに返信してください。"
        $0.teamReplyToFormat = "%@ に返信…"
        $0.teamOpenPaneFormat = "%@ のペインを開く"
        $0.teamReplyFailed = "ペインに届きませんでした"
        $0.teamUnowned = "まだ担当者なし"
        $0.teamSend = "送信"
        $0.hooksTeamEvents = "エージェントチームのイベントも受け取ります：TeammateIdle、TaskCreated、TaskCompleted。Openbar はどれも止めずに通します。"
        $0.stop = "停止"
        $0.stopHold = "長押しでこのターンを停止"
        $0.stoppedByYou = "あなたが停止しました"
        $0.compact = "圧縮"
        $0.compactInstructions = "要約に残す内容（任意）"
        $0.stopFailed = "届きませんでした。そのターミナルで操作してください。"
        $0.stopInTerminal = "そのターミナルで停止してください"
        $0.quietMenu = "ミュートまたは非表示"
        $0.quietMute = "ミュート"
        $0.quietUnmute = "ミュート解除"
        $0.quietHide = "非表示"
        $0.quietUnhide = "再表示"
        $0.quietMuteFolder = "このフォルダをミュート"
        $0.quietUnmuteFolder = "このフォルダのミュートを解除"
        $0.quietHideFolder = "このフォルダを非表示"
        $0.quietUnhideFolder = "このフォルダの非表示を解除"
        $0.quietMuted = "ミュート中"
        $0.quietMutedByFolder = "フォルダごとミュート中"
        $0.quietHidden = "非表示"
        $0.quietShowHidden = "表示"
        $0.quietHideAgain = "再び非表示"
        $0.quietHiddenCountFormat = "%d 件が非表示"
        $0.noticeFromFormat = "%@ からのお知らせ"
        $0.questionFromFormat = "%@ からの質問"
        $0.noticeNow = "今"
        $0.noticeDismiss = "閉じる"
        $0.noticeYes = "はい"
        $0.noticeNo = "いいえ"
        $0.noticeLeftFormat = "残り %@"
        $0.cliTitle = "コマンドラインツール"
        $0.cliCaption = "スクリプトやエージェントは、openbar notify、openbar ask、openbar mcp を使って、ここにお知らせを表示したり質問したりできます。"
        $0.cliInstall = "インストール"
        $0.cliUninstall = "アンインストール"
        $0.cliNotInstalled = "未インストール"
        $0.cliInstalledFormat = "%@ にインストール済み"
        $0.cliOccupiedFormat = "%@ にはすでに別のものがあります"
        $0.cliCancelled = "キャンセルしました"
        $0.cliFailedFormat = "実行できませんでした：%@"
        $0.cliMissing = "このコピーの Openbar にはコマンドラインツールが含まれていません。"
        $0.cliDocs = "しくみ"
        $0.quietFolders = "ミュート／非表示のフォルダ"
        $0.quietFoldersCaption = "フォルダはサブフォルダと git worktree も対象です。ミュートしたセッションは、音・アイランド・リマインダーなしで一覧に残ります。非表示にしたセッションは一覧から消え、許可の確認はターミナルに送られます。"
        $0.quietFoldersEmpty = "まだフォルダはありません。セッションのメニューの「このフォルダをミュート」を使うか、下で追加してください。"
        $0.quietAddFolder = "フォルダを追加…"
        $0.quietRemove = "フォルダを削除"
        $0.quietHours = "静かな時間帯"
        $0.quietHoursCaption = "音は鳴らず、アイランドも自動では開きません。セッションは一覧で更新され続け、リマインダーは待機します。"
        $0.quietFrom = "開始"
        $0.quietTo = "終了"
        $0.quietDays = "曜日"
        $0.quietAsksThrough = "許可の確認は通す"
        $0.quietAsksThroughCaption = "あなたの対応待ちで止まっているエージェントは、引き続きアイランドを開きます。完了したターンや質問は静かなままです。"
        $0.quietFocus = "集中モードがオンのときも"
        $0.quietFocusCaption = "リマインダーと同じ検出方法を使います。アクセシビリティが許可されていない場合は、スケジュールだけが使われます。"
        $0.detachedAttach = "アタッチ"
        $0.detachedMark = "デタッチ中"
        $0.detachedHelpFormat = "この %@ セッションを表示しているターミナルはありません。「アタッチ」で新しいウインドウに開きます。"
        $0.attachFailed = "ターミナルを開けませんでした"
        $0.inMultiplexerFormat = "%@ のペイン内"
        $0.awayWaiting = "あなたを待っています"
        $0.awayError = "エラーで停止"
        $0.awayLimited = "上限に到達"
        $0.awayFinished = "完了"
        $0.awayWorking = "まだ作業中"
        $0.awayClose = "閉じる"
        $0.minutesFormat = "%d分"
        $0.hoursMinutesFormat = "%1$d時間%2$d分"
        $0.awayFilesFormat = "%d 個のファイルを変更"
        $0.handoff = "引き継ぎ"
        $0.handoffWholeSession = "セッション全体"
        $0.handoffNothingChecked = "チェックなし"
        $0.handoffTurnChanges = "このターンの変更"
        $0.handoffBack = "戻る"
        $0.handoffOpenTask = "未完了のタスク"
        $0.handoffPassed = "成功"
        $0.handoffFailed = "失敗"
        $0.handoffUnknown = "実行済み、結果不明"
        $0.handoffRunning = "実行中"
        $0.handoffFilesOne = "%d 個のファイル"
        $0.handoffFilesFew = "%d 個のファイル"
        $0.handoffFilesMany = "%d 個のファイル"
        $0.handoffOpenFormat = "残り %d 件"
        $0.checkTests = "テスト"
        $0.checkBuild = "ビルド"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "型チェック"
        $0.checkFormat = "フォーマット"
        $0.handoffCheckFailedFormat = "%@ に失敗"
        $0.groupSessions = "セッションをグループ化"
        $0.groupNone = "1つのリスト"
        $0.groupByProject = "プロジェクト別"
        $0.groupByAgent = "エージェント別"
        $0.groupingSetting = "リストをグループ化"
        $0.groupingSettingHint = "同じプロジェクトや同じエージェントのセッションを、折りたためる見出しの下にまとめます。"
        $0.groupFolded = "折りたたみ中"
        $0.groupOpen = "展開中"
        $0.groupOpenHint = "セッションを表示します。"
        $0.groupFoldHint = "セッションを隠します。"
        $0.groupCountFormat = "セッション：%d"
        $0.groupWaitingFormat = "あなたの対応待ち：%d"
        $0.remindersSetting = "リマインド"
        $0.remindersSettingHint = "セッションが待機中で誰も反応しないとき、アイランドがそのセッションを再び開いてサウンドを鳴らします。そのセッションのターミナルタブが前面にあるときや、画面がロックされているときは除きます。"
        $0.remindPermission = "未回答の許可"
        $0.remindQuestion = "未回答の質問"
        $0.remindFinished = "誰も見ていない完了ターン"
        $0.remindAfter = "リマインドまでの時間"
        $0.remindEvery = "再リマインド"
        $0.remindOnce = "1回のみ"
        $0.remindEveryFormat = "%d分ごと"
        $0.remindDuringFocus = "集中モード中も"
        $0.remindDuringFocusHint = "集中モードやおやすみモードがオンのあいだもリマインドします。オフの場合、リマインダーは終了するまで待機します。"
        $0.reminderStill = "まだ待機中"
        $0.reminderTitleFormat = "%d 件のセッションが待機中"
        $0.placementSetting = "セッションの表示先"
        $0.placementSettingHint = "セッションは、アイランド、専用のメニューバーアイコンの下のパネル、またはその両方に表示されます。メニューバーはアイランドをオフにしていても使えます。"
        $0.placementIsland = "アイランド"
        $0.placementMenuBar = "メニューバー"
        $0.placementBoth = "両方"
        $0.menuBarOpens = "セッションに対応が必要なときにパネルを開く"
        $0.menuBarOpensHint = "アイランドと同じく、デスクトップか Openbar を表示しているときだけ開きます。それ以外のときはアイコンが点滅し、リクエストは待機します。"
        $0.menuBarItemName = "Openbar セッション"
        $0.menuBarWaitingNone = "対応待ちのものはありません"
        $0.menuBarWaitingOne = "%d 件のセッションがあなたを待っています"
        $0.menuBarWaitingFew = "%d 件のセッションがあなたを待っています"
        $0.menuBarWaitingMany = "%d 件のセッションがあなたを待っています"
        $0.menuBarOpenSessions = "セッションを開く"
        $0.menuBarOpenAsk = "開く"
        $0.menuBarSettings = "セッションの設定…"
        $0.menuBarAsksAction = "待機中のリクエストを表示"
        $0.menuBarAnnouncementFormat = "%@ が対応を求めています"
        $0.queueTitleFormat = "%d 件が待機中"
        $0.allowAll = "すべて許可"
        $0.allowAllHelp = "安全そうなリクエストを許可します。それ以外はここに残ります。"
        $0.batchApprovals = "最近の一括許可"
        $0.batchApprovalsHint = "キューで「すべて許可」が通したリクエストを、新しい順に、コマンド全体またはファイルパスとともに表示します。1件ずつ許可したリクエストは表示されません。直近の500件がこの Mac に保存されます。"
        $0.batchApprovalsEmpty = "「すべて許可」で通したものはまだありません。"
        $0.batchApprovalsClear = "消去"
        $0.batchApprovalsCountFormat = "%d 件を許可"
        $0.queueHeldBackFormat = "残り：%d"
        $0.queueReview = "確認"
        $0.queueOpenHelp = "このリクエストをセッションのページで開く"
        $0.riskUnassessed = "未確認"
        $0.riskRule = "設定で確認が必要"
        $0.riskDeletes = "ファイルを削除"
        $0.riskOutside = "プロジェクト外"
        $0.riskNetwork = "ネットワークを使用"
        $0.riskSystem = "システムを変更"
        $0.riskRunsCode = "生成したコードを実行"
        $0.riskUnfamiliar = "不明なツール"
        $0.autoMark = "自動"
        $0.autoMarkHelpCodex = "このセッションの Codex は承認オフで動いています。アイランドは許可リクエストをそのまま通し、質問はこれまでどおり表示します。"
        $0.autoMarkHelpClaude = "このセッションの Claude Code は bypass permissions で動いています。アイランドは許可リクエストをそのまま通し、質問はこれまでどおり表示します。"
        $0.letThroughTitle = "許可済み"
        $0.letThroughAlways = "常に続行"
        $0.moreLetThroughFormat = "ほか %d 件"
        $0.rulesTitle = "ルール"
        $0.rulesCaption = "カードを表示する前に、エージェントの要求を許可・確認・拒否します。拒否は許可より優先され、連結やリダイレクトを含むコマンドは許可に一致しません。ルールは Openbar 内に保存され、エージェントの設定は変更しません。"
        $0.rulesEmpty = "ルールはまだありません。"
        $0.ruleNew = "新しいルール"
        $0.ruleAdd = "ルールを追加"
        $0.ruleRemove = "ルールを削除"
        $0.ruleFolder = "フォルダ"
        $0.ruleAgents = "エージェント"
        $0.ruleAllProjects = "すべてのプロジェクト"
        $0.ruleAllAgents = "すべてのエージェント"
        $0.ruleOutside = "プロジェクト外のみ"
        $0.ruleRefused = "単純な語のみ: ; | & > < $、引用符、括弧は使えません。"
        $0.ruleActionLabel = "動作"
        $0.ruleWhat = "対象"
        $0.makeRule = "ルールを作成…"
        $0.byRuleTitle = "ルールによる"
        $0.ruleAllow = "許可"
        $0.ruleAsk = "確認"
        $0.ruleDeny = "拒否"
        $0.ruleCommand = "コマンド"
        $0.ruleEdit = "ファイル編集"
        $0.ruleTool = "ツール"
        $0.rulePatternCommand = "先頭の語 (例: npm test)"
        $0.rulePatternEdit = "ファイルまたはフォルダ (例: src、*.env)"
        $0.rulePatternTool = "ツール名 (例: WebFetch)"
        $0.allowedByRuleFormat = "ルールで許可: %@"
        $0.deniedByRuleFormat = "ルールで拒否: %@"
        $0.continueAtFormat = "%@ に続行"
        $0.continueTitle = "制限の後に続行"
        $0.continueSwitch = "自動で続行"
        $0.continueInFormat = "あと %@ で続行"
        $0.continueSending = "続行しています…"
        $0.continuedFormat = "%@ に続行しました。"
        $0.continuedLateFormat = "%@ に遅れて続行しました。リセット時にコンピュータがスリープしていました。"
        $0.continueGaveUp = "すぐにまた制限に達したため、Openbar は再試行を止めました。"
        $0.continueFailed = "Openbar はセッションに入力できませんでした。"
        $0.continueAfterLimitSetting = "制限のリセット後に続行"
        $0.continueAfterLimitCaption = "プランの制限でセッションが止まると、リセットの 1 分後に Openbar が返信を入力します。"
        $0.continueAfterLimitOff = "オフ"
        $0.continueAfterLimitAsk = "セッションごとに確認"
        $0.continueAfterLimitAlways = "常に"
        $0.continueAfterLimitText = "返信"
        $0.continueAfterLimitTextCaption = "Openbar がセッションに入力する内容。"
        $0.laterStartNow = "今すぐ開始"
        $0.laterStartAt = "時刻を指定…"
        $0.laterToday = "今日"
        $0.laterTomorrow = "明日"
        $0.laterLimitReset = "制限のリセット時"
        $0.laterHour = "時"
        $0.laterMinute = "分"
        $0.laterScheduleFormat = "%@ に開始"
        $0.laterCancel = "キャンセル"
        $0.laterPast = "その時刻はすでに過ぎています。"
        $0.laterFull = "これ以上セッションを予約できません。"
        $0.scheduledTitle = "予約済み"
        $0.scheduledInFormat = "あと %@"
        $0.scheduledAtResetFormat = "制限のリセット時、%@"
        $0.scheduledMissedFormat = "%@ に開始できませんでした"
        $0.scheduledMissedHelp = "その時刻に Openbar が閉じていたか、コンピュータがスリープしていました。"
        $0.scheduledFailedFormat = "開始できませんでした: %@"
        $0.scheduledStarting = "開始しています…"
        $0.scheduledNoPrompt = "最初のプロンプトなし"
        $0.scheduledEdit = "編集"
        $0.scheduledSkip = "スキップ"
        $0.scheduledSave = "保存"
        $0.scheduledCountFormat = "%@ 件の予約"
        $0.worktreeCopyFiles = "コピーするファイル"
        $0.worktreeCopyFilesHelp = "このリポジトリの新しい worktree には、これらの無視ファイルのコピーが入ります。"
        $0.worktreeCopyFilesNone = ".env などの無視ファイルは、追加しない限り worktree に入りません。"
        $0.worktreeCopyFilesNoMatch = "これらのパターンに一致する無視ファイルはありません。"
        $0.worktreeCopyShared = "リポジトリの .worktreeinclude から"
        $0.worktreeCopyAdd = "ファイルまたはパターンを追加"
        $0.worktreeCopyRemoveFormat = "%@ のコピーをやめる"
        $0.worktreeCopyRefused = "リポジトリ内のパスまたはパターンを入力してください。"
        $0.worktreeSetupCommand = "セットアップコマンド"
        $0.worktreeSetupCommandHelp = "エージェントの開始前に、新しい worktree ごとに実行されます。"
        $0.worktreeSetupFromFormat = "%@ からの提案"
        $0.worktreeSetupClaudeHook = "ここでは WorktreeCreate フックが Claude Code の worktree を作るため、この設定は使われません。"
        $0.worktreeSettingUpTitle = "セットアップ中"
        $0.worktreeSettingUpFormat = "セットアップ中: %@"
        $0.worktreeSetupFailedCodeFormat = "セットアップがコード %@ で失敗しました"
        $0.worktreeSetupFailed = "セットアップが途中で止まりました"
        $0.worktreeSetupNotRun = "セットアップコマンドを開始できませんでした"
        $0.worktreeSetupInterrupted = "セットアップ中に Openbar が終了しました"
        $0.worktreeSetupCopyFailed = "一部のファイルをコピーできませんでした"
        $0.worktreeSetupStartAnyway = "このまま開始"
        $0.worktreeSetupTryAgain = "再試行"
        $0.worktreeSetupCopiedFormat = "コピー済み: %@"
        $0.worktreeSetupMissedFormat = "コピーできず: %@"
        $0.worktreeSetupOutput = "セットアップの出力"
        $0.sendWhenDone = "終わったら送信"
        $0.queuedTitle = "終わると送信されます"
        $0.queuedSending = "送信しています…"
        $0.queuedRemove = "削除"
        $0.unsentTitle = "未送信のプロンプト"
        $0.unsentEnded = "送信前にセッションが終了しました。"
        $0.unsentFailed = "Openbar から送信できませんでした。"
        $0.unsentCopy = "コピー"
        $0.unsentCopied = "コピーしました"
        $0.autoModeSetting = "自動モードのセッションはアイランドを待たずに実行"
        $0.autoModeSettingHint = "エージェントの確認なしモードで開始したセッションは、アイランドで待機しません。bypass permissions の Claude Code、承認オフ（yolo）の Codex、always-approve の Grok CLI が対象です。リクエストはすぐに実行され、セッションのページに一覧表示されます。質問はこれまでどおり届きます。"
        $0.alwaysProceedSetting = "常に続行"
        $0.alwaysProceedSettingHint = "アイランドは、選んだエージェントの許可リクエストを、モードに関係なく確認せずにすべて許可します。質問はこれまでどおり届きます。"
        $0.alwaysProceedConfirmTitleFormat = "%@ に「常に続行」を適用しますか？"
        $0.alwaysProceedConfirmMessageFormat = "アイランドは、%@ が求めるすべてのコマンドとファイル変更を、すべてのセッションとモードで、事前に表示せずに許可します。ファイルの削除やネットワークへのアクセスも含まれます。質問はこれまでどおり届き、許可した各リクエストはセッションのページに一覧表示されます。"
        $0.alwaysProceedConfirm = "常に続行"
        $0.cancel = "キャンセル"
        $0.alwaysProceedOnWarning = "オン：このエージェントのリクエストは確認なしで許可されます。"
        $0.waitingMinutesFormat = "%d分待機中"
        $0.waitingHoursMinutesFormat = "%1$d時間%2$d分待機中"
        $0.diffNewFile = "新しいファイル"
        $0.diffDeletedFile = "ファイルを削除"
        $0.diffReplacesFile = "ファイル全体を置き換え"
        $0.diffNewCell = "新しいセル"
        $0.diffDeletedCell = "セルを削除"
        $0.diffEveryMatch = "すべての一致"
        $0.diffCellFormat = "セル %@"
        $0.diffPlacesFormat = "%d か所"
        $0.diffMovesToFormat = "%@ へ移動"
        $0.diffMoreLinesOne = "… ほか %d 行"
        $0.diffMoreLinesFew = "… ほか %d 行"
        $0.diffMoreLinesMany = "… ほか %d 行"
        $0.diffHiddenLinesOne = "変更のない %d 行"
        $0.diffHiddenLinesFew = "変更のない %d 行"
        $0.diffHiddenLinesMany = "変更のない %d 行"
        $0.diffShowLine = "その行を表示"
        $0.diffShowAllOne = "%d 行をすべて表示"
        $0.diffShowAllFew = "%d 行をすべて表示"
        $0.diffShowAllMany = "%d 行をすべて表示"
        $0.diffShowBelowFormat = "下にさらに %d 行表示"
        $0.diffShowAboveFormat = "上にさらに %d 行表示"
        $0.diffCountsFormat = "%1$d 行追加、%2$d 行削除"
        $0.diffAdded = "追加"
        $0.diffRemoved = "削除"
        $0.diffUnchanged = "変更なし"
        $0.diffLineFormat = "%1$@、%2$d 行目"
        $0.answerInAgentFormat = "これは %@ で答えてください。"
        $0.onlyAgentAnswersFormat = "これには %@ でしか答えられません。"
        $0.originHelpCowork = "Claude Desktop の Cowork セッション"
        $0.originHelpDesktop = "Claude Desktop の Code タブのセッション"
        $0.claudeDesktopCodeTab = "Code タブのセッション"
        $0.claudeDesktopCodeTabHint = "Claude Desktop の Code タブのセッションを Desktop ラベル付きで表示します。Claude Code のフック経由で届くので、許可の確認にアイランドで答えられます。"
        $0.claudeDesktopCowork = "Cowork のセッションを読み取る"
        $0.claudeDesktopCoworkHint = "Claude Desktop が Cowork 用に保存するセッションファイルを変更せずに読み取り、直近数分間に動いたセッションを表示します。Cowork の確認と返信は Claude Desktop でのみ行えます。"
        $0.replyInAgentFormat = "%@ で返信"
        $0.agentHooksOutdated = "アップデートが必要です"
        $0.tryAgain = "再試行"
        $0.agentOff = "オフ"
        $0.agentTurningOff = "オフにしています…"
        $0.agentConnected = "接続済み"
        $0.agentConnectedNotFound = "接続済み、この Mac には見つかりません"
        $0.agentUpdating = "更新中…"
        $0.agentConnecting = "接続中…"
        $0.opensInTerminalFormat = "%@ は最初のプロンプトとともにターミナルで開きます。"
        $0.agentHooksUnreadable = "設定を読み取れませんでした"
        $0.agentsTitle = "その他のエージェント"
        $0.agentsHint = "この Mac にインストールされた各エージェントは、それぞれ個別に接続されます。アイランドはバックアップを取ったうえで、あなたの設定と並べてフックまたはプラグインを追加します。エージェントをオフにすると、アイランドが追加したものだけが取り除かれます。"
        $0.agentHintGemini = "~/.gemini/settings.json に、あなたのフックと並べてフックを追加します。実行中の処理と、Gemini CLI が対応を待っていることがセッションに表示されます。ターミナルが受け付ける場合、「許可」「常に許可」「拒否」はプロンプトのキーを押して答えます（Gemini CLI 0.66 以降）。それ以外では Gemini CLI で答えます。返信はそのターミナルに入力されます。"
        $0.agentHintCopilot = "アイランド専用のフックファイルを ~/.copilot/hooks に置きます。実行中の処理と、Copilot CLI が対応を待っていることがセッションに表示されます。ターミナルが受け付ける場合、「許可」「常に許可」「拒否」はプロンプトのキーを押して答えます（Copilot CLI 1.0.105 以降）。それ以外では Copilot CLI で答えます。返信はそのターミナルに入力されます。"
        $0.agentHintOpenCode = "アイランド専用のプラグインを ~/.config/opencode/plugins に置きます。各セッションの動作を表示し、OpenCode の許可リクエストへの許可・拒否や返信の送信をアイランドから行えます。"
        $0.agentHintCursor = "Cursor のエージェントと cursor-agent 用に、~/.cursor/hooks.json にあなたのフックと並べてフックを追加します。承認は Cursor で行います。「開く」で Cursor に移動します。"
        $0.agentHintPi = "アイランド専用の拡張機能を ~/.pi/agent/extensions に置きます。各セッションの動作を表示し、アイランドから返信を送ります。Pi は許可を求めません。ほかの拡張機能が開くダイアログには Pi で答えます。"
        $0.agentHintVibe = "~/.vibe/hooks.toml に、あなたのフックの後ろにフックを追加します。実行中の処理と、Mistral Vibe が対応を待っていることがセッションに表示されます。「新しいセッション」で開始したセッションは、Vibe のアプリサーバーを通じて、承認と質問にここで答えられます。自分で開始したセッションにはターミナルで答え、返信もそこに入力されます。"
        $0.agentHintDevin = "~/.config/devin/config.json に、あなたのフックと並べてフックを追加します。実行中の処理と、Devin CLI が対応を待っていることがセッションに表示されます。許可の確認にはターミナルで答え、返信もそこに入力されます。"
        $0.agentHintGrok = "アイランド専用のファイルにフックを入れて ~/.grok/hooks に置きます。実行中の処理と、Grok CLI が対応を待っていることがセッションに表示されます。Terminal、iTerm2、tmux、zellij、WezTerm、kitty では、「許可」と「拒否」はプロンプトで Return または Ctrl-C を押します。それ以外では Grok CLI で答えます。質問にはそこで答え、返信はそのターミナルに入力されます。"
        $0.agentHintZCode = "zcode と ZCode アプリ用に、~/.zcode/cli/config.json にあなたのフックと並べてフックを追加します。実行中の処理と、ZCode が対応を待っていることがセッションに表示されます。「許可」「拒否」と質問には、ここでも ZCode でも答えられ、先に答えた方が使われます。返信は zcode セッションのターミナルに入力されます。"
        $0.agentHintQwen = "qwen 用に、~/.qwen/settings.json にあなたのフックと並べてフックを追加します。実行中の処理と、Qwen Code が対応を待っていることがセッションに表示されます。「許可」と「拒否」にはアイランドで答えます。答えるまで、Qwen Code のリクエストはアイランドで保留されます。Qwen Code で答えたい場合は「開く」を押してください。質問とプランにもアイランドで答えられ、そのターミナルにキーが入力されます。返信もそこに入力されます。"
        $0.agentInEditorFormat = "%2$@ の %1$@"
        $0.agentHintCline = "Cline には何も追加しません。アイランドは、VS Code（およびそれをベースにしたエディタ）と cline から、Cline が ~/.cline に保存するセッションを読み取ります。CLI では、「承認」「拒否」と質問に、ターミナルへのキー入力か Cline のハブを通じてアイランドで答えます。返信も同じ方法で送られます。拡張機能は自身のパネルで確認を求めます。「開く」でそこに移動します。"
        $0.agentHintKimi = "kimi、kimi web、Kimi Code アプリ用に、~/.kimi-code/config.toml にあなたのフックと並べてフックを追加します。実行中の処理と、Kimi Code が対応を待っていることがセッションに表示されます。「許可」「常に許可」「拒否」、質問、プランにはアイランドで答えます。Terminal、iTerm2、tmux、zellij、WezTerm、kitty ではターミナルへのキー入力で、kimi web とアプリでは Kimi 自身のサーバーを通じて応答します。返信も同じ方法で送られます。Kimi Code for VS Code は自身のパネルで確認を求めます。「開く」でそこに移動します。"
        $0.agentHintGoose = "Goose には何も追加しません。アイランドは、goose session、goose run、デスクトップアプリ、エディタの goose acp から、Goose が ~/.local/share/goose に保存するセッションを読み取ります。CLI では、「許可」「常に許可」「拒否」にターミナルへのキー入力でアイランドから答え、返信も同じ方法で送られます。デスクトップアプリとエディタは自身のウインドウで確認を求めます。「開く」でそこに移動します。"
        $0.agentHintOpenClaw = "アイランド専用のプラグインを ~/.openclaw/extensions に置き、openclaw.json であなたの設定と並べてオンにします。openclaw tui、Control UI、チャットアプリからのセッションに、実行中の処理と、OpenClaw が対応を待っていることが表示されます。exec approvals をオンにすると、OpenClaw が確認するコマンドについて「許可」「常に許可」「拒否」にアイランドで答えられます。返信はセッションに直接届きます。"
        $0.agentHintAider = "Aider には何も追加しません。アイランドはプロセスから aider を見つけ、チャット履歴とターミナルを読み取ります。Terminal、iTerm2、tmux、WezTerm、kitty ではアイランドが画面から質問を読み取れるので、yes/no の質問にターミナルへのキー入力でアイランドから答えられます。それ以外では Aider で答えます。返信もそこに入力されます。"
        $0.agentHintAmp = "amp と、Amp のスレッドを処理するランナー用に、アイランド専用のプラグインを ~/.config/amp/plugins に置きます。実行中の処理と、Amp が対応を待っていることがスレッドに表示されます。Amp はデフォルトでは何も確認しません。あなたのルールやプラグインによる確認には Amp で答えます。「開く」でそこに移動します。返信はスレッドに直接届きます。"
        $0.agentHintDeepSeek = "dsh web、DeepSeek Harness アプリ、dsh headless、dsh acp 用に、アイランド専用のプラグインを ~/.dsh に置き、~/.dsh/cordis.patch.yml にあなたの設定と並べて追加した1行で読み込みます。実行中の処理と、DeepSeek Harness が対応を待っていることがセッションに表示されます。「許可」「拒否」と質問には、アイランドでもそのウインドウでも答えられ、先に答えた方が使われます。返信はセッションに直接届きます。プラグインの変更は、実行中の dsh が再起動したときに反映されます。"
        $0.agentHintCodeBuddy = "codebuddy と CodeBuddy IDE 用に、~/.codebuddy/settings.json にあなたのフックと並べてフックを追加します。実行中の処理と、CodeBuddy が対応を待っていることがセッションに表示されます。「許可」と「拒否」にはアイランドで答えます。答えるまで、CodeBuddy Code のリクエストはアイランドで保留されます。CodeBuddy で答えたい場合は「開く」を押してください。質問とプランにもアイランドで答えられ、iTerm2、tmux、zellij、WezTerm、kitty、Alacritty ではキー入力で応答します。返信はそのターミナルに入力されます。IDE は自身のウインドウで確認を求めます。"
        $0.agentHintCommandCode = "cmd、cmd -p、cmd acp 用に、アイランド専用の mod を ~/.commandcode/mods に置きます。実行中の処理と、Command Code が対応を待っていることがセッションに表示されます。「許可」「拒否」と質問にはアイランドで答えます。答えるまで、Command Code のリクエストはアイランドで保留されます。Command Code で答えたい場合は「開く」を押してください。プランと Command Code の安全チェックには Command Code で答えます。返信はセッションに直接届きます。実行中のセッションは、再起動したときに mod を読み込みます。"
        $0.agentHintMiniMax = "mcode 用に、~/.minimax/hooks.json にあなたのフックと並べてフックを追加します。実行中の処理と、MiniMax が対応を待っていることがセッションに表示されます。「許可」と「拒否」にアイランドで答えられるのは、MiniMax がフックを待つ数秒間だけです。その後は MiniMax がターミナルで確認しますが、iTerm2、tmux、zellij、WezTerm、kitty、Alacritty ではアイランドからキー入力で答えられます。質問とプランにも同じ方法で答えます。返信はそのターミナルに入力されます。"
        $0.agentHintMiMo = "mimo と、MiMo Code をエンジンとする Xiaomi MiMo アプリ用に、アイランド専用のプラグインを ~/.config/mimocode/plugins に置きます。実行中の処理と、MiMo が対応を待っていることがセッションに表示されます。「許可」「拒否」と質問には、アイランドでも MiMo でも答えられ、先に答えた方が使われます。返信はセッションに直接届きます。MiMo は起動時にプラグインを読み込むため、「インストール」の後、実行中の mimo または Xiaomi MiMo を一度再起動してください。"
        $0.agentHintOhMyPi = "omp 用に、アイランド専用の拡張機能を ~/.omp/agent/extensions に置きます。実行中の処理と、Oh My Pi が対応を待っていることがセッションに表示されます。「許可」「拒否」、プラン、質問には、アイランドでも Oh My Pi でも答えられ、先に答えた方が使われます。アイランドで表示できないフォーム、安全チェック、制限されたフォルダには Oh My Pi で答えます。返信はセッションに直接届きます。実行中のセッションは、再起動したときに拡張機能を読み込みます。"
        $0.agentHintQoder = "qodercli と Qoder IDE 用に、~/.qoder/settings.json にあなたのフックと並べてフックを追加します。実行中の処理と、Qoder が対応を待っていることがセッションに表示されます。「許可」「拒否」「常に許可」、質問、プランには、アイランドでも Qoder でも答えられ、先に答えた方が使われます。返信はそのターミナルに入力されます。IDE は自身のウインドウで確認を求めます。Qoder CN や QoderWork を使う場合は、フックのページで ~/.qoder-cn または ~/.qoderwork を追加してください。"
        $0.agentHintKilo = "kilo と、内部で kilo を実行する Kilo Desktop、VS Code と JetBrains の Kilo Code 用に、アイランド専用のプラグインを ~/.config/kilo に置きます。実行中の処理と、Kilo が対応を待っていることがセッションに表示されます。「許可」「拒否」、質問、プランには、アイランドでも Kilo でも答えられ、先に答えた方が使われます。返信はセッションに直接届きます。Kilo は起動時にプラグインを読み込むため、「インストール」の後、実行中の kilo、Kilo Desktop またはエディタを一度再起動してください。"
        $0.agentHintTrae = "TRAE IDE、その SOLO モード、Agent ウインドウ用に、~/.trae/hooks.json にあなたのフックと並べてフックを追加します。Trae で Settings › Hooks › Global をオンにすると、Trae がフックを実行します。実行中の処理と、Trae が対応を待っていることがセッションに表示されます。承認と質問には Trae で答えます。TRAE CN を使う場合は、フックのページで ~/.trae-cn を追加してください。"
        $0.agentHintTraeCli = "traecli 用に、~/.trae/cli/hooks.json にあなたのフックと並べてフックを追加します。TRAE CLI は新しいフックを信頼するか一度だけ確認するので、Trust all を選んで続行してください。実行中の処理と、TRAE CLI が対応を待っていることがセッションに表示されます。「許可」と「拒否」にはアイランドで答えます。答えるまで、TRAE CLI のリクエストはアイランドで保留されます。セッションを開くと、TRAE CLI はそのターミナルで確認を求めます。質問とプランにはそこで答え、返信もそこに入力されます。"
        $0.agentHintKiro = "kiro-cli 用に、アイランド専用のフックファイルを ~/.kiro/hooks に置きます。実行中の処理と、Kiro CLI が対応を待っていることがセッションに表示されます。「許可」と「拒否」にはアイランドで答えます。答えるまで、Kiro のリクエストはアイランドで保留されます。セッションを開くと Kiro はそのターミナルで確認を求めますが、Terminal、iTerm2、tmux、zellij、WezTerm、kitty ではアイランドからキー入力で答えることもできます。返信もそこに入力されます。"
        $0.agentHintDroid = "droid 用に、~/.factory にあなたのフックと並べてフックを追加します。実行中の処理と、Factory Droid が対応を待っていることがセッションに表示されます。Terminal、iTerm2、tmux、zellij、WezTerm、kitty では、「許可」「拒否」、質問、spec にターミナルへのキー入力でアイランドから答えます。それ以外では Factory Droid で答えます。返信もそこに入力されます。"
        $0.agentHintHermes = "hermes、そのターミナル UI、アプリ用に、~/.hermes/config.yaml にあなたのフックと並べてフックを追加します。Hermes は新しいフックごとに一度だけ許可を求めます。ターミナルで y と答えるか、hermes --accept-hooks を一度実行してください。それまでは、アプリとゲートウェイはフックをスキップします。ターミナル UI、Ink UI、アプリでは、「許可」「拒否」と質問にアイランドで答えられます。sudo のパスワードは引き続き Hermes で入力します。Telegram や Discord などで Hermes が応答するチャットは一覧に表示されません。"
        $0.hermesOff = "オンにすると、~/.hermes/config.yaml にあなたのフックと並べてアイランドのフックを追加します。その後 Hermes は、各フックを実行する前にターミナルで一度だけ確認を求めます。"
        $0.hermesWaitingFormat = "Hermes はアイランドのフックのうち %d 個をまだ許可していないため、それらをスキップします。hermes がターミナルで確認したら y と答えるか、hermes --accept-hooks を一度実行してください。"
        $0.hermesApproved = "Hermes はアイランドのフックを実行しています。許可の確認と質問にアイランドで答えられます。"
        $0.agentHintAntigravity = "Antigravity のアプリ、IDE、agy 用に、~/.gemini/config/hooks.json にあなたのフックと並べてフックを追加します。セッションにはエージェントが実行する内容が表示されます。承認は Antigravity で行います。「開く」で Antigravity に移動します。"
        $0.stepProject = "プロジェクト"
        $0.stepAgent = "エージェント"
        $0.stepOptions = "オプション"
        $0.stepPrompt = "プロンプト"
        $0.stepsLabel = "ステップ"
        $0.stepLabelFormat = "ステップ %1$d/%2$d：%3$@"
        $0.previousStep = "戻る"
        $0.nextStep = "次へ"
        $0.rememberedProject = "前回と同じ設定で始まります。クリックするとプロンプトへ進みます。"
        $0.safeCommands = "安全なコマンド"
        $0.safeCommandsHelp = "このセッションの間だけ、確認なしで実行されます。それ以外はこれまでどおりここで確認します。"
        $0.safeCountOne = "安全なコマンド %d 件"
        $0.safeCountFew = "安全なコマンド %d 件"
        $0.safeCountMany = "安全なコマンド %d 件"
        $0.addCommand = "コマンドを追加"
        $0.removeCommand = "削除"
        $0.commandRefused = "単純なコマンドのみ：引用符、; | & > $ * は使えません。"
        $0.replyWarpMultiplexer = "セッションが tmux か zellij の中で動いていれば、返信は Warp に届きます"
        $0.unsureNotShownFormat = "このセッションの %@ タブが前面にあるか確認できなかったため、何も入力しませんでした"
        $0.unsureSeveralFormat = "このセッションのものらしい %@ タブが複数あったため、何も入力しませんでした"
        $0.unsureTakenFormat = "このセッションの %@ タブで別のものが前面で動いているため、何も入力しませんでした"
        $0.replyJetBrainsBridge = "返信するには JetBrains ブリッジをインストールしてください"
        $0.replyJetBrainsRestartFormat = "返信するには %@ を再起動してください"
        $0.bridgeSettings = "設定"
        $0.jetbrainsTitle = "JetBrains ブリッジ"
        $0.jetbrainsNone = "JetBrains IDE が見つかりません"
        $0.jetbrainsHint = "「開く」で、どの JetBrains IDE でもセッションのプロジェクトウインドウを見つけます。ブリッジプラグインがあれば、ターミナルタブも選択され、返信がそこに入力されます。IDE は再起動時にプラグインを読み込みます。"
        $0.installPlugin = "プラグインをインストール"
        $0.updatePlugin = "プラグインをアップデート"
        $0.removeBridge = "削除"
        $0.jetbrainsRestartFormat = "読み込むには %@ を再起動してください"
        $0.jetbrainsRestartRemovedFormat = "外すには %@ を再起動してください"
        $0.jetbrainsMissing = "このビルドの Openbar には JetBrains ブリッジが含まれていません。"
        $0.recentShow = "最近のセッション"
        $0.recentBack = "実行中のセッション"
        $0.recentSearch = "検索"
        $0.recentResume = "再開"
        $0.recentBackground = "バックグラウンドで再開"
        $0.recentFork = "フォーク"
        $0.recentFolder = "フォルダを開く"
        $0.recentCopy = "再開コマンドをコピー"
        $0.recentCopied = "コピーしました"
        $0.recentHide = "非表示"
        $0.recentHidden = "非表示にしました"
        $0.recentUndo = "取り消す"
        $0.recentClear = "最近の項目を消去"
        $0.recentClearConfirmFormat = "%d 件を消去"
        $0.recentEmptyTitle = "最近のセッションはありません"
        $0.recentEmptyDetail = "終了したセッションがここに表示されます。"
        $0.recentNoMatches = "一致なし"
        $0.recentFinished = "完了"
        $0.recentStopped = "停止済み"
        $0.recentLimit = "上限に達しました"
        $0.recentLimitResetsFormat = "上限のリセット：%@"
        $0.recentWorktreeGone = "worktree は削除済み"
        $0.recentRecreate = "作り直す"
        $0.recentMainFolder = "メインフォルダ"
        $0.recentFolderGone = "フォルダがありません"
        $0.recentFailed = "うまくいきませんでした"
        $0.recentMore = "その他"
        $0.recentAskPlaceholder = "次に何をさせますか？"
        $0.recentSetting = "最近のセッション"
        $0.recentSettingHelp = "終了したセッションで、すぐに再開できます。非表示にしたり消去したりしても、エージェント自身のファイルには一切触れません。"
        $0.recentDays = "保持期間"
        $0.recentDaysOne = "%d日"
        $0.recentDaysFew = "%d日"
        $0.recentDaysMany = "%d日"
        $0.running = "実行中"
        $0.runningStop = "停止"
        $0.runningStopHold = "長押しで停止（起動したものも含む）"
        $0.runningStopFailed = "停止できませんでした。長押しで再試行します。"
        $0.runningOpenPortFormat = "%@ をブラウザで開く"
        $0.runningCountFormat = "%d 件実行中"
        $0.endedMark = "終了"
        $0.endedReply = "エージェントは終了しました。実行したままのものは下にあります。"
        $0.runningGuess = "エージェントの配下ではありません。セッションのフォルダと開始時刻で照合しました。実行している場所で停止してください。"
        $0.asksYou = "質問があります"
        $0.shortSummary = "短い要約"
        $0.shortSummaryCaption = "終わったターンごとに一文で、何をしたか、セッションがあなたに何を求めているかを表示します。"
        $0.shortSummaryFound = "あるときだけ"
        $0.shortSummaryAsk = "エージェントに頼む"
        $0.shortSummaryAskCaption = "プロンプトのたびに、返信の最後に Openbar 用の一行を書くようエージェントに頼みます。トークンを少し使い、その行はターミナルにも表示されます。"
        $0.shortSummaryPreviewsFormat = "先に「%@」をオンにしてください。"
    }
}
