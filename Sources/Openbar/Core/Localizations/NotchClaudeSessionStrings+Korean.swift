// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let ko = NotchClaudeSessionStrings(
        title: "세션",
        summary: "실행 중인 Claude Code 및 Codex 세션과 각 세션이 사용자에게 요구하는 것.",
        settingsDescription: "이 Mac에서 실행 중인 각 세션에 대해 Claude Code와 Codex가 저장하는 상태를 읽습니다. 미리보기를 켜지 않으면 프롬프트와 답장은 읽지 않으며, 어떤 내용도 Mac 밖으로 나가지 않습니다.",
        emptyTitle: "실행 중인 세션 없음",
        emptyDetail: "터미널이나 편집기에서 Claude Code 또는 Codex를 시작하면 여기에 표시됩니다.",
        generating: "작업 중",
        runningTool: "실행 중",
        waitingPermission: "권한 필요",
        waitingInput: "확인 필요",
        finished: "완료",
        idle: "대기 중",
        limited: "한도 도달",
        resumesFormat: "%@에 재개",
        limitsSetting: "요금제 한도 표시",
        limitsSettingHint: "Claude, Codex 또는 Grok 한도에 가까워지면 닫힌 아일랜드에 표시하고, 한도로 멈춘 세션이 언제 다시 진행되는지 알려 줍니다. AI 섹션이 꺼져 있어도 아일랜드는 이를 위해 한도를 계속 읽습니다.",
        allow: "허용",
        alwaysAllow: "항상",
        alwaysOn: "항상: 켬",
        alwaysOnHelp: "⌘T. 이 Codex 작업의 모든 요청을 들어오는 대로 허용합니다. 작업이 끝나면 꺼집니다.",
        alwaysOffHelp: "이 Codex 작업의 모든 요청을 허용하는 중입니다. 끄려면 클릭하세요.",
        cancelAlways: "취소",
        cancelAlwaysHelp: "이 작업의 요청을 자동으로 허용하지 않습니다.",
        deny: "거부",
        plan: "승인할 계획",
        approvePlan: "승인",
        keepPlanning: "계속 계획하기",
        planAuto: "자동 모드",
        planAutoHelp: "계획을 승인하고 자동 모드로 전환합니다. 자동 모드에서는 사용자에게 묻는 대신 검토 모델이 Claude의 작업을 확인합니다.",
        planAcceptEdits: "편집 수락",
        planAcceptEditsHelp: "계획을 승인하고 Claude가 묻지 않고 파일을 편집하게 합니다.",
        planBypass: "권한 우회",
        planBypassHelp: "계획을 승인하고 권한 확인을 우회하여 Claude가 아무것도 묻지 않게 합니다.",
        planManual: "수동",
        planManualHelp: "계획을 승인하고 Claude가 편집할 때마다 먼저 묻게 합니다.",
        answerInTerminal: "이 질문은 터미널에서 답하세요.",
        question: "Claude가 묻습니다",
        questionCodex: "Codex의 질문",
        pickAny: "해당하는 항목을 모두 선택하세요",
        ownAnswer: "또는 직접 답을 입력하세요…",
        sendAnswer: "답변",
        skip: "건너뛰기",
        questionHint: "답변은 Claude에게 바로 전달됩니다. Return을 누르면 작성한 내용을 보내고, ⌘N을 누르면 질문을 건너뜁니다.",
        questionHintCodex: "답변은 Codex에게 바로 전달됩니다. Return을 누르면 작성한 내용을 보내고, ⌘N을 누르면 질문을 건너뜁니다.",
        open: "열기",
        enlarge: "확대",
        leftRunningFormat: "%d개 계속 실행 중",
        showDetails: "세부 정보 보기",
        hideDetails: "세부 정보 가리기",
        rename: "이름 변경",
        renamePlaceholder: "이 세션의 이름 입력",
        conversation: "대화",
        noMessages: "아직 대화 내용이 없습니다.",
        answer: "요약",
        showAllFormat: "%d개 모두 보기",
        showLess: "간단히 보기",
        shrink: "축소",
        smallerText: "작은 글씨",
        largerText: "큰 글씨",
        sendShortcut: "⌘↩로 보내기",
        pasteImages: "⌘V 또는 드롭하여 이미지 추가",
        removeImage: "이미지 제거",
        imageFormat: "이미지 %d",
        imageUnavailable: "이미지를 사용할 수 없음",
        send: "보내기",
        replyPlaceholder: "Claude에게 답장…",
        replyPlaceholderCodex: "Codex에게 답장…",
        replyUnavailable: "아직 이 세션에는 답장할 수 없습니다",
        replyUnavailableFormat: "%@에서는 아직 답장을 사용할 수 없습니다",
        replyKittyRemote: "답장하려면 kitty.conf에서 원격 제어를 켜세요",
        openInFormat: "%@에서 열기",
        replyWhileWaiting: "먼저 프롬프트에 답하세요",
        replyWhileDialog: "먼저 터미널의 대화상자를 닫으세요",
        tasksFormat: "작업 %2$d개 중 %1$d개",
        subagents: "서브에이전트",
        moreSubagentsFormat: "%d개 더",
        recentTools: "최근",
        lastReply: "마지막 답장",
        previewsOff: "Claude가 작성한 내용을 보려면 설정에서 미리보기를 켜세요.",
        previewsOffCodex: "Codex 응답을 보려면 설정에서 미리보기를 켜세요.",
        permissionNotice: "권한 필요",
        inputNotice: "응답을 기다리는 중",
        finishedNotice: "완료",
        finishedAfterFormat: "%@ 만에 완료",
        liveActivity: "카메라 옆에 세션 표시",
        autoExpand: "세션에 응답이 필요하면 아일랜드 열기",
        autoExpandHint: "이미 열어 둔 페이지를 대체하지 않습니다.",
        waitingSound: "세션이 기다릴 때 소리 재생",
        waitingSoundHint: "세션이 권한을 요청하거나, 질문하거나, 계획 승인을 기다릴 때 짧은 소리를 재생합니다. 턴이 그냥 끝날 때, 아일랜드에 이미 해당 세션이 표시되어 있을 때, 세션의 터미널 탭이 앞에 있을 때는 소리를 내지 않습니다.",
        waitingSoundChoice: "사운드",
        playSound: "재생",
        contentPreview: "미리보기 표시",
        contentPreviewHint: "제목, 명령, 파일 이름 및 대화를 표시합니다. 이 정보는 메모리에만 유지되며 이 옵션을 끄면 지워집니다.",
        hooksTitle: "Claude Code 훅",
        hooksHint: "훅을 사용하면 아일랜드에서 실행 중인 도구를 보고, 권한 요청과 Claude의 질문에 답할 수 있습니다. 훅은 아래 각 Claude 계정의 settings.json에 기존 훅과 함께 추가되며, 그 전에 백업을 만듭니다. 앱이 실행 중이지 않으면 Claude Code는 평소처럼 터미널에서 묻습니다.",
        hooksInstalled: "설치됨",
        hooksMissing: "설치되지 않음",
        installHooks: "훅 설치",
        removeHooks: "훅 제거",
        hooksFailedFormat: "설정을 변경할 수 없습니다: %@",
        shortcutsHint: "다른 앱이 앞에 있어도 ⌘Y로 허용하고 ⌘N으로 거부합니다.",
        shortcutsHintAlways: "다른 앱이 앞에 있어도 ⌘Y로 허용하고, ⌘T로 항상을 선택하고, ⌘N으로 거부합니다.",
        shortcutsHintPlanFormat: "다른 앱이 앞에 있어도 ⌘Y는 ‘%@’ 옵션으로 승인하고 ⌘N은 계획을 계속합니다.",
        commandCut: "너무 길어서 여기에 다 표시할 수 없습니다. 허용하기 전에 전체 명령을 여세요.",
        commandControls: "보이지 않는 문자가 있습니다. 허용하기 전에 전체 명령을 열어 확인하세요.",
        commandIncomplete: "에이전트가 전체 명령을 보내지 않아 여기서 허용할 수 없습니다. 거부하거나 에이전트에서 답하세요.",
        commandTooLarge: "너무 커서 여기서 열 수 없으므로 여기서 허용할 수 없습니다. 거부하거나 에이전트에서 답하세요.",
        commandOpen: "전체 명령입니다. 보이지 않는 문자는 ⟦U+XXXX⟧로 표시됩니다.",
        showCommand: "모두 보기",
        hideCommand: "숨기기",
        openingCommand: "여는 중…",
        commandOpenFailed: "명령을 열 수 없습니다. 허용은 꺼진 상태로 유지됩니다.",
        shortcutsHintInspect: "⌘N으로 거부합니다. 허용은 전체 명령을 연 뒤 버튼으로 할 수 있습니다.",
        shortcutsHintDenyOnly: "다른 앱이 앞에 있어도 ⌘N으로 거부합니다.",
        sendFailed: "해당 터미널에 연결할 수 없습니다",
        sendWhileWaiting: "지금 프롬프트를 기다리고 있습니다. 먼저 답하세요.",
        sendTypedAsked: "먼저 무언가를 묻기 시작했습니다. 입력한 내용은 프롬프트에 있고 아직 보내지 않았습니다.",
        sendTypedNotSent: "입력한 내용은 프롬프트에 있지만 Return을 누르지 못했습니다.",
        bridgeTitle: "편집기 확장 프로그램",
        bridgeHint: "VS Code, Cursor, Windsurf 또는 Antigravity 터미널의 세션에 보내는 답장은 이 앱에 포함된 작은 확장 프로그램을 거칩니다. 이 확장 프로그램은 요청할 때만 터미널을 표시하거나 터미널에 입력합니다.",
        codexHint: "설치할 것이 없습니다. 아일랜드는 Codex가 열려 있는 동안 실행하는 앱 서버와 통신하므로, 승인과 답장이 터미널을 거치지 않고 Codex로 직접 전달됩니다.",
        codexConnected: "연결됨",
        codexNotRunning: "Codex 실행 시 시작",
        codexNotFound: "이 Mac에서 찾을 수 없음",
        installBridge: "확장 프로그램 설치",
        updateBridge: "확장 프로그램 업데이트",
        settingsUnreadable: "settings.json을 읽을 수 없어 그대로 두었습니다",
        settingsBusy: "Claude Code가 settings.json을 계속 변경했습니다",
        settingsNoBackup: "settings.json의 사본을 만들 수 없어 그대로 두었습니다",
        bridgeMissing: "앱에 확장 프로그램이 없습니다",
        editorMissingFormat: "%@이(가) 설치되어 있지 않습니다",
        bridgePackageFailed: "확장 프로그램을 패키징할 수 없습니다",
        bridgeRefusedFormat: "%@에서 확장 프로그램을 거부했습니다",
        bridgeNoEditors: "이 Mac에 VS Code, Cursor, Windsurf 또는 Antigravity가 없습니다",
        openFailed: "해당 윈도우를 찾을 수 없습니다",
        backgroundMark: "백그라운드",
        backgroundHelp: "터미널 없이 백그라운드에서 실행됩니다. 열기를 누르면 터미널을 연결합니다.",
        backgroundStopped: "중지됨",
        backgroundFailed: "실패",
        backgroundNeedsReply: "답장 필요",
        logs: "로그",
        logsTitle: "최근 출력",
        logsEmpty: "아직 출력 없음",
        logsGone: "중지된 세션은 출력을 보관하지 않습니다. 열면 다시 시작됩니다.",
        stopSession: "중지",
        stopConfirm: "이 세션을 중지할까요? 대화는 유지되며 열기를 누르면 다시 시작됩니다.",
        removeSession: "제거",
        removeConfirm: "이 세션을 완전히 제거할까요? Claude Code가 세션을 삭제하고, 안전한 경우 worktree도 삭제합니다.",
        keepSession: "유지",
        replyEnded: "계속하려면 이 세션을 여세요",
        commandFailed: "Claude Code가 이 작업을 수행하지 못했습니다",
        newSession: "새 세션",
        chooseFolder: "폴더",
        browseFolder: "찾아보기…",
        noRecentFolders: "아직 최근 프로젝트가 없습니다",
        firstPrompt: "첫 프롬프트(선택 사항)",
        firstPromptRequired: "첫 프롬프트",
        runInBackground: "백그라운드",
        runInTerminal: "터미널",
        backgroundOffHelp: "Claude Code에서 Agent View가 꺼져 있어 세션은 터미널에서만 시작할 수 있습니다.",
        startSession: "시작",
        folderNotTrusted: "Claude Code가 아직 이 폴더를 신뢰하지 않습니다. 터미널에서 한 번 시작하고 승인하세요.",
        ownWorktree: "별도 worktree",
        ownWorktreeHelp: "세션을 자체 git worktree에서 실행하므로, 한 프로젝트의 세션끼리 서로의 파일을 바꾸지 않습니다.",
        worktreeNamePlaceholder: "Worktree 이름",
        worktreeNotRepo: "git 저장소가 아니므로 세션은 폴더에서 실행됩니다.",
        worktreeFromHead: "커밋하지 않은 변경 사항은 여기에 남습니다. worktree는 마지막 커밋에서 시작합니다.",
        worktreeFailed: "worktree를 만들 수 없습니다",
        worktreeMark: "Worktree",
        openWorktree: "폴더 열기",
        copyBranch: "브랜치 복사",
        branchCopied: "복사됨",
        removeWorktree: "worktree 제거",
        removeWorktreeConfirm: "이 worktree를 제거할까요? 브랜치와 그 커밋은 유지됩니다.",
        worktreeUnsaved: "이 worktree에 저장되지 않은 변경 사항이 있습니다. 그래도 제거할까요?",
        removeAnyway: "그래도 제거",
        agentPicker: "에이전트",
        modelPicker: "모델",
        defaultModel: "기본값",
        effortPicker: "추론 수준",
        defaultEffort: "기본값",
        backgroundNeedsPrompt: "백그라운드에서는 세션에 첫 프롬프트가 필요합니다.",
        codexNotStarted: "Codex 백그라운드 서버가 시작되지 않았습니다. 터미널을 사용해 보세요.",
        codexFailed: "Codex가 세션을 시작하지 못했습니다",
        background: "백그라운드 실행 중",
        buddies: "세션마다 친구 한 명",
        buddiesHint: "각 세션과 서브에이전트마다 무작위 의상을 입은 친구가 생깁니다. Claude Code에는 Clawd, Codex에는 작은 로봇입니다. 세션 페이지에서 친구를 클릭하면 의상을 바꿀 수 있습니다.",
        wardrobe: "옷장",
        dressUp: "의상 변경",
        dressUpFormat: "%@의 의상 변경",
        surpriseMe: "무작위로 고르기",
        ownOutfit: "원래 의상으로 되돌리기",
        goToSession: "세션으로 이동",
        shellTitle: "몸 색상",
        hatTitle: "모자",
        eyewearTitle: "안경 및 마스크",
        extrasTitle: "액세서리",
        nothing: "없음",
        shells: [
            .amber: "호박색",
            .clay: "점토색",
            .coral: "산호색",
            .iris: "아이리스",
            .midnight: "미드나이트",
            .mint: "민트",
            .moss: "이끼색",
            .orchid: "오키드",
            .rose: "로즈",
            .sky: "스카이",
            .teal: "청록색",
        ],
        hats: [
            .beanie: "비니",
            .beret: "베레모",
            .bowEars: "리본 달린 쥐 귀",
            .cap: "캡 모자",
            .chef: "요리사 모자",
            .crown: "왕관",
            .doomHood: "닥터 둠 후드",
            .lokiHorns: "로키 뿔",
            .mouseEars: "쥐 귀",
            .party: "파티 모자",
            .propeller: "프로펠러 모자",
            .sorcererHat: "마법사 모자",
            .santaHat: "산타 모자",
            .pirateHat: "해적 모자",
            .cowboyHat: "카우보이 모자",
            .graduationCap: "학사모",
            .halo: "천사 고리",
            .bunnyEars: "토끼 귀",
            .elfHat: "엘프 모자",
            .antlers: "순록 뿔",
            .earmuffs: "귀마개",
            .treeHat: "크리스마스트리",
            .snowPile: "쌓인 눈",
            .thorHelmet: "토르 헬멧",
            .topHat: "실크해트",
            .wonderTiara: "원더우먼 티아라",
        ],
        eyewears: [
            .anaglyph: "3D 안경",
            .batmanMask: "배트맨 마스크",
            .blackPantherMask: "블랙 팬서 마스크",
            .captainMask: "캡틴 아메리카 마스크",
            .daredevilMask: "데어데블 마스크",
            .deadpoolMask: "데드풀 마스크",
            .doomMask: "닥터 둠 마스크",
            .flashMask: "플래시 마스크",
            .glasses: "안경",
            .greenLanternMask: "그린 랜턴 마스크",
            .ironManMask: "아이언맨 마스크",
            .monocle: "외알 안경",
            .robinMask: "로빈 마스크",
            .heartGlasses: "하트 안경",
            .catEyeGlasses: "캣아이 안경",
            .pixelShades: "픽셀 선글라스",
            .skiGoggles: "스키 고글",
            .eyePatch: "안대",
            .redNose: "빨간 코",
            .whiteBeard: "흰 수염",
            .round: "동그란 안경",
            .shades: "선글라스",
            .spiderManMask: "스파이더맨 마스크",
            .starLordMask: "스타로드 마스크",
            .venomMask: "베놈 마스크",
            .wolverineMask: "울버린 마스크",
        ],
        extras: [
            .aquamanTrident: "아쿠아맨 삼지창",
            .batarang: "배트맨 배터랭",
            .batmanCape: "배트맨 망토",
            .bow: "활",
            .bowTie: "나비넥타이",
            .captainShield: "캡틴 아메리카 방패",
            .coffee: "커피",
            .doomCape: "닥터 둠 망토",
            .fairyWand: "요정 지팡이",
            .flashEmblem: "플래시 번개",
            .flower: "꽃",
            .hawkeyeBow: "호크아이 활",
            .headphones: "헤드폰",
            .ironReactor: "아이언맨 아크 원자로",
            .lanternEmblem: "그린 랜턴 엠블럼",
            .lanternRing: "그린 랜턴 반지",
            .magicLamp: "요술 램프",
            .balloon: "풍선",
            .iceCream: "아이스크림",
            .candyCane: "캔디 케인",
            .lollipop: "막대 사탕",
            .giftBox: "선물 상자",
            .pizza: "피자 조각",
            .stringLights: "꼬마전구",
            .cocoa: "코코아",
            .snowball: "눈덩이",
            .sparkler: "스파클러",
            .mjolnir: "토르 / 묠니르",
            .scarf: "스카프",
            .strangeCape: "닥터 스트레인지 망토",
            .strangeSpell: "닥터 스트레인지 주문",
            .supermanCape: "슈퍼맨 망토",
            .supermanEmblem: "슈퍼맨 엠블럼",
            .thorCape: "토르 망토",
            .webShooter: "스파이더맨 거미줄",
            .wolverineClaws: "울버린 발톱",
        ]
    ).with {
        $0.language = .ko
        $0.progressStyle = "작업 진행률"
        $0.progressStyleHint = "세션 행에 작업 목록이 표시되는 방식입니다."
        $0.progressRing = "링"
        $0.progressDots = "점"
        $0.progressBar = "막대"
        $0.awayCard = "자리를 비운 동안"
        $0.awayCardHint = "잠금 화면이나 휴식에서 돌아오면 세션이 한 일을 카드 한 장으로 보여 줍니다."
        $0.awayMinutes = "휴식 기준"
        $0.autoExpandOpeningHint = "이 옵션이 꺼져 있으면 세션은 “자리를 비운 동안” 카드를 포함해 알림만 표시합니다. 아일랜드는 클릭할 때 열립니다."
        $0.contextUse = "컨텍스트 사용량 표시"
        $0.contextUseHint = "각 세션의 작은 링이 대화가 얼마나 찼는지 보여 주며, 에이전트가 대화를 압축하기 전에 주황색으로, 그다음 빨간색으로 바뀝니다."
        $0.contextLabel = "컨텍스트"
        $0.contextFullFormat = "컨텍스트 %d%% 사용"
        $0.contextSoonFormat = "%@이(가) 곧 이 대화를 압축합니다"
        $0.compactedAtFormat = "%@에 압축됨"
        $0.teamTitle = "팀"
        $0.teamTasksTitle = "작업"
        $0.teamWorking = "작업 중"
        $0.teamIdle = "대기 중"
        $0.teamWaiting = "확인 필요"
        $0.teamFailed = "실패"
        $0.teamShutDown = "종료됨"
        $0.teamTasksFormat = "팀 · 작업 %2$d개 중 %1$d개"
        $0.teamMembersOne = "팀 · 팀원 %d명"
        $0.teamMembersFew = "팀 · 팀원 %d명"
        $0.teamMembersMany = "팀 · 팀원 %d명"
        $0.teamAsksFormat = "%@ 사용을 요청함"
        $0.teamFailedDetail = "오류로 멈춤"
        $0.teamShutDownDetail = "팀을 떠남"
        $0.teamFree = "작업 대기 중"
        $0.teamBusy = "바쁨"
        $0.teamAskerAfter = " 님의 요청"
        $0.teamWantsToRunFormat = "%1$@ 님이 %2$@ 실행을 요청합니다"
        $0.teamAnswerInLead = "리더의 터미널에서 답하세요."
        $0.teamReplyLeadOnly = "리더 안의 팀원에게 전하려면 리더에게 답장하세요."
        $0.teamReplyToFormat = "%@에게 답장…"
        $0.teamOpenPaneFormat = "%@ 창 열기"
        $0.teamReplyFailed = "창에 연결할 수 없습니다"
        $0.teamUnowned = "아직 없음"
        $0.teamSend = "보내기"
        $0.hooksTeamEvents = "에이전트 팀 이벤트도 받습니다: TeammateIdle, TaskCreated, TaskCompleted. Openbar는 이 이벤트를 모두 그대로 통과시킵니다."
        $0.stop = "중지"
        $0.stopHold = "길게 눌러 이번 턴 중지"
        $0.stoppedByYou = "직접 중지함"
        $0.compact = "압축"
        $0.compactInstructions = "요약에 남길 내용(선택 사항)"
        $0.stopFailed = "연결할 수 없습니다. 해당 터미널에서 하세요."
        $0.stopInTerminal = "해당 터미널에서 중지하세요"
        $0.quietMenu = "음소거 또는 숨기기"
        $0.quietMute = "음소거"
        $0.quietUnmute = "음소거 해제"
        $0.quietHide = "숨기기"
        $0.quietUnhide = "다시 표시"
        $0.quietMuteFolder = "이 폴더 음소거"
        $0.quietUnmuteFolder = "이 폴더 음소거 해제"
        $0.quietHideFolder = "이 폴더 숨기기"
        $0.quietUnhideFolder = "이 폴더 숨김 해제"
        $0.quietMuted = "음소거됨"
        $0.quietMutedByFolder = "폴더와 함께 음소거됨"
        $0.quietHidden = "숨김"
        $0.quietShowHidden = "표시"
        $0.quietHideAgain = "다시 숨기기"
        $0.quietHiddenCountFormat = "%d개 숨김"
        $0.noticeFromFormat = "%@의 알림"
        $0.questionFromFormat = "%@의 질문"
        $0.noticeNow = "방금"
        $0.noticeDismiss = "닫기"
        $0.noticeYes = "예"
        $0.noticeNo = "아니요"
        $0.noticeLeftFormat = "%@ 남음"
        $0.cliTitle = "명령줄 도구"
        $0.cliCaption = "스크립트와 에이전트는 openbar notify, openbar ask, openbar mcp로 여기에 알림을 게시하고 질문할 수 있습니다."
        $0.cliInstall = "설치"
        $0.cliUninstall = "제거"
        $0.cliNotInstalled = "설치되지 않음"
        $0.cliInstalledFormat = "%@에 설치됨"
        $0.cliOccupiedFormat = "%@에 이미 다른 항목이 있습니다"
        $0.cliCancelled = "취소됨"
        $0.cliFailedFormat = "실행할 수 없습니다: %@"
        $0.cliMissing = "이 Openbar에는 명령줄 도구가 없습니다."
        $0.cliDocs = "작동 방식"
        $0.quietFolders = "음소거 및 숨긴 폴더"
        $0.quietFoldersCaption = "폴더에는 하위 폴더와 git worktree가 포함됩니다. 음소거한 세션은 소리, 아일랜드, 리마인더 없이 목록에 남습니다. 숨긴 세션은 목록에서 빠지고, 권한 요청은 터미널로 전달됩니다."
        $0.quietFoldersEmpty = "아직 폴더가 없습니다. 세션 메뉴에서 이 폴더 음소거를 사용하거나 아래에서 추가하세요."
        $0.quietAddFolder = "폴더 추가…"
        $0.quietRemove = "폴더 제거"
        $0.quietHours = "조용한 시간"
        $0.quietHoursCaption = "소리가 나지 않고 아일랜드도 저절로 열리지 않습니다. 세션은 목록에서 계속 갱신되며 리마인더는 대기합니다."
        $0.quietFrom = "시작"
        $0.quietTo = "종료"
        $0.quietDays = "요일"
        $0.quietAsksThrough = "권한 요청은 통과시키기"
        $0.quietAsksThroughCaption = "사용자를 기다리며 멈춘 에이전트는 계속 아일랜드를 엽니다. 끝난 턴과 질문은 조용히 유지됩니다."
        $0.quietFocus = "집중 모드가 켜져 있을 때도"
        $0.quietFocusCaption = "리마인더와 같은 감지 방식을 사용합니다. 손쉬운 사용 권한이 없으면 일정만 적용됩니다."
        $0.detachedAttach = "연결"
        $0.detachedMark = "분리됨"
        $0.detachedHelpFormat = "이 %@ 세션을 표시하는 터미널이 없습니다. 연결을 누르면 새 윈도우에서 엽니다."
        $0.attachFailed = "터미널을 열 수 없습니다"
        $0.inMultiplexerFormat = "%@ 창 안에서"
        $0.awayWaiting = "응답 대기 중"
        $0.awayError = "오류로 중지됨"
        $0.awayLimited = "한도에 도달함"
        $0.awayFinished = "완료됨"
        $0.awayWorking = "아직 작업 중"
        $0.awayClose = "닫기"
        $0.minutesFormat = "%d분"
        $0.hoursMinutesFormat = "%1$d시간 %2$d분"
        $0.awayFilesFormat = "파일 %d개 변경됨"
        $0.handoff = "인계"
        $0.handoffWholeSession = "전체 세션"
        $0.handoffNothingChecked = "확인한 항목 없음"
        $0.handoffTurnChanges = "이번 턴의 변경 사항"
        $0.handoffBack = "뒤로"
        $0.handoffOpenTask = "아직 끝나지 않은 작업"
        $0.handoffPassed = "통과"
        $0.handoffFailed = "실패"
        $0.handoffUnknown = "실행됨, 결과 알 수 없음"
        $0.handoffRunning = "실행 중"
        $0.handoffFilesOne = "파일 %d개"
        $0.handoffFilesFew = "파일 %d개"
        $0.handoffFilesMany = "파일 %d개"
        $0.handoffOpenFormat = "%d개 남음"
        $0.checkTests = "테스트"
        $0.checkBuild = "빌드"
        $0.checkLint = "린트"
        $0.checkTypecheck = "타입 검사"
        $0.checkFormat = "포맷"
        $0.handoffCheckFailedFormat = "%@ 실패"
        $0.groupSessions = "세션 그룹화"
        $0.groupNone = "하나의 목록"
        $0.groupByProject = "프로젝트별"
        $0.groupByAgent = "에이전트별"
        $0.groupingSetting = "목록 그룹화"
        $0.groupingSettingHint = "같은 프로젝트나 같은 에이전트의 세션을 접을 수 있는 머리글 아래에 모읍니다."
        $0.groupFolded = "접힘"
        $0.groupOpen = "펼침"
        $0.groupOpenHint = "세션을 표시합니다."
        $0.groupFoldHint = "세션을 숨깁니다."
        $0.groupCountFormat = "세션: %d"
        $0.groupWaitingFormat = "응답 대기: %d"
        $0.remindersSetting = "리마인더 받기"
        $0.remindersSettingHint = "세션이 기다리는데 아무도 반응하지 않으면 아일랜드가 해당 세션을 다시 열고 소리를 재생합니다. 해당 터미널 탭이 앞에 있거나 화면이 잠겨 있을 때는 제외됩니다."
        $0.remindPermission = "응답하지 않은 권한 요청"
        $0.remindQuestion = "응답하지 않은 질문"
        $0.remindFinished = "아무도 확인하지 않은 완료된 턴"
        $0.remindAfter = "알림 시점"
        $0.remindEvery = "반복 알림"
        $0.remindOnce = "한 번"
        $0.remindEveryFormat = "%d분마다"
        $0.remindDuringFocus = "집중 모드 중에도"
        $0.remindDuringFocusHint = "집중 모드나 방해금지 모드가 켜져 있을 때도 알립니다. 그렇지 않으면 리마인더는 모드가 끝날 때까지 기다립니다."
        $0.reminderStill = "아직 대기 중"
        $0.reminderTitleFormat = "세션 %d개 대기 중"
        $0.placementSetting = "세션 표시 위치"
        $0.placementSettingHint = "세션을 아일랜드, 자체 메뉴 막대 아이콘 아래의 패널, 또는 둘 다에 표시합니다. 메뉴 막대는 아일랜드를 꺼도 작동합니다."
        $0.placementIsland = "아일랜드"
        $0.placementMenuBar = "메뉴 막대"
        $0.placementBoth = "둘 다"
        $0.menuBarOpens = "세션에 응답이 필요하면 패널 열기"
        $0.menuBarOpensHint = "아일랜드와 마찬가지로 데스크탑이나 Openbar에 있을 때만 열립니다. 그 외에는 아이콘이 깜박이고 요청이 대기합니다."
        $0.menuBarItemName = "Openbar 세션"
        $0.menuBarWaitingNone = "기다리는 항목이 없습니다"
        $0.menuBarWaitingOne = "세션 %d개가 기다리고 있습니다"
        $0.menuBarWaitingFew = "세션 %d개가 기다리고 있습니다"
        $0.menuBarWaitingMany = "세션 %d개가 기다리고 있습니다"
        $0.menuBarOpenSessions = "세션 열기"
        $0.menuBarOpenAsk = "열기"
        $0.menuBarSettings = "세션 설정…"
        $0.menuBarAsksAction = "대기 중인 요청 보기"
        $0.menuBarAnnouncementFormat = "%@에 응답이 필요합니다"
        $0.queueTitleFormat = "%d개 대기 중"
        $0.allowAll = "모두 허용"
        $0.allowAllHelp = "안전해 보이는 요청을 허용합니다. 나머지는 여기에 남겨 둡니다."
        $0.batchApprovals = "최근 일괄 허용"
        $0.batchApprovalsHint = "대기열에서 모두 허용으로 통과한 모든 요청을 최신순으로, 전체 명령이나 파일 경로와 함께 표시합니다. 하나씩 허용한 요청은 표시되지 않습니다. 최근 500개가 이 Mac에 보관됩니다."
        $0.batchApprovalsEmpty = "아직 모두 허용으로 통과한 요청이 없습니다."
        $0.batchApprovalsClear = "지우기"
        $0.batchApprovalsCountFormat = "%d개 허용됨"
        $0.queueHeldBackFormat = "남은 요청: %d"
        $0.queueReview = "검토"
        $0.queueOpenHelp = "세션 페이지에서 이 요청 열기"
        $0.riskUnassessed = "아직 확인하지 않음"
        $0.riskRule = "설정에서 먼저 묻도록 함"
        $0.riskDeletes = "파일 삭제"
        $0.riskOutside = "프로젝트 밖"
        $0.riskNetwork = "네트워크 사용"
        $0.riskSystem = "시스템 변경"
        $0.riskRunsCode = "직접 만든 코드 실행"
        $0.riskUnfamiliar = "알 수 없는 도구"
        $0.autoMark = "자동"
        $0.autoMarkHelpCodex = "여기서 Codex는 승인을 끈 상태로 실행됩니다. 아일랜드는 권한 요청을 그대로 통과시키고 질문은 계속 보여 줍니다."
        $0.autoMarkHelpClaude = "여기서 Claude Code는 bypass permissions로 실행됩니다. 아일랜드는 권한 요청을 그대로 통과시키고 질문은 계속 보여 줍니다."
        $0.letThroughTitle = "통과됨"
        $0.letThroughAlways = "항상 진행"
        $0.moreLetThroughFormat = "%d개 더"
        $0.rulesTitle = "규칙"
        $0.rulesCaption = "카드가 표시되기 전에 에이전트의 요청을 허용, 확인 또는 거부합니다. 거부가 허용보다 우선하며, 연결되거나 리디렉션된 명령은 허용에 일치하지 않습니다. 규칙은 Openbar에만 저장되며 에이전트 설정은 바꾸지 않습니다."
        $0.rulesEmpty = "아직 규칙이 없습니다."
        $0.ruleNew = "새 규칙"
        $0.ruleAdd = "규칙 추가"
        $0.ruleRemove = "규칙 삭제"
        $0.ruleFolder = "폴더"
        $0.ruleAgents = "에이전트"
        $0.ruleAllProjects = "모든 프로젝트"
        $0.ruleAllAgents = "모든 에이전트"
        $0.ruleOutside = "프로젝트 밖만"
        $0.ruleRefused = "단순한 단어만: ; | & > < $, 따옴표, 괄호는 쓸 수 없습니다."
        $0.ruleActionLabel = "동작"
        $0.ruleWhat = "대상"
        $0.makeRule = "규칙 만들기…"
        $0.byRuleTitle = "규칙으로"
        $0.ruleAllow = "허용"
        $0.ruleAsk = "확인"
        $0.ruleDeny = "거부"
        $0.ruleCommand = "명령"
        $0.ruleEdit = "파일 편집"
        $0.ruleTool = "도구"
        $0.rulePatternCommand = "첫 단어 (예: npm test)"
        $0.rulePatternEdit = "파일 또는 폴더 (예: src, *.env)"
        $0.rulePatternTool = "도구 이름 (예: WebFetch)"
        $0.allowedByRuleFormat = "규칙으로 허용됨: %@"
        $0.deniedByRuleFormat = "규칙으로 거부됨: %@"
        $0.continueAtFormat = "%@에 계속"
        $0.continueTitle = "한도 후 계속"
        $0.continueSwitch = "자동으로 계속"
        $0.continueInFormat = "%@ 후 계속"
        $0.continueSending = "계속하는 중…"
        $0.continuedFormat = "%@에 계속했습니다."
        $0.continuedLateFormat = "%@에 늦게 계속했습니다. 재설정 시 컴퓨터가 잠자기 상태였습니다."
        $0.continueGaveUp = "곧바로 다시 한도에 도달해 Openbar가 재시도를 멈췄습니다."
        $0.continueFailed = "Openbar가 세션에 입력하지 못했습니다."
        $0.continueAfterLimitSetting = "한도 재설정 후 계속"
        $0.continueAfterLimitCaption = "세션이 요금제 한도에서 멈추면 재설정 1분 후 Openbar가 답장을 입력합니다."
        $0.continueAfterLimitOff = "끔"
        $0.continueAfterLimitAsk = "세션마다 묻기"
        $0.continueAfterLimitAlways = "항상"
        $0.continueAfterLimitText = "답장"
        $0.continueAfterLimitTextCaption = "Openbar가 세션에 입력하는 내용."
        $0.laterStartNow = "지금 시작"
        $0.laterStartAt = "시간 지정…"
        $0.laterToday = "오늘"
        $0.laterTomorrow = "내일"
        $0.laterLimitReset = "한도가 초기화될 때"
        $0.laterHour = "시"
        $0.laterMinute = "분"
        $0.laterScheduleFormat = "%@에 시작"
        $0.laterCancel = "취소"
        $0.laterPast = "이미 지난 시간입니다."
        $0.laterFull = "더 이상 세션을 예약할 수 없습니다."
        $0.scheduledTitle = "예약됨"
        $0.scheduledInFormat = "%@ 후"
        $0.scheduledAtResetFormat = "한도 초기화 시, %@"
        $0.scheduledMissedFormat = "%@에 놓침"
        $0.scheduledMissedHelp = "그 시간에 Openbar가 닫혀 있었거나 컴퓨터가 잠자기 상태였습니다."
        $0.scheduledFailedFormat = "시작하지 못함: %@"
        $0.scheduledStarting = "시작하는 중…"
        $0.scheduledNoPrompt = "첫 프롬프트 없음"
        $0.scheduledEdit = "편집"
        $0.scheduledSkip = "건너뛰기"
        $0.scheduledSave = "저장"
        $0.scheduledCountFormat = "예약 %@개"
        $0.worktreeCopyFiles = "복사할 파일"
        $0.worktreeCopyFilesHelp = "이 저장소의 새 worktree마다 이 무시된 파일들의 사본이 들어갑니다."
        $0.worktreeCopyFilesNone = ".env 같은 무시된 파일은 추가하지 않으면 worktree에 들어가지 않습니다."
        $0.worktreeCopyFilesNoMatch = "이 패턴에 맞는 무시된 파일이 없습니다."
        $0.worktreeCopyShared = "저장소의 .worktreeinclude에서"
        $0.worktreeCopyAdd = "파일 또는 패턴 추가"
        $0.worktreeCopyRemoveFormat = "%@ 복사 안 함"
        $0.worktreeCopyRefused = "저장소 안의 경로나 패턴을 입력하세요."
        $0.worktreeSetupCommand = "설정 명령"
        $0.worktreeSetupCommandHelp = "에이전트가 시작되기 전에 새 worktree마다 실행됩니다."
        $0.worktreeSetupFromFormat = "%@에서 제안"
        $0.worktreeSetupClaudeHook = "여기서는 WorktreeCreate 훅이 Claude Code의 worktree를 만들기 때문에 이 설정이 적용되지 않습니다."
        $0.worktreeSettingUpTitle = "설정 중"
        $0.worktreeSettingUpFormat = "설정 중: %@"
        $0.worktreeSetupFailedCodeFormat = "설정이 코드 %@(으)로 실패했습니다"
        $0.worktreeSetupFailed = "설정이 도중에 멈췄습니다"
        $0.worktreeSetupNotRun = "설정 명령을 시작할 수 없습니다"
        $0.worktreeSetupInterrupted = "설정 중에 Openbar가 종료되었습니다"
        $0.worktreeSetupCopyFailed = "일부 파일을 복사할 수 없습니다"
        $0.worktreeSetupStartAnyway = "그래도 시작"
        $0.worktreeSetupTryAgain = "다시 시도"
        $0.worktreeSetupCopiedFormat = "복사됨: %@"
        $0.worktreeSetupMissedFormat = "복사 안 됨: %@"
        $0.worktreeSetupOutput = "설정 출력"
        $0.sendWhenDone = "끝나면 보내기"
        $0.queuedTitle = "끝나면 보냅니다"
        $0.queuedSending = "보내는 중…"
        $0.queuedRemove = "제거"
        $0.unsentTitle = "보내지 못한 프롬프트"
        $0.unsentEnded = "보내기 전에 세션이 끝났습니다."
        $0.unsentFailed = "Openbar가 보내지 못했습니다."
        $0.unsentCopy = "복사"
        $0.unsentCopied = "복사됨"
        $0.autoModeSetting = "자동 모드 세션은 아일랜드 없이 실행"
        $0.autoModeSettingHint = "에이전트의 묻지 않는 모드로 시작한 세션은 아일랜드에서 기다리지 않습니다. bypass permissions로 실행한 Claude Code, 승인을 끈(yolo) Codex, always-approve로 실행한 Grok CLI가 해당됩니다. 요청은 즉시 진행되고 세션 페이지에 기록됩니다. 질문은 계속 사용자에게 전달됩니다."
        $0.alwaysProceedSetting = "항상 진행"
        $0.alwaysProceedSettingHint = "아일랜드가 선택한 에이전트의 모든 권한 요청을 모드와 상관없이 묻지 않고 허용합니다. 질문은 계속 사용자에게 전달됩니다."
        $0.alwaysProceedConfirmTitleFormat = "%@에 대해 항상 진행할까요?"
        $0.alwaysProceedConfirmMessageFormat = "아일랜드가 %@에서 요청하는 모든 명령과 파일 변경을 모든 세션과 모드에서 먼저 보여 주지 않고 허용합니다. 파일 삭제와 네트워크 접근도 포함됩니다. 질문은 계속 사용자에게 전달되며, 허용한 각 요청은 세션 페이지에 기록됩니다."
        $0.alwaysProceedConfirm = "항상 진행"
        $0.cancel = "취소"
        $0.alwaysProceedOnWarning = "켬: 이 에이전트의 요청은 묻지 않고 허용됩니다."
        $0.waitingMinutesFormat = "%d분째 대기 중"
        $0.waitingHoursMinutesFormat = "%1$d시간 %2$d분째 대기 중"
        $0.diffNewFile = "새 파일"
        $0.diffDeletedFile = "파일 삭제"
        $0.diffReplacesFile = "파일 전체 교체"
        $0.diffNewCell = "새 셀"
        $0.diffDeletedCell = "셀 삭제"
        $0.diffEveryMatch = "모든 일치 항목"
        $0.diffCellFormat = "셀 %@"
        $0.diffPlacesFormat = "%d곳"
        $0.diffMovesToFormat = "%@(으)로 이동"
        $0.diffMoreLinesOne = "… %d줄 더"
        $0.diffMoreLinesFew = "… %d줄 더"
        $0.diffMoreLinesMany = "… %d줄 더"
        $0.diffHiddenLinesOne = "변경 없는 %d줄"
        $0.diffHiddenLinesFew = "변경 없는 %d줄"
        $0.diffHiddenLinesMany = "변경 없는 %d줄"
        $0.diffShowLine = "해당 줄 보기"
        $0.diffShowAllOne = "%d줄 모두 보기"
        $0.diffShowAllFew = "%d줄 모두 보기"
        $0.diffShowAllMany = "%d줄 모두 보기"
        $0.diffShowBelowFormat = "아래로 %d줄 더 보기"
        $0.diffShowAboveFormat = "위로 %d줄 더 보기"
        $0.diffCountsFormat = "%1$d줄 추가, %2$d줄 삭제"
        $0.diffAdded = "추가됨"
        $0.diffRemoved = "삭제됨"
        $0.diffUnchanged = "변경 없음"
        $0.diffLineFormat = "%1$@, %2$d번째 줄"
        $0.answerInAgentFormat = "이 요청은 %@에서 답하세요."
        $0.onlyAgentAnswersFormat = "이 요청은 %@에서만 답할 수 있습니다."
        $0.originHelpCowork = "Claude Desktop의 Cowork 세션"
        $0.originHelpDesktop = "Claude Desktop의 Code 탭 세션"
        $0.claudeDesktopCodeTab = "Code 탭 세션"
        $0.claudeDesktopCodeTabHint = "Claude Desktop의 Code 탭 세션을 Desktop 라벨과 함께 보여 줍니다. Claude Code의 훅으로 들어오므로 권한 요청은 아일랜드에서 답할 수 있습니다."
        $0.claudeDesktopCowork = "Cowork 세션 읽기"
        $0.claudeDesktopCoworkHint = "Claude Desktop이 Cowork용으로 저장하는 세션 파일을 변경하지 않고 읽어, 최근 몇 분 동안 활동한 세션을 보여 줍니다. Cowork의 요청과 답장은 Claude Desktop에서만 할 수 있습니다."
        $0.replyInAgentFormat = "%@에서 답장"
        $0.agentHooksOutdated = "업데이트 필요"
        $0.tryAgain = "다시 시도"
        $0.agentOff = "끔"
        $0.agentTurningOff = "끄는 중…"
        $0.agentConnected = "연결됨"
        $0.agentConnectedNotFound = "연결됨, 이 Mac에서 찾을 수 없음"
        $0.agentUpdating = "업데이트 중…"
        $0.agentConnecting = "연결 중…"
        $0.opensInTerminalFormat = "%@은(는) 첫 프롬프트와 함께 터미널에서 열립니다."
        $0.agentHooksUnreadable = "설정을 읽을 수 없습니다"
        $0.agentsTitle = "다른 에이전트"
        $0.agentsHint = "이 Mac에 설치된 각 에이전트는 개별적으로 연결됩니다. 아일랜드는 백업을 만든 뒤 기존 항목 옆에 훅이나 플러그인을 추가합니다. 에이전트를 끄면 아일랜드가 추가한 것만 제거됩니다."
        $0.agentHintGemini = "훅은 ~/.gemini/settings.json에 기존 훅과 함께 추가됩니다. 세션에 실행 중인 작업과 Gemini CLI가 응답을 기다리는 때가 표시됩니다. 허용, 항상, 거부는 터미널이 키 입력을 받을 수 있는 경우 프롬프트의 키를 누릅니다(Gemini CLI 0.66 이상). 그 외에는 Gemini CLI에서 답합니다. 답장은 해당 터미널에 입력됩니다."
        $0.agentHintCopilot = "~/.copilot/hooks에 아일랜드 전용 훅 파일을 둡니다. 세션에 실행 중인 작업과 Copilot CLI가 응답을 기다리는 때가 표시됩니다. 허용, 항상, 거부는 터미널이 키 입력을 받을 수 있는 경우 프롬프트의 키를 누릅니다(Copilot CLI 1.0.105 이상). 그 외에는 Copilot CLI에서 답합니다. 답장은 해당 터미널에 입력됩니다."
        $0.agentHintOpenCode = "~/.config/opencode/plugins에 아일랜드 전용 플러그인을 둡니다. 각 세션의 작업을 보여 주며, 아일랜드에서 OpenCode의 권한 요청을 허용하거나 거부하고 답장을 보낼 수 있습니다."
        $0.agentHintCursor = "Cursor의 에이전트와 cursor-agent를 위한 훅을 ~/.cursor/hooks.json에 기존 훅과 함께 추가합니다. 승인은 Cursor에서 처리하며, 열기를 누르면 Cursor로 이동합니다."
        $0.agentHintPi = "~/.pi/agent/extensions에 아일랜드 전용 확장 프로그램을 둡니다. 각 세션의 작업을 보여 주고 아일랜드에서 답장을 보냅니다. Pi는 권한을 묻지 않으며, 다른 확장 프로그램이 연 대화상자는 Pi에서 답합니다."
        $0.agentHintVibe = "훅은 ~/.vibe/hooks.toml에 기존 훅 다음에 추가됩니다. 세션에 실행 중인 작업과 Mistral Vibe가 응답을 기다리는 때가 표시됩니다. 새 세션으로 시작한 세션은 Vibe 앱 서버를 통해 여기에서 승인과 질문에 답합니다. 직접 시작한 세션은 터미널에서 답하며, 답장도 터미널에 입력됩니다."
        $0.agentHintDevin = "훅은 ~/.config/devin/config.json에 기존 훅과 함께 추가됩니다. 세션에 실행 중인 작업과 Devin CLI가 응답을 기다리는 때가 표시됩니다. 권한 요청은 터미널에서 답하며, 답장도 터미널에 입력됩니다."
        $0.agentHintGrok = "훅은 ~/.grok/hooks에 있는 아일랜드 전용 파일에 들어갑니다. 세션에 실행 중인 작업과 Grok CLI가 응답을 기다리는 때가 표시됩니다. 허용과 거부는 Terminal, iTerm2, tmux, zellij, WezTerm 또는 kitty의 프롬프트에서 Return 또는 Ctrl-C를 누릅니다. 그 외에는 Grok CLI에서 답합니다. 질문도 Grok CLI에서 답하며, 답장은 해당 터미널에 입력됩니다."
        $0.agentHintZCode = "zcode와 ZCode 앱을 위한 훅을 ~/.zcode/cli/config.json에 기존 훅과 함께 추가합니다. 세션에 실행 중인 작업과 ZCode가 응답을 기다리는 때가 표시됩니다. 허용, 거부와 질문은 여기나 ZCode 중 먼저 답한 쪽에서 처리됩니다. 답장은 zcode 세션의 터미널에 입력됩니다."
        $0.agentHintQwen = "qwen을 위한 훅을 ~/.qwen/settings.json에 기존 훅과 함께 추가합니다. 세션에 실행 중인 작업과 Qwen Code가 응답을 기다리는 때가 표시됩니다. 허용과 거부는 아일랜드에서 답하며, 아일랜드는 답할 때까지 Qwen Code의 요청을 붙잡아 둡니다. Qwen Code에서 대신 답하려면 열기를 누르세요. 질문과 계획도 터미널에 키를 입력하는 방식으로 아일랜드에서 답하며, 답장도 터미널에 입력됩니다."
        $0.agentInEditorFormat = "%2$@의 %1$@"
        $0.agentHintCline = "Cline에는 아무것도 추가하지 않습니다. 아일랜드는 VS Code(및 이를 기반으로 한 편집기)와 cline에서 Cline이 ~/.cline에 저장하는 세션을 읽습니다. CLI에서는 승인, 거부와 질문을 터미널에 키를 입력하거나 Cline 허브를 통해 아일랜드에서 답하며, 답장도 같은 방식으로 전달됩니다. 확장 프로그램은 자체 패널에서 묻고, 열기를 누르면 그 패널로 이동합니다."
        $0.agentHintKimi = "kimi, kimi web, Kimi Code 앱을 위한 훅을 ~/.kimi-code/config.toml에 기존 훅과 함께 추가합니다. 세션에 실행 중인 작업과 Kimi Code가 응답을 기다리는 때가 표시됩니다. 허용, 항상, 거부와 질문, 계획은 아일랜드에서 답합니다. Terminal, iTerm2, tmux, zellij, WezTerm 또는 kitty에서는 터미널에 키를 입력하고, kimi web과 앱에서는 Kimi 자체 서버를 거칩니다. 답장도 같은 방식으로 전달됩니다. VS Code용 Kimi Code는 자체 패널에서 묻고, 열기를 누르면 그 패널로 이동합니다."
        $0.agentHintGoose = "Goose에는 아무것도 추가하지 않습니다. 아일랜드는 goose session, goose run, 데스크탑 앱, 편집기의 goose acp에서 Goose가 ~/.local/share/goose에 저장하는 세션을 읽습니다. CLI에서는 허용, 항상, 거부를 터미널에 키를 입력하는 방식으로 아일랜드에서 답하며, 답장도 같은 방식으로 전달됩니다. 데스크탑 앱과 편집기는 자체 윈도우에서 묻고, 열기를 누르면 그 윈도우로 이동합니다."
        $0.agentHintOpenClaw = "~/.openclaw/extensions에 아일랜드 전용 플러그인을 두고, openclaw.json에서 기존 설정과 함께 켭니다. openclaw tui, Control UI, 채팅 앱의 세션에 실행 중인 작업과 OpenClaw가 응답을 기다리는 때가 표시됩니다. exec 승인을 켜면 OpenClaw가 묻는 명령에 대해 아일랜드에서 허용, 항상, 거부로 답할 수 있으며, 답장은 세션으로 바로 전달됩니다."
        $0.agentHintAider = "Aider에는 아무것도 추가하지 않습니다. 아일랜드는 프로세스로 aider를 찾아 채팅 기록과 터미널을 읽습니다. 예/아니요 질문은 아일랜드가 화면에서 질문을 읽을 수 있는 Terminal, iTerm2, tmux, WezTerm 또는 kitty에서 터미널에 키를 입력하는 방식으로 아일랜드에서 답합니다. 그 외에는 Aider에서 답합니다. 답장도 터미널에 입력됩니다."
        $0.agentHintAmp = "amp와 Amp 스레드를 처리하는 러너를 위한 아일랜드 전용 플러그인을 ~/.config/amp/plugins에 둡니다. 스레드에 실행 중인 작업과 Amp가 응답을 기다리는 때가 표시됩니다. Amp는 기본적으로 아무것도 묻지 않으며, 직접 만든 규칙이나 플러그인이 묻는 내용은 Amp에서 답합니다. 열기를 누르면 Amp로 이동합니다. 답장은 스레드로 바로 전달됩니다."
        $0.agentHintDeepSeek = "dsh web, DeepSeek Harness 앱, dsh headless, dsh acp를 위한 아일랜드 전용 플러그인을 ~/.dsh에 둡니다. 이 플러그인은 ~/.dsh/cordis.patch.yml에 기존 항목과 함께 추가한 한 줄로 로드됩니다. 세션에 실행 중인 작업과 DeepSeek Harness가 응답을 기다리는 때가 표시됩니다. 허용, 거부와 질문은 아일랜드나 자체 윈도우 중 먼저 답한 쪽에서 처리되며, 답장은 세션으로 바로 전달됩니다. 이미 실행 중인 dsh는 다시 시작해야 플러그인 변경 사항이 적용됩니다."
        $0.agentHintCodeBuddy = "codebuddy와 CodeBuddy IDE를 위한 훅을 ~/.codebuddy/settings.json에 기존 훅과 함께 추가합니다. 세션에 실행 중인 작업과 CodeBuddy가 응답을 기다리는 때가 표시됩니다. 허용과 거부는 아일랜드에서 답하며, 아일랜드는 답할 때까지 CodeBuddy Code의 요청을 붙잡아 둡니다. CodeBuddy에서 대신 답하려면 열기를 누르세요. 질문과 계획도 iTerm2, tmux, zellij, WezTerm, kitty 또는 Alacritty에서 키를 입력하는 방식으로 아일랜드에서 답하며, 답장은 해당 터미널에 입력됩니다. IDE는 자체 윈도우에서 묻습니다."
        $0.agentHintCommandCode = "cmd, cmd -p, cmd acp를 위한 아일랜드 전용 mod를 ~/.commandcode/mods에 둡니다. 세션에 실행 중인 작업과 Command Code가 응답을 기다리는 때가 표시됩니다. 허용, 거부와 질문은 아일랜드에서 답하며, 아일랜드는 답할 때까지 Command Code의 요청을 붙잡아 둡니다. Command Code에서 대신 답하려면 열기를 누르세요. 계획과 Command Code의 안전 검사는 Command Code에서 답합니다. 답장은 세션으로 바로 전달됩니다. 이미 실행 중인 세션은 다시 시작해야 mod가 적용됩니다."
        $0.agentHintMiniMax = "mcode를 위한 훅을 ~/.minimax/hooks.json에 기존 훅과 함께 추가합니다. 세션에 실행 중인 작업과 MiniMax가 응답을 기다리는 때가 표시됩니다. 허용과 거부는 몇 초 동안 아일랜드에서 답할 수 있으며, 이는 MiniMax가 훅을 기다리는 시간입니다. 그 후에는 MiniMax가 터미널에서 묻지만, iTerm2, tmux, zellij, WezTerm, kitty 또는 Alacritty에서는 아일랜드가 여전히 키 입력으로 답합니다. 질문과 계획도 같은 방식으로 답합니다. 답장은 해당 터미널에 입력됩니다."
        $0.agentHintMiMo = "mimo와 Xiaomi MiMo 앱(엔진은 MiMo Code)을 위한 아일랜드 전용 플러그인을 ~/.config/mimocode/plugins에 둡니다. 세션에 실행 중인 작업과 MiMo가 응답을 기다리는 때가 표시됩니다. 허용, 거부와 질문은 아일랜드나 MiMo 중 먼저 답한 쪽에서 처리되며, 답장은 세션으로 바로 전달됩니다. MiMo는 시작할 때 플러그인을 로드하므로, 설치 후 이미 실행 중인 mimo나 Xiaomi MiMo를 한 번 다시 시작하세요."
        $0.agentHintOhMyPi = "omp를 위한 아일랜드 전용 확장 프로그램을 ~/.omp/agent/extensions에 둡니다. 세션에 실행 중인 작업과 Oh My Pi가 응답을 기다리는 때가 표시됩니다. 허용, 거부, 계획과 질문은 아일랜드나 Oh My Pi 중 먼저 답한 쪽에서 처리됩니다. 아일랜드가 표시할 수 없는 양식, 안전 검사, 제한된 폴더는 Oh My Pi에서 답합니다. 답장은 세션으로 바로 전달됩니다. 이미 실행 중인 세션은 다시 시작해야 확장 프로그램이 적용됩니다."
        $0.agentHintQoder = "qodercli와 Qoder IDE를 위한 훅을 ~/.qoder/settings.json에 기존 훅과 함께 추가합니다. 세션에 실행 중인 작업과 Qoder가 응답을 기다리는 때가 표시됩니다. 허용, 거부, 항상과 질문, 계획은 아일랜드나 Qoder 중 먼저 답한 쪽에서 처리되며, 답장은 해당 터미널에 입력됩니다. IDE는 자체 윈도우에서 묻습니다. Qoder CN이나 QoderWork를 사용하려면 Hooks 페이지에서 ~/.qoder-cn 또는 ~/.qoderwork를 추가하세요."
        $0.agentHintKilo = "kilo와, 내부에서 kilo를 실행하는 Kilo Desktop, VS Code 및 JetBrains의 Kilo Code를 위한 아일랜드 전용 플러그인을 ~/.config/kilo에 둡니다. 세션에 실행 중인 작업과 Kilo가 응답을 기다리는 때가 표시됩니다. 허용, 거부와 질문, 계획은 아일랜드나 Kilo 중 먼저 답한 쪽에서 처리되며, 답장은 세션으로 바로 전달됩니다. Kilo는 시작할 때 플러그인을 로드하므로, 설치 후 이미 실행 중인 kilo, Kilo Desktop 또는 편집기를 한 번 다시 시작하세요."
        $0.agentHintTrae = "TRAE IDE, SOLO 모드, Agent 윈도우를 위한 훅을 ~/.trae/hooks.json에 기존 훅과 함께 추가합니다. Trae에서 Settings › Hooks › Global을 켜면 Trae가 훅을 실행합니다. 세션에 실행 중인 작업과 Trae가 응답을 기다리는 때가 표시되며, 승인과 질문은 Trae에서 답합니다. TRAE CN을 사용하려면 Hooks 페이지에서 ~/.trae-cn을 추가하세요."
        $0.agentHintTraeCli = "traecli를 위한 훅을 ~/.trae/cli/hooks.json에 기존 훅과 함께 추가합니다. TRAE CLI는 새 훅을 신뢰할지 한 번 묻습니다. Trust all을 선택하고 계속하세요. 세션에 실행 중인 작업과 TRAE CLI가 응답을 기다리는 때가 표시됩니다. 허용과 거부는 아일랜드에서 답하며, 아일랜드는 답할 때까지 TRAE CLI의 요청을 붙잡아 둡니다. 세션을 열면 터미널에서 묻습니다. 질문과 계획은 터미널에서 답하며, 답장도 터미널에 입력됩니다."
        $0.agentHintKiro = "kiro-cli를 위한 아일랜드 전용 훅 파일을 ~/.kiro/hooks에 둡니다. 세션에 실행 중인 작업과 Kiro CLI가 응답을 기다리는 때가 표시됩니다. 허용과 거부는 아일랜드에서 답하며, 아일랜드는 답할 때까지 Kiro의 요청을 붙잡아 둡니다. 세션을 열면 Kiro가 터미널에서 묻고, Terminal, iTerm2, tmux, zellij, WezTerm 또는 kitty에서는 아일랜드가 여전히 키 입력으로 답할 수 있습니다. 답장도 터미널에 입력됩니다."
        $0.agentHintDroid = "droid를 위한 훅을 ~/.factory에 기존 훅과 함께 추가합니다. 세션에 실행 중인 작업과 Factory Droid가 응답을 기다리는 때가 표시됩니다. 허용과 거부, 질문과 스펙은 Terminal, iTerm2, tmux, zellij, WezTerm 또는 kitty에서 터미널에 키를 입력하는 방식으로 아일랜드에서 답합니다. 그 외에는 Factory Droid에서 답합니다. 답장도 터미널에 입력됩니다."
        $0.agentHintHermes = "hermes와 그 터미널 UI, 앱을 위한 훅을 ~/.hermes/config.yaml에 기존 훅과 함께 추가합니다. Hermes는 새 훅마다 허용할지 한 번 묻습니다. 터미널에서 y로 답하거나 hermes --accept-hooks를 한 번 실행하세요. 그 전까지 앱과 게이트웨이는 훅을 건너뜁니다. 터미널 UI, Ink UI, 앱의 허용, 거부와 질문은 아일랜드에서 답합니다. sudo 암호는 여전히 Hermes에서 입력합니다. Telegram, Discord 등에서 답하는 채팅은 표시되지 않습니다."
        $0.hermesOff = "이 옵션을 켜면 아일랜드의 훅이 ~/.hermes/config.yaml에 기존 훅과 함께 추가됩니다. 그러면 Hermes가 각 훅을 실행하기 전에 터미널에서 한 번 묻습니다."
        $0.hermesWaitingFormat = "Hermes가 아직 아일랜드 훅 %d개를 허용하지 않아 건너뜁니다. hermes가 터미널에서 물으면 y로 답하거나 hermes --accept-hooks를 한 번 실행하세요."
        $0.hermesApproved = "Hermes가 아일랜드의 훅을 실행합니다. 아일랜드에서 권한 요청과 질문에 답할 수 있습니다."
        $0.agentHintAntigravity = "Antigravity 앱, IDE, agy를 위한 훅을 ~/.gemini/config/hooks.json에 기존 훅과 함께 추가합니다. 세션에 에이전트가 실행하는 작업이 표시됩니다. 승인은 Antigravity에서 처리하며, 열기를 누르면 Antigravity로 이동합니다."
        $0.stepProject = "프로젝트"
        $0.stepAgent = "에이전트"
        $0.stepOptions = "옵션"
        $0.stepPrompt = "프롬프트"
        $0.stepsLabel = "단계"
        $0.stepLabelFormat = "%2$d단계 중 %1$d단계: %3$@"
        $0.previousStep = "뒤로"
        $0.nextStep = "다음"
        $0.rememberedProject = "지난번과 같은 설정으로 시작합니다. 클릭하면 프롬프트로 이동합니다."
        $0.safeCommands = "안전한 명령"
        $0.safeCommandsHelp = "이 세션에서만 묻지 않고 실행됩니다. 그 밖의 명령은 계속 여기서 묻습니다."
        $0.safeCountOne = "안전한 명령 %d개"
        $0.safeCountFew = "안전한 명령 %d개"
        $0.safeCountMany = "안전한 명령 %d개"
        $0.addCommand = "명령 추가"
        $0.removeCommand = "제거"
        $0.commandRefused = "단순한 명령만 사용할 수 있습니다. 따옴표, ; | & > $ * 는 사용할 수 없습니다."
        $0.replyWarpMultiplexer = "세션이 tmux나 zellij 안에서 실행되면 답장이 Warp에 전달됩니다"
        $0.unsureNotShownFormat = "이 세션의 %@ 탭이 앞에 있는지 확인할 수 없어 아무것도 입력하지 않았습니다"
        $0.unsureSeveralFormat = "이 세션의 탭으로 보이는 %@ 탭이 여러 개라서 아무것도 입력하지 않았습니다"
        $0.unsureTakenFormat = "이 세션의 %@ 탭에서 다른 프로그램이 앞에 실행 중이라 아무것도 입력하지 않았습니다"
        $0.replyJetBrainsBridge = "답장하려면 JetBrains 브리지를 설치하세요"
        $0.replyJetBrainsRestartFormat = "답장하려면 %@을(를) 다시 시작하세요"
        $0.bridgeSettings = "설정"
        $0.jetbrainsTitle = "JetBrains 브리지"
        $0.jetbrainsNone = "JetBrains IDE를 찾을 수 없음"
        $0.jetbrainsHint = "열기를 누르면 모든 JetBrains IDE에서 세션의 프로젝트 윈도우를 찾습니다. 브리지 플러그인이 있으면 터미널 탭도 선택하고 답장을 해당 탭에 입력합니다. IDE는 다시 시작할 때 플러그인을 로드합니다."
        $0.installPlugin = "플러그인 설치"
        $0.updatePlugin = "플러그인 업데이트"
        $0.removeBridge = "제거"
        $0.jetbrainsRestartFormat = "로드하려면 %@을(를) 다시 시작하세요"
        $0.jetbrainsRestartRemovedFormat = "언로드하려면 %@을(를) 다시 시작하세요"
        $0.jetbrainsMissing = "이 Openbar 빌드에는 JetBrains 브리지가 없습니다."
        $0.recentShow = "최근 세션"
        $0.recentBack = "실행 중인 세션"
        $0.recentSearch = "검색"
        $0.recentResume = "이어서 하기"
        $0.recentBackground = "백그라운드에서 이어서 하기"
        $0.recentFork = "포크"
        $0.recentFolder = "폴더 열기"
        $0.recentCopy = "이어서 하기 명령 복사"
        $0.recentCopied = "복사됨"
        $0.recentHide = "숨기기"
        $0.recentHidden = "숨김"
        $0.recentUndo = "실행 취소"
        $0.recentClear = "최근 항목 지우기"
        $0.recentClearConfirmFormat = "%d개 지우기"
        $0.recentEmptyTitle = "최근 세션 없음"
        $0.recentEmptyDetail = "끝난 세션이 여기에 표시됩니다."
        $0.recentNoMatches = "일치 항목 없음"
        $0.recentFinished = "완료"
        $0.recentStopped = "중지됨"
        $0.recentLimit = "한도 도달"
        $0.recentLimitResetsFormat = "한도 초기화: %@"
        $0.recentWorktreeGone = "worktree 제거됨"
        $0.recentRecreate = "다시 만들기"
        $0.recentMainFolder = "기본 폴더"
        $0.recentFolderGone = "폴더가 없습니다"
        $0.recentFailed = "실패했습니다"
        $0.recentMore = "더 보기"
        $0.recentAskPlaceholder = "다음에 무엇을 할까요?"
        $0.recentSetting = "최근 세션"
        $0.recentSettingHelp = "끝난 세션을 이어서 할 수 있도록 보관합니다. 숨기거나 지워도 에이전트 자체 파일은 건드리지 않습니다."
        $0.recentDays = "보관 기간"
        $0.recentDaysOne = "%d일"
        $0.recentDaysFew = "%d일"
        $0.recentDaysMany = "%d일"
        $0.running = "실행 중"
        $0.runningStop = "중지"
        $0.runningStopHold = "길게 눌러 시작한 것까지 함께 중지"
        $0.runningStopFailed = "중지하지 못했습니다. 다시 하려면 길게 누르세요."
        $0.runningOpenPortFormat = "브라우저에서 %@ 열기"
        $0.runningCountFormat = "%d개 실행 중"
        $0.endedMark = "종료됨"
        $0.endedReply = "에이전트가 종료되었습니다. 실행 중으로 남긴 것은 아래에 있습니다."
        $0.runningGuess = "에이전트 아래에 있지 않음: 세션의 폴더와 시작 시간으로 일치시켰습니다. 실행 중인 곳에서 중지하세요."
        $0.asksYou = "질문이 있음"
        $0.shortSummary = "짧은 요약"
        $0.shortSummaryCaption = "끝난 턴마다 한 문장으로 무엇을 했는지, 세션이 무엇을 필요로 하는지 보여 줍니다."
        $0.shortSummaryFound = "있을 때만"
        $0.shortSummaryAsk = "에이전트에게 요청"
        $0.shortSummaryAskCaption = "프롬프트마다 에이전트에게 답변 끝에 Openbar용 한 줄을 써 달라고 요청합니다. 토큰을 조금 쓰며, 그 줄은 터미널에도 보입니다."
        $0.shortSummaryPreviewsFormat = "먼저 ‘%@’을(를) 켜세요."
    }
}
