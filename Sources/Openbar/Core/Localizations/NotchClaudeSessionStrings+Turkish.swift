// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

extension NotchClaudeSessionStrings {
    static let tr = NotchClaudeSessionStrings(
        title: "Oturumlar",
        summary: "Çalışan Claude Code ve Codex oturumları ve her birinin sizden ne beklediği.",
        settingsDescription: "Claude Code ve Codex’in bu Mac’te çalışan her oturum için tuttuğu durumu okur. Önizlemeleri açmadığınız sürece istemler ve yanıtlar okunmaz ve Mac’inizden asla çıkmaz.",
        emptyTitle: "Çalışan oturum yok",
        emptyDetail: "Claude Code veya Codex’i bir terminalde ya da düzenleyicide başlatın, burada görünür.",
        generating: "Çalışıyor",
        runningTool: "Çalıştırıyor",
        waitingPermission: "İzin gerekiyor",
        waitingInput: "Sizi bekliyor",
        finished: "Bitti",
        idle: "Boşta",
        limited: "Sınıra ulaşıldı",
        resumesFormat: "%@ itibarıyla devam eder",
        limitsSetting: "Plan sınırlarını göster",
        limitsSettingHint: "Bir Claude, Codex veya Grok sınırı yaklaştığında onu şeritte gösterir ve sınırında duran bir oturumun ne zaman devam edeceğini söyler. YZ Ajanları bölümü kapalıyken de ada bunun için sınırları okumaya devam eder.",
        allow: "İzin ver",
        alwaysAllow: "Her zaman",
        alwaysOn: "Her zaman: AÇIK",
        alwaysOnHelp: "⌘T. Bu Codex görevinin her isteğine geldiği anda izin verir. Görev bitince kapanır.",
        alwaysOffHelp: "Bu Codex görevinin her isteğine izin veriliyor. Kapatmak için tıklayın.",
        cancelAlways: "İptal",
        cancelAlwaysHelp: "Bu görevin isteklerine kendiliğinden izin vermeyi durdurur.",
        deny: "Reddet",
        plan: "Onaylanacak plan",
        approvePlan: "Onayla",
        keepPlanning: "Planlamaya devam et",
        planAuto: "Otomatik mod",
        planAutoHelp: "Planı onaylar ve otomatik moda geçer; bu modda Claude’un yaptıklarını size sormak yerine bir denetleyici model inceler.",
        planAcceptEdits: "Düzenlemeleri kabul et",
        planAcceptEditsHelp: "Planı onaylar ve Claude’un dosyaları sormadan düzenlemesine izin verir.",
        planBypass: "Bypass",
        planBypassHelp: "Planı onaylar ve bypass permissions moduna geçer, böylece Claude hiçbir şey sormaz.",
        planManual: "Elle",
        planManualHelp: "Planı onaylar ve Claude’un her düzenlemeden önce sormasını sağlar.",
        answerInTerminal: "Bunu terminalde yanıtlayın.",
        question: "Claude soruyor",
        questionCodex: "Codex soruyor",
        pickAny: "Uygun olanların hepsini seçin",
        ownAnswer: "Ya da kendi yanıtınızı yazın…",
        sendAnswer: "Yanıtla",
        skip: "Atla",
        questionHint: "Yanıtınız doğrudan Claude’a gider. Return yazdığınızı gönderir, ⌘N soruyu atlar.",
        questionHintCodex: "Yanıtınız doğrudan Codex oturumuna gider. Return yazdığınızı gönderir, ⌘N soruyu atlar.",
        open: "Aç",
        enlarge: "Büyüt",
        leftRunningFormat: "%d çalışmaya devam ediyor",
        showDetails: "Ayrıntıları göster",
        hideDetails: "Ayrıntıları gizle",
        rename: "Yeniden adlandır",
        renamePlaceholder: "Bu oturuma bir ad verin",
        conversation: "Konuşma",
        noMessages: "Henüz bir şey söylenmedi.",
        answer: "Özet",
        showAllFormat: "Tümünü göster (%d)",
        showLess: "Daha az göster",
        shrink: "Küçült",
        smallerText: "Daha küçük metin",
        largerText: "Daha büyük metin",
        sendShortcut: "⌘↩ gönderir",
        pasteImages: "Görüntü eklemek için ⌘V’ye basın veya sürükleyip bırakın",
        removeImage: "Görüntüyü kaldır",
        imageFormat: "Görüntü %d",
        imageUnavailable: "Görüntü kullanılamıyor",
        send: "Gönder",
        replyPlaceholder: "Claude’a yanıt yazın…",
        replyPlaceholderCodex: "Codex oturumuna yanıt yazın…",
        replyUnavailable: "Yanıtlar bu oturuma henüz ulaşamıyor",
        replyUnavailableFormat: "%@ içinde yanıtlar henüz kullanılamıyor",
        replyKittyRemote: "Yanıtlamak için kitty.conf dosyasında uzaktan denetimi açın",
        openInFormat: "%@ içinde aç",
        replyWhileWaiting: "Önce bekleyen isteme yanıt verin",
        replyWhileDialog: "Önce terminaldeki iletişim kutusunu kapatın",
        tasksFormat: "%1$d/%2$d görev",
        subagents: "Alt ajanlar",
        moreSubagentsFormat: "%d tane daha",
        recentTools: "Son işlemler",
        lastReply: "Son yanıt",
        previewsOff: "Claude’un yazdıklarını görmek için Ayarlar’da önizlemeleri açın.",
        previewsOffCodex: "Codex çıktısını görmek için Ayarlar’da önizlemeleri açın.",
        permissionNotice: "İzin gerekiyor",
        inputNotice: "Sizi bekliyor",
        finishedNotice: "Bitti",
        finishedAfterFormat: "%@ içinde bitti",
        liveActivity: "Oturumları kameranın yanında göster",
        autoExpand: "Bir oturum sizi beklediğinde adayı aç",
        autoExpandHint: "Zaten açık olan bir sayfanın yerini almaz.",
        waitingSound: "Bir oturum beklerken ses çal",
        waitingSoundHint: "Bir oturum izin istediğinde, soru sorduğunda veya bir planı onaylamanızı beklediğinde kısa bir ses çalar. Bir tur yalnızca bittiğinde, ada oturumu zaten gösterirken ve oturumun kendi terminal sekmesi öndeyken sessiz kalır.",
        waitingSoundChoice: "Ses",
        playSound: "Oynat",
        contentPreview: "Önizlemeleri göster",
        contentPreviewHint: "Başlıkları, komutları, dosya adlarını ve konuşmayı gösterir. Bunlar bellekte tutulur ve bu seçeneği kapattığınızda temizlenir.",
        hooksTitle: "Claude Code kancaları",
        hooksHint: "Kancalar sayesinde ada hangi aracın çalıştığını gösterebilir, izin isteklerini ve Claude’un sorularını yanıtlayabilir. Kancalar aşağıdaki her Claude hesabının settings.json dosyasına, sizin kancalarınızın yanına, önce yedek alınarak eklenir. Uygulama çalışmıyorken Claude Code her zamanki gibi terminalde sorar.",
        hooksInstalled: "Yüklü",
        hooksMissing: "Yüklü değil",
        installHooks: "Kancaları Yükle",
        removeHooks: "Kancaları Kaldır",
        hooksFailedFormat: "Ayarlar değiştirilemedi: %@",
        shortcutsHint: "⌘Y izin verir, ⌘N reddeder; başka bir uygulama öndeyken bile.",
        shortcutsHintAlways: "⌘Y izin verir, ⌘T “Her zaman” seçeneğini seçer, ⌘N reddeder; başka bir uygulama öndeyken bile.",
        shortcutsHintPlanFormat: "⌘Y %@ ile onaylar, ⌘N planlamayı sürdürür; başka bir uygulama öndeyken bile.",
        commandCut: "Burada gösterilemeyecek kadar uzun. İzin vermeden önce komutun tamamını açın.",
        commandControls: "Görünmez karakterler içeriyor. İzin vermeden önce bunları görmek için komutun tamamını açın.",
        commandIncomplete: "Ajan komutun tamamını göndermedi, bu yüzden burada izin verilemez. Reddedin ya da ajanda yanıtlayın.",
        commandTooLarge: "Burada açılamayacak kadar büyük, bu yüzden burada izin verilemez. Reddedin ya da ajanda yanıtlayın.",
        commandOpen: "Komutun tamamı. Görünmez karakterler ⟦U+XXXX⟧ olarak gösterilir.",
        showCommand: "Tümünü göster",
        hideCommand: "Gizle",
        openingCommand: "Açılıyor…",
        commandOpenFailed: "Komut açılamadı. “İzin ver” kapalı kalır.",
        shortcutsHintInspect: "⌘N reddeder. Komutun tamamı açılınca “İzin ver” düğmelerden çalışır.",
        shortcutsHintDenyOnly: "⌘N reddeder; başka bir uygulama öndeyken bile.",
        sendFailed: "O terminale ulaşılamadı",
        sendWhileWaiting: "Şu anda bir istemde bekliyor. Önce onu yanıtlayın.",
        sendTypedAsked: "Önce bir şey sormaya başladı. Yazdıklarınız isteminde, gönderilmedi.",
        sendTypedNotSent: "Yazdıklarınız isteminde, ancak Return’e basılamadı.",
        bridgeTitle: "Düzenleyici uzantısı",
        bridgeHint: "VS Code, Cursor, Windsurf veya Antigravity terminalindeki oturumlara verilen yanıtlar, bu uygulamayla gelen küçük bir uzantı üzerinden gider. Uzantı yalnızca siz istediğinizde bir terminal gösterir veya içine yazar.",
        codexHint: "Yüklenecek bir şey yok. Ada, Codex açıkken çalıştırdığı uygulama sunucusuyla konuşur; böylece onaylar ve yanıtlar terminal üzerinden değil, doğrudan Codex’e gider.",
        codexConnected: "Bağlı",
        codexNotRunning: "Codex ile başlar",
        codexNotFound: "Bu Mac’te bulunamadı",
        installBridge: "Uzantıyı Yükle",
        updateBridge: "Uzantıyı Güncelle",
        settingsUnreadable: "settings.json okunamıyor, bu yüzden dokunulmadı",
        settingsBusy: "Claude Code settings.json dosyasını sürekli değiştirdi",
        settingsNoBackup: "settings.json dosyasının bir kopyası alınamadı, bu yüzden dokunulmadı",
        bridgeMissing: "Uzantı uygulamada eksik",
        editorMissingFormat: "%@ yüklü değil",
        bridgePackageFailed: "Uzantı paketlenemedi",
        bridgeRefusedFormat: "%@ uzantıyı reddetti",
        bridgeNoEditors: "Bu Mac’te VS Code, Cursor, Windsurf veya Antigravity yok",
        openFailed: "O pencere bulunamadı",
        backgroundMark: "Arka plan",
        backgroundHelp: "Terminal olmadan arka planda çalışır. “Aç” bir terminal bağlar.",
        backgroundStopped: "Durduruldu",
        backgroundFailed: "Başarısız",
        backgroundNeedsReply: "Yanıt bekliyor",
        logs: "Günlükler",
        logsTitle: "Son çıktı",
        logsEmpty: "Henüz çıktı yok",
        logsGone: "Durdurulan bir oturum çıktı saklamaz. Geri getirmek için açın.",
        stopSession: "Durdur",
        stopConfirm: "Bu oturum durdurulsun mu? Konuşması korunur ve “Aç” onu geri getirir.",
        removeSession: "Kaldır",
        removeConfirm: "Bu oturum kalıcı olarak kaldırılsın mı? Claude Code onu ve güvenliyse worktree’sini siler.",
        keepSession: "Koru",
        replyEnded: "Devam etmek için bu oturumu açın",
        commandFailed: "Claude Code bunu yapamadı",
        newSession: "Yeni oturum",
        chooseFolder: "Klasör",
        browseFolder: "Gözat…",
        noRecentFolders: "Henüz son kullanılan proje yok",
        firstPrompt: "İlk istem (isteğe bağlı)",
        firstPromptRequired: "İlk istem",
        runInBackground: "Arka plan",
        runInTerminal: "Terminal",
        backgroundOffHelp: "Claude Code’da Agent View kapalı, bu yüzden oturumlar yalnızca terminalde başlatılabilir.",
        startSession: "Başlat",
        folderNotTrusted: "Claude Code bu klasöre henüz güvenmiyor. Bir kez terminalde başlatıp evet deyin.",
        folderInUse: "%@ bu klasörü kullanıyor, bu yüzden bu oturum kendi kopyasını alacak.",
        folderInUseHelp: "Kopya bir git worktree’sidir; böylece iki ajan birbirinin dosyalarını değiştirmez. Commit edilmemiş değişiklikler klasörde kalır.",
        ownCopy: "Kendi kopyası",
        folderShared: "Bu oturum klasörü %@ ile paylaşıyor.",
        shareFolder: "Klasörü paylaş",
        separateFolder: "Kopya kullan",
        worktreeFailed: "Worktree oluşturulamadı",
        worktreeMark: "Worktree",
        openWorktree: "Klasörü aç",
        copyBranch: "Dalı kopyala",
        branchCopied: "Kopyalandı",
        removeWorktree: "Worktree’yi kaldır",
        removeWorktreeConfirm: "Bu worktree kaldırılsın mı? Dalı, üzerindeki commit’lerle birlikte kalır.",
        worktreeUnsaved: "Bu worktree’de kaydedilmemiş değişiklikler var. Yine de kaldırılsın mı?",
        removeAnyway: "Yine de kaldır",
        agentPicker: "Ajan",
        modelPicker: "Model",
        defaultModel: "Varsayılan",
        effortPicker: "Efor",
        defaultEffort: "Varsayılan",
        backgroundNeedsPrompt: "Arka planda bir oturum için ilk istem gerekir.",
        codexNotStarted: "Codex’in arka plan sunucusu başlamadı. “Terminal” seçeneğini deneyin.",
        codexFailed: "Codex oturumu başlatamadı",
        background: "Arka planda",
        buddies: "Her oturuma bir arkadaş",
        buddiesHint: "Her oturum ve alt ajan, rastgele giydirilmiş kendi arkadaşını alır: Claude Code için Clawd, Codex için küçük bir robot. Kıyafetini değiştirmek için oturumun sayfasında birine tıklayın.",
        wardrobe: "Gardırop",
        dressUp: "Kıyafeti değiştir",
        dressUpFormat: "Kıyafeti değiştir: %@",
        surpriseMe: "Beni şaşırt",
        ownOutfit: "Orijinal kıyafete dön",
        goToSession: "Oturuma git",
        shellTitle: "Kabuk",
        hatTitle: "Şapka",
        eyewearTitle: "Gözlük ve maskeler",
        extrasTitle: "Ekstralar",
        nothing: "Yok",
        shells: [
            .amber: "Kehribar",
            .clay: "Kil",
            .coral: "Mercan",
            .iris: "İris",
            .midnight: "Gece yarısı",
            .mint: "Nane",
            .moss: "Yosun",
            .orchid: "Orkide",
            .rose: "Gül",
            .sky: "Gök",
            .teal: "Camgöbeği",
        ],
        hats: [
            .beanie: "Bere",
            .beret: "Fransız beresi",
            .bowEars: "Fiyonklu fare kulakları",
            .cap: "Kep",
            .chef: "Aşçı şapkası",
            .crown: "Taç",
            .doomHood: "Doctor Doom başlığı",
            .lokiHorns: "Loki boynuzları",
            .mouseEars: "Fare kulakları",
            .party: "Parti şapkası",
            .propeller: "Pervaneli şapka",
            .sorcererHat: "Büyücü şapkası",
            .santaHat: "Noel Baba şapkası",
            .pirateHat: "Korsan şapkası",
            .cowboyHat: "Kovboy şapkası",
            .graduationCap: "Mezuniyet kepi",
            .halo: "Hale",
            .bunnyEars: "Tavşan kulakları",
            .elfHat: "Elf şapkası",
            .antlers: "Ren geyiği boynuzları",
            .earmuffs: "Kulak ısıtıcısı",
            .treeHat: "Yılbaşı ağacı",
            .snowPile: "Kar yığını",
            .thorHelmet: "Thor miğferi",
            .topHat: "Silindir şapka",
            .wonderTiara: "Wonder Woman tacı",
        ],
        eyewears: [
            .anaglyph: "3D gözlük",
            .batmanMask: "Batman maskesi",
            .blackPantherMask: "Black Panther maskesi",
            .captainMask: "Kaptan Amerika maskesi",
            .daredevilMask: "Daredevil maskesi",
            .deadpoolMask: "Deadpool maskesi",
            .doomMask: "Doctor Doom maskesi",
            .flashMask: "Flash maskesi",
            .glasses: "Gözlük",
            .greenLanternMask: "Yeşil Fener maskesi",
            .ironManMask: "Demir Adam maskesi",
            .monocle: "Monokl",
            .robinMask: "Robin maskesi",
            .heartGlasses: "Kalpli gözlük",
            .catEyeGlasses: "Kedi gözü gözlük",
            .pixelShades: "Piksel güneş gözlüğü",
            .skiGoggles: "Kayak gözlüğü",
            .eyePatch: "Göz bandı",
            .redNose: "Kırmızı burun",
            .whiteBeard: "Beyaz sakal",
            .round: "Yuvarlak gözlük",
            .shades: "Güneş gözlüğü",
            .spiderManMask: "Örümcek Adam maskesi",
            .starLordMask: "Star-Lord maskesi",
            .venomMask: "Venom maskesi",
            .wolverineMask: "Wolverine maskesi",
        ],
        extras: [
            .aquamanTrident: "Aquaman üç dişli mızrağı",
            .batarang: "Batman batarangı",
            .batmanCape: "Batman pelerini",
            .bow: "Fiyonk",
            .bowTie: "Papyon",
            .captainShield: "Kaptan Amerika kalkanı",
            .coffee: "Kahve",
            .doomCape: "Doctor Doom pelerini",
            .fairyWand: "Peri asası",
            .flashEmblem: "Flash şimşeği",
            .flower: "Çiçek",
            .hawkeyeBow: "Hawkeye yayı",
            .headphones: "Kulaklık",
            .ironReactor: "Demir Adam ark reaktörü",
            .lanternEmblem: "Yeşil Fener amblemi",
            .lanternRing: "Yeşil Fener yüzüğü",
            .magicLamp: "Sihirli lamba",
            .balloon: "Balon",
            .iceCream: "Dondurma",
            .candyCane: "Baston şeker",
            .lollipop: "Lolipop",
            .giftBox: "Hediye kutusu",
            .pizza: "Pizza dilimi",
            .stringLights: "Işık dizisi",
            .cocoa: "Sıcak çikolata",
            .snowball: "Kartopu",
            .sparkler: "Maytap",
            .mjolnir: "Thor / Mjolnir",
            .scarf: "Atkı",
            .strangeCape: "Doctor Strange pelerini",
            .strangeSpell: "Doctor Strange büyüsü",
            .supermanCape: "Superman pelerini",
            .supermanEmblem: "Superman amblemi",
            .thorCape: "Thor pelerini",
            .webShooter: "Örümcek Adam ağı",
            .wolverineClaws: "Wolverine pençeleri",
        ]
    ).with {
        $0.language = .tr
        $0.progressStyle = "Görev ilerlemesi"
        $0.progressStyleHint = "Bir oturumun görev listesinin satırında nasıl görüneceği."
        $0.progressRing = "Halka"
        $0.progressDots = "Noktalar"
        $0.progressBar = "Çubuk"
        $0.awayCard = "Siz yokken"
        $0.awayCardHint = "Kilit ekranından ya da bir moladan dönünce tek bir kart oturumlarınızın ne yaptığını gösterir."
        $0.awayMinutes = "Mola sayılma süresi"
        $0.autoExpandOpeningHint = "Bu kapalıyken oturumlar, “Siz yokken” kartı dahil, yalnızca bir bildirim gösterir. Bildirime tıkladığınızda ada açılır."
        $0.contextUse = "Bağlam kullanımını göster"
        $0.contextUseHint = "Her oturumdaki küçük bir halka konuşmanın ne kadar dolduğunu gösterir ve ajan onu sıkıştırmadan önce sırasıyla sarıya ve kırmızıya döner."
        $0.contextLabel = "Bağlam"
        $0.contextFullFormat = "Bağlam %%%d dolu"
        $0.contextSoonFormat = "%@ bu konuşmayı yakında sıkıştıracak"
        $0.compactedAtFormat = "Sıkıştırıldı: %@"
        $0.teamTitle = "Ekip"
        $0.teamTasksTitle = "Görevler"
        $0.teamWorking = "Çalışıyor"
        $0.teamIdle = "Boşta"
        $0.teamWaiting = "Sizi bekliyor"
        $0.teamFailed = "Başarısız"
        $0.teamShutDown = "Kapandı"
        $0.teamTasksFormat = "Ekip · %1$d/%2$d görev"
        $0.teamMembersOne = "Ekip · %d ekip arkadaşı"
        $0.teamMembersFew = "Ekip · %d ekip arkadaşı"
        $0.teamMembersMany = "Ekip · %d ekip arkadaşı"
        $0.teamAsksFormat = "%@ kullanmak istiyor"
        $0.teamFailedDetail = "Bir hatada durdu"
        $0.teamShutDownDetail = "Ekipten ayrıldı"
        $0.teamFree = "Görev bekliyor"
        $0.teamBusy = "Meşgul"
        $0.teamAskerAfter = " soruyor"
        $0.teamWantsToRunFormat = "%1$@ şunu çalıştırmak istiyor: %2$@"
        $0.teamAnswerInLead = "Liderin terminalinde yanıtlayın."
        $0.teamReplyLeadOnly = "Liderin içindeki bir ekip arkadaşına ulaşmak için lidere yanıt verin."
        $0.teamReplyToFormat = "%@ için yanıt yazın…"
        $0.teamOpenPaneFormat = "%@ bölmesini aç"
        $0.teamReplyFailed = "Bölmesine ulaşılamadı"
        $0.teamUnowned = "Henüz kimse"
        $0.teamSend = "Gönder"
        $0.hooksTeamEvents = "Ajan ekiplerini de dinler: TeammateIdle, TaskCreated ve TaskCompleted. Openbar her birinin geçmesine izin verir."
        $0.stop = "Durdur"
        $0.stopHold = "Bu turu durdurmak için basılı tutun"
        $0.stoppedByYou = "Siz durdurdunuz"
        $0.compact = "Sıkıştır"
        $0.compactInstructions = "Özette neler kalsın (isteğe bağlı)"
        $0.stopFailed = "Ulaşılamadı. Bunu terminalinde yapın."
        $0.stopInTerminal = "Terminalinde durdurun"
        $0.quietMenu = "Sessize al veya gizle"
        $0.quietMute = "Sessize al"
        $0.quietUnmute = "Sesi aç"
        $0.quietHide = "Gizle"
        $0.quietUnhide = "Yeniden göster"
        $0.quietMuteFolder = "Bu klasörü sessize al"
        $0.quietUnmuteFolder = "Bu klasörün sesini aç"
        $0.quietHideFolder = "Bu klasörü gizle"
        $0.quietUnhideFolder = "Bu klasörü gizlemeyi bırak"
        $0.quietMuted = "Sessize alındı"
        $0.quietMutedByFolder = "Klasörüyle birlikte sessize alındı"
        $0.quietHidden = "Gizlendi"
        $0.quietShowHidden = "Göster"
        $0.quietHideAgain = "Yeniden gizle"
        $0.quietHiddenCountFormat = "%d gizli"
        $0.noticeFromFormat = "%@ bildirimi"
        $0.questionFromFormat = "%@ sorusu"
        $0.noticeNow = "şimdi"
        $0.noticeDismiss = "Kapat"
        $0.noticeYes = "Evet"
        $0.noticeNo = "Hayır"
        $0.noticeLeftFormat = "%@ kaldı"
        $0.cliTitle = "Komut satırı aracı"
        $0.cliCaption = "Betikler ve ajanlar openbar notify, openbar ask ve openbar mcp ile burada bildirim gönderebilir ve soru sorabilir."
        $0.cliInstall = "Yükle"
        $0.cliUninstall = "Kaldır"
        $0.cliNotInstalled = "Yüklü değil"
        $0.cliInstalledFormat = "Yüklendiği yer: %@"
        $0.cliOccupiedFormat = "%@ konumunda zaten başka bir şey var"
        $0.cliCancelled = "İptal edildi"
        $0.cliFailedFormat = "Yapılamadı: %@"
        $0.cliMissing = "Openbar’in bu kopyasında komut satırı aracı yok."
        $0.cliDocs = "Nasıl çalışır"
        $0.quietFolders = "Sessize alınan ve gizlenen klasörler"
        $0.quietFoldersCaption = "Bir klasör, alt klasörlerini ve git worktree’lerini de kapsar. Sessize alınan oturumlar listede kalır ama ses, ada veya hatırlatma olmaz. Gizlenenler listeden çıkar ve izin istekleri terminale gider."
        $0.quietFoldersEmpty = "Henüz klasör yok. Bir oturumun menüsünde “Bu klasörü sessize al” seçeneğini kullanın ya da aşağıdan bir klasör ekleyin."
        $0.quietAddFolder = "Klasör Ekle…"
        $0.quietRemove = "Klasörü kaldır"
        $0.quietHours = "Sessiz saatler"
        $0.quietHoursCaption = "Ses çıkmaz ve ada kendiliğinden açılmaz. Oturumlar listede güncellenmeye devam eder, hatırlatmalar bekler."
        $0.quietFrom = "Başlangıç"
        $0.quietTo = "Bitiş"
        $0.quietDays = "Günler"
        $0.quietAsksThrough = "İzin isteklerini geçir"
        $0.quietAsksThroughCaption = "Sizi bekleyen bir ajan yine de adayı açar. Biten turlar ve sorular sessiz kalır."
        $0.quietFocus = "Odak açıkken de"
        $0.quietFocusCaption = "Hatırlatmalarla aynı algılamayı kullanır. Erişilebilirlik izni olmadan yalnızca zamanlama dikkate alınır."
        $0.detachedAttach = "Bağla"
        $0.detachedMark = "ayrık"
        $0.detachedHelpFormat = "Bu %@ oturumunu gösteren bir terminal yok. “Bağla” onu yeni bir pencerede açar."
        $0.attachFailed = "Terminal açılamadı"
        $0.inMultiplexerFormat = "Bir %@ bölmesinde"
        $0.awayWaiting = "sizi bekliyor"
        $0.awayError = "bir hatada durdu"
        $0.awayLimited = "sınıra ulaştı"
        $0.awayFinished = "bitti"
        $0.awayWorking = "hâlâ çalışıyor"
        $0.awayClose = "Kapat"
        $0.minutesFormat = "%d dk"
        $0.hoursMinutesFormat = "%1$d sa %2$d dk"
        $0.awayFilesFormat = "%d dosya değişti"
        $0.handoff = "Devir"
        $0.handoffWholeSession = "Tüm oturum"
        $0.handoffNothingChecked = "Hiçbir şey denetlenmedi"
        $0.handoffTurnChanges = "Bu turdaki değişiklikler"
        $0.handoffBack = "Geri"
        $0.handoffOpenTask = "Henüz bitmemiş bir görev"
        $0.handoffPassed = "geçti"
        $0.handoffFailed = "başarısız"
        $0.handoffUnknown = "çalıştı, sonuç bilinmiyor"
        $0.handoffRunning = "çalışıyor"
        $0.handoffFilesOne = "%d dosya"
        $0.handoffFilesFew = "%d dosya"
        $0.handoffFilesMany = "%d dosya"
        $0.handoffOpenFormat = "%d açık"
        $0.checkTests = "Testler"
        $0.checkBuild = "Derleme"
        $0.checkLint = "Lint"
        $0.checkTypecheck = "Tip denetimi"
        $0.checkFormat = "Biçimlendirme"
        $0.handoffCheckFailedFormat = "%@ başarısız"
        $0.groupSessions = "Oturumları grupla"
        $0.groupNone = "Tek liste"
        $0.groupByProject = "Projeye göre"
        $0.groupByAgent = "Ajana göre"
        $0.groupingSetting = "Listeyi grupla"
        $0.groupingSettingHint = "Bir projenin ya da bir ajanın oturumları, katlayabileceğiniz bir başlık altında bir arada durur."
        $0.groupFolded = "Katlı"
        $0.groupOpen = "Açık"
        $0.groupOpenHint = "Oturumlarını gösterir."
        $0.groupFoldHint = "Oturumlarını gizler."
        $0.groupCountFormat = "Oturumlar: %d"
        $0.groupWaitingFormat = "Sizi bekleyen: %d"
        $0.remindersSetting = "Hatırlat"
        $0.remindersSettingHint = "Bir oturum beklerken kimse ilgilenmezse ada yeniden onu açar ve sesini çalar. Kendi terminal sekmesi öndeyken veya ekran kilitliyken hatırlatmaz."
        $0.remindPermission = "Yanıtlanmamış izin"
        $0.remindQuestion = "Yanıtlanmamış soru"
        $0.remindFinished = "Kimsenin bakmadığı biten tur"
        $0.remindAfter = "Şu süreden sonra hatırlat"
        $0.remindEvery = "Yeniden hatırlat"
        $0.remindOnce = "Bir kez"
        $0.remindEveryFormat = "Her %d dk"
        $0.remindDuringFocus = "Odak sırasında da"
        $0.remindDuringFocusHint = "Odak veya Rahatsız Etme açıkken de hatırlatır. Aksi halde hatırlatma bunlar bitene kadar bekler."
        $0.reminderStill = "Hâlâ bekliyor"
        $0.reminderTitleFormat = "%d oturum bekliyor"
        $0.placementSetting = "Oturumların gösterileceği yer"
        $0.placementSettingHint = "Oturumlar adada, kendi menü çubuğu simgesinin altındaki bir panelde ya da ikisinde birden görünür. Menü çubuğu, ada kapalıyken de çalışır."
        $0.placementIsland = "Ada"
        $0.placementMenuBar = "Menü çubuğu"
        $0.placementBoth = "İkisi de"
        $0.menuBarOpens = "Bir oturum sizi beklediğinde paneli aç"
        $0.menuBarOpensHint = "Ada gibi yalnızca siz masaüstündeyken ya da Openbar’deyken açılır. Aksi halde simge yanıp söner ve istek bekler."
        $0.menuBarItemName = "Openbar Oturumları"
        $0.menuBarWaitingNone = "Sizi bekleyen bir şey yok"
        $0.menuBarWaitingOne = "%d oturum sizi bekliyor"
        $0.menuBarWaitingFew = "%d oturum sizi bekliyor"
        $0.menuBarWaitingMany = "%d oturum sizi bekliyor"
        $0.menuBarOpenSessions = "Oturumları Aç"
        $0.menuBarOpenAsk = "Aç"
        $0.menuBarSettings = "Oturum Ayarları…"
        $0.menuBarAsksAction = "Bekleyen istekleri göster"
        $0.menuBarAnnouncementFormat = "%@ sizi bekliyor"
        $0.queueTitleFormat = "%d bekliyor"
        $0.allowAll = "Tümüne izin ver"
        $0.allowAllHelp = "Güvenli görünen isteklere izin verir. Diğerleri sizin için burada kalır."
        $0.batchApprovals = "Son toplu onaylar"
        $0.batchApprovalsHint = "Kuyrukta “Tümüne izin ver” ile geçen her istek, en yenisi önce olmak üzere, komutunun veya dosya yollarının tamamıyla. Tek tek izin verdiğiniz istekler listelenmez. Son 500 istek bu Mac’te kalır."
        $0.batchApprovalsEmpty = "Henüz “Tümüne izin ver” ile geçen bir şey yok."
        $0.batchApprovalsClear = "Temizle"
        $0.batchApprovalsCountFormat = "%d izin verildi"
        $0.queueHeldBackFormat = "Size kalan: %d"
        $0.queueReview = "İncele"
        $0.queueOpenHelp = "Bu isteği oturumunun sayfasında aç"
        $0.riskUnassessed = "Henüz denetlenmedi"
        $0.riskRule = "Ayarlarınız önce sorulmasını istiyor"
        $0.riskDeletes = "Dosya siler"
        $0.riskOutside = "Proje dışında"
        $0.riskNetwork = "Ağı kullanır"
        $0.riskSystem = "Sistemi değiştirir"
        $0.riskRunsCode = "Kendi derlediği kodu çalıştırır"
        $0.riskUnfamiliar = "Tanınmayan araç"
        $0.autoMark = "otomatik"
        $0.autoMarkHelpCodex = "Codex burada onaylar kapalı çalışıyor. Ada izin isteklerini geçirir ve sorularını yine size getirir."
        $0.autoMarkHelpClaude = "Claude Code burada bypass permissions ile çalışıyor. Ada izin isteklerini geçirir ve sorularını yine size getirir."
        $0.letThroughTitle = "Geçirilenler"
        $0.letThroughAlways = "Her zaman devam et"
        $0.moreLetThroughFormat = "%d tane daha"
        $0.rulesTitle = "Kurallar"
        $0.rulesCaption = "Herhangi bir ajanın isteğine, kart görünmeden izin ver, sor ya da reddet. Reddet, İzin ver’den önce gelir; zincirlenmiş veya yönlendirilmiş bir komut İzin ver’e asla uymaz. Kurallar Openbar’da kalır ve hiçbir ajanın ayarlarını değiştirmez."
        $0.rulesEmpty = "Henüz kural yok."
        $0.ruleNew = "Yeni kural"
        $0.ruleAdd = "Kural ekle"
        $0.ruleRemove = "Kuralı kaldır"
        $0.ruleFolder = "Klasör"
        $0.ruleAgents = "Ajanlar"
        $0.ruleAllProjects = "Tüm projeler"
        $0.ruleAllAgents = "Tüm ajanlar"
        $0.ruleOutside = "Yalnızca proje dışı"
        $0.ruleRefused = "Yalnızca düz sözcükler: ; | & > < $, tırnak veya parantez olmaz."
        $0.ruleActionLabel = "Eylem"
        $0.ruleWhat = "Eşleşen"
        $0.makeRule = "Kural oluştur…"
        $0.byRuleTitle = "Kurala göre"
        $0.ruleAllow = "İzin ver"
        $0.ruleAsk = "Sor"
        $0.ruleDeny = "Reddet"
        $0.ruleCommand = "Komut"
        $0.ruleEdit = "Dosya düzenleme"
        $0.ruleTool = "Araç"
        $0.rulePatternCommand = "İlk sözcükler, örn. npm test"
        $0.rulePatternEdit = "Dosya veya klasör, örn. src ya da *.env"
        $0.rulePatternTool = "Araç adı, örn. WebFetch"
        $0.allowedByRuleFormat = "Kuralla izin verildi: %@"
        $0.deniedByRuleFormat = "Kuralla reddedildi: %@"
        $0.continueAtFormat = "%@ itibarıyla devam et"
        $0.continueTitle = "Limitten sonra devam et"
        $0.continueSwitch = "Kendiliğinden devam et"
        $0.continueInFormat = "%@ içinde devam eder"
        $0.continueSending = "Devam ediliyor…"
        $0.continuedFormat = "%@ itibarıyla devam etti."
        $0.continuedLateFormat = "Geç devam etti, %@: sıfırlamada bilgisayar uykudaydı."
        $0.continueGaveUp = "Hemen yine limite takıldı, Openbar denemeyi bıraktı."
        $0.continueFailed = "Openbar oturuma yazamadı."
        $0.continueAfterLimitSetting = "Limit sıfırlanınca devam et"
        $0.continueAfterLimitCaption = "Bir oturum plan limitinde durduğunda Openbar, limit sıfırlandıktan bir dakika sonra ona bir yanıt yazar."
        $0.continueAfterLimitOff = "Kapalı"
        $0.continueAfterLimitAsk = "Her oturumda sor"
        $0.continueAfterLimitAlways = "Her zaman"
        $0.continueAfterLimitText = "Yanıt"
        $0.continueAfterLimitTextCaption = "Openbar’ın oturuma yazdığı metin."
        $0.laterStartNow = "Şimdi başlat"
        $0.laterStartAt = "Şu saatte başlat…"
        $0.laterToday = "Bugün"
        $0.laterTomorrow = "Yarın"
        $0.laterLimitReset = "Limitim sıfırlandığında"
        $0.laterHour = "Saat"
        $0.laterMinute = "Dakika"
        $0.laterScheduleFormat = "%@ saatinde başlat"
        $0.laterCancel = "İptal"
        $0.laterPast = "O saat çoktan geçti."
        $0.laterFull = "Openbar daha fazla oturum planlayamaz."
        $0.scheduledTitle = "Planlanan"
        $0.scheduledInFormat = "%@ sonra"
        $0.scheduledAtResetFormat = "Limit sıfırlandığında, %@"
        $0.scheduledMissedFormat = "%@ saatinde kaçırıldı"
        $0.scheduledMissedHelp = "O saatte Openbar kapalıydı ya da bilgisayar uykudaydı."
        $0.scheduledFailedFormat = "Başlamadı: %@"
        $0.scheduledStarting = "Başlatılıyor…"
        $0.scheduledNoPrompt = "İlk istem yok"
        $0.scheduledEdit = "Düzenle"
        $0.scheduledSkip = "Atla"
        $0.scheduledSave = "Kaydet"
        $0.scheduledCountFormat = "%@ planlandı"
        $0.worktreeCopyFiles = "Kopyalanan dosyalar"
        $0.worktreeCopyFilesHelp = "Bu deponun her yeni worktree’si bu yok sayılan dosyaların bir kopyasını alır."
        $0.worktreeCopyFilesNone = ".env gibi yok sayılan dosyalar siz eklemedikçe worktree’ye girmez."
        $0.worktreeCopyFilesNoMatch = "Bu kalıplara uyan yok sayılan dosya yok."
        $0.worktreeCopyShared = "Depodaki .worktreeinclude dosyasından"
        $0.worktreeCopyAdd = "Dosya veya kalıp ekle"
        $0.worktreeCopyRemoveFormat = "%@ kopyalanmasın"
        $0.worktreeCopyRefused = "Deponun içinde bir yol veya kalıp kullanın."
        $0.worktreeSetupCommand = "Kurulum komutu"
        $0.worktreeSetupCommandHelp = "Aracı başlamadan önce her yeni worktree’de çalışır."
        $0.worktreeSetupFromFormat = "Öneren: %@"
        $0.worktreeSetupClaudeHook = "Claude Code’un worktree’lerini burada bir WorktreeCreate hook’u oluşturuyor, bu yüzden bu ayarlar geçerli değil."
        $0.worktreeSettingUpTitle = "Hazırlanıyor"
        $0.worktreeSettingUpFormat = "Hazırlanıyor: %@"
        $0.worktreeSetupFailedCodeFormat = "Kurulum %@ koduyla başarısız oldu"
        $0.worktreeSetupFailed = "Kurulum erken durdu"
        $0.worktreeSetupNotRun = "Kurulum komutu başlatılamadı"
        $0.worktreeSetupInterrupted = "Openbar kurulum sırasında kapandı"
        $0.worktreeSetupCopyFailed = "Bazı dosyalar kopyalanamadı"
        $0.worktreeSetupStartAnyway = "Yine de başlat"
        $0.worktreeSetupTryAgain = "Yeniden dene"
        $0.worktreeSetupCopiedFormat = "Kopyalandı: %@"
        $0.worktreeSetupMissedFormat = "Kopyalanmadı: %@"
        $0.worktreeSetupOutput = "Kurulum çıktısı"
        $0.sendWhenDone = "Bitince gönder"
        $0.queuedTitle = "Bitince gider"
        $0.queuedSending = "Gönderiliyor…"
        $0.queuedRemove = "Kaldır"
        $0.unsentTitle = "Gönderilmemiş istemler"
        $0.unsentEnded = "Oturumu, gönderilmeden önce sona erdi."
        $0.unsentFailed = "Openbar gönderemedi."
        $0.unsentCopy = "Kopyala"
        $0.unsentCopied = "Kopyalandı"
        $0.autoModeSetting = "Otomatik moddaki oturumlar adayı beklemeden çalışsın"
        $0.autoModeSettingHint = "Ajanının sormayan modunda başlatılan bir oturum adada hiç beklemez: bypass permissions ile Claude Code, onaylar kapalı (yolo) Codex, always-approve ile Grok CLI. İstekleri hemen yürütülür ve sayfasında listelenir. Sorular yine size gelir."
        $0.alwaysProceedSetting = "Her zaman devam et"
        $0.alwaysProceedSettingHint = "Ada, seçtiğiniz ajanların her izin isteğine, hangi modda olursa olsun, sormadan izin verir. Sorular yine size gelir."
        $0.alwaysProceedConfirmTitleFormat = "%@ için her zaman devam edilsin mi?"
        $0.alwaysProceedConfirmMessageFormat = "Ada, %@ ajanının istediği her komuta ve dosya değişikliğine, her oturumda ve her modda, önce size göstermeden izin verecek. Buna dosya silmek ve ağa erişmek de dahildir. Sorular yine size gelir ve izin verilen her istek oturumun sayfasında listelenir."
        $0.alwaysProceedConfirm = "Her zaman devam et"
        $0.cancel = "İptal"
        $0.alwaysProceedOnWarning = "Açık: bu ajanın istekleri sormadan onaylanıyor."
        $0.waitingMinutesFormat = "%d dk bekliyor"
        $0.waitingHoursMinutesFormat = "%1$d sa %2$d dk bekliyor"
        $0.diffNewFile = "Yeni dosya"
        $0.diffDeletedFile = "Dosyayı siler"
        $0.diffReplacesFile = "Dosyanın tamamını değiştirir"
        $0.diffNewCell = "Yeni hücre"
        $0.diffDeletedCell = "Hücreyi siler"
        $0.diffEveryMatch = "Her eşleşme"
        $0.diffCellFormat = "Hücre %@"
        $0.diffPlacesFormat = "%d yerde"
        $0.diffMovesToFormat = "Şuraya taşınır: %@"
        $0.diffMoreLinesOne = "… %d satır daha"
        $0.diffMoreLinesFew = "… %d satır daha"
        $0.diffMoreLinesMany = "… %d satır daha"
        $0.diffHiddenLinesOne = "%d değişmeyen satır"
        $0.diffHiddenLinesFew = "%d değişmeyen satır"
        $0.diffHiddenLinesMany = "%d değişmeyen satır"
        $0.diffShowLine = "Satırı göster"
        $0.diffShowAllOne = "%d satırın tümünü göster"
        $0.diffShowAllFew = "%d satırın tümünü göster"
        $0.diffShowAllMany = "%d satırın tümünü göster"
        $0.diffShowBelowFormat = "Aşağıda %d satır daha göster"
        $0.diffShowAboveFormat = "Yukarıda %d satır daha göster"
        $0.diffCountsFormat = "%1$d eklendi, %2$d silindi"
        $0.diffAdded = "Eklendi"
        $0.diffRemoved = "Silindi"
        $0.diffUnchanged = "Değişmedi"
        $0.diffLineFormat = "%1$@, satır %2$d"
        $0.answerInAgentFormat = "Bunu %@ içinde yanıtlayın."
        $0.onlyAgentAnswersFormat = "Bunu yalnızca %@ yanıtlayabilir."
        $0.originHelpCowork = "Claude Desktop’ta bir Cowork oturumu"
        $0.originHelpDesktop = "Claude Desktop’un Code sekmesindeki bir oturum"
        $0.claudeDesktopCodeTab = "Code sekmesi oturumları"
        $0.claudeDesktopCodeTabHint = "Claude Desktop’un Code sekmesindeki oturumlar, Desktop etiketiyle. Claude Code’un kancaları üzerinden geldikleri için izinler adada yanıtlanabilir."
        $0.claudeDesktopCowork = "Cowork oturumlarını oku"
        $0.claudeDesktopCoworkHint = "Claude Desktop’un Cowork için tuttuğu oturum dosyalarını değiştirmeden okur ve son birkaç dakikada etkin olan oturumları listeler. Cowork yalnızca Claude Desktop’ta soru sorar ve yanıt alır."
        $0.replyInAgentFormat = "%@ içinde yanıtlayın"
        $0.agentHooksOutdated = "Güncelleme gerekiyor"
        $0.tryAgain = "Yeniden Dene"
        $0.agentOff = "Kapalı"
        $0.agentTurningOff = "Kapatılıyor…"
        $0.agentConnected = "Bağlı"
        $0.agentConnectedNotFound = "Bağlı, bu Mac’te bulunamadı"
        $0.agentUpdating = "Güncelleniyor…"
        $0.agentConnecting = "Bağlanıyor…"
        $0.opensInTerminalFormat = "%@ ilk isteminizle birlikte bir terminalde açılır."
        $0.agentHooksUnreadable = "Ayarları okunamadı"
        $0.agentsTitle = "Diğer ajanlar"
        $0.agentsHint = "Bu Mac’te yüklü her ajan ayrı ayrı bağlanır: ada, yedek aldıktan sonra kancalarını veya eklentisini sizinkilerin yanına ekler. Bir ajanı kapatmak yalnızca adanın eklediklerini kaldırır."
        $0.agentHintGemini = "~/.gemini/settings.json içinde, sizinkilerin yanında kancalar. Oturumlar neyin çalıştığını gösterir ve Gemini CLI sizi beklediğinde bunu belirtir. “İzin ver”, “Her zaman” ve “Reddet”, terminalinin izin verdiği yerlerde isteminin tuşlarına basar (Gemini CLI 0.66 veya üstü); diğer yerlerde Gemini CLI içinde yanıtlarsınız. Yanıtlar terminaline yazılır."
        $0.agentHintCopilot = "~/.copilot/hooks içinde adanın kendine ait bir kanca dosyası. Oturumlar neyin çalıştığını gösterir ve Copilot CLI sizi beklediğinde bunu belirtir. “İzin ver”, “Her zaman” ve “Reddet”, terminalinin izin verdiği yerlerde isteminin tuşlarına basar (Copilot CLI 1.0.105 veya üstü); diğer yerlerde Copilot CLI içinde yanıtlarsınız. Yanıtlar terminaline yazılır."
        $0.agentHintOpenCode = "~/.config/opencode/plugins içinde adanın kendine ait bir eklenti. Her oturumun ne yaptığını gösterir; OpenCode’un izin isteklerine adadan izin vermenizi veya bunları reddetmenizi ve yanıt göndermenizi sağlar."
        $0.agentHintCursor = "~/.cursor/hooks.json içinde, sizinkilerin yanında, Cursor’ın ajanı ve cursor-agent için kancalar. Onaylar Cursor’da kalır; “Aç” sizi oraya götürür."
        $0.agentHintPi = "~/.pi/agent/extensions içinde adanın kendine ait bir uzantı. Her oturumun ne yaptığını gösterir ve adadan yanıt gönderir; Pi izin sormaz ve başka bir uzantının açtığı iletişim kutusu Pi içinde yanıtlanır."
        $0.agentHintVibe = "~/.vibe/hooks.toml içinde, sizinkilerden sonra kancalar. Oturumlar neyin çalıştığını gösterir ve Mistral Vibe sizi beklediğinde bunu belirtir. “Yeni oturum” ile başlatılanların onayları ve soruları Vibe uygulama sunucusu üzerinden burada yanıtlanır; kendi başlattıklarınız terminalde yanıtlanır ve yanıtlar oraya yazılır."
        $0.agentHintDevin = "~/.config/devin/config.json içinde, sizinkilerin yanında kancalar. Oturumlar neyin çalıştığını gösterir ve Devin CLI sizi beklediğinde bunu belirtir; izin isteklerini terminalde yanıtlarsınız ve yanıtlar oraya yazılır."
        $0.agentHintGrok = "~/.grok/hooks içinde adanın kendine ait bir dosyada kancalar. Oturumlar neyin çalıştığını gösterir ve Grok CLI sizi beklediğinde bunu belirtir. “İzin ver” ve “Reddet”, Terminal, iTerm2, tmux, zellij, WezTerm veya kitty içinde isteminde Return ya da Ctrl-C tuşuna basar; diğer yerlerde Grok CLI içinde yanıtlarsınız. Soruları orada yanıtlanır ve yanıtlar terminaline yazılır."
        $0.agentHintZCode = "~/.zcode/cli/config.json içinde, sizinkilerin yanında, zcode ve ZCode uygulaması için kancalar. Oturumlar neyin çalıştığını gösterir ve ZCode sizi beklediğinde bunu belirtir. “İzin ver”, “Reddet” ve soruları burada ya da ZCode içinde, hangisi önce gelirse orada yanıtlanır; yanıtlar bir zcode oturumunun terminaline yazılır."
        $0.agentHintQwen = "~/.qwen/settings.json içinde, sizinkilerin yanında, qwen için kancalar. Oturumlar neyin çalıştığını gösterir ve Qwen Code sizi beklediğinde bunu belirtir. “İzin ver” ve “Reddet” adada yanıtlanır; ada, siz yanıtlayana kadar Qwen Code isteğini bekletir: bunun yerine Qwen Code içinde yanıtlamak için “Aç” düğmesine basın. Soruları ve planları da terminaline yazılan tuşlarla adada yanıtlanır; yanıtlar da oraya yazılır."
        $0.agentInEditorFormat = "%2$@ içindeki %1$@"
        $0.agentHintCline = "Cline’a hiçbir şey eklenmez: ada, Cline’ın ~/.cline içinde tuttuğu oturumları VS Code’dan (ve onun üzerine kurulu düzenleyicilerden) ve cline komutundan okur. CLI sürümünde “Onayla”, “Reddet” ve soruları, terminaline yazılan tuşlarla ya da Cline’ın hub’ı üzerinden adada yanıtlanır; yanıtlar da aynı yolla gider. Uzantı kendi panelinde sorar; “Aç” sizi oraya götürür."
        $0.agentHintKimi = "~/.kimi-code/config.toml içinde, sizinkilerin yanında, kimi, kimi web ve Kimi Code uygulaması için kancalar. Oturumlar neyin çalıştığını gösterir ve Kimi Code sizi beklediğinde bunu belirtir. “İzin ver”, “Her zaman”, “Reddet”, soruları ve planları adada yanıtlanır: Terminal, iTerm2, tmux, zellij, WezTerm veya kitty içinde terminaline yazılan tuşlarla, kimi web ile uygulamada ise Kimi’nin kendi sunucusu üzerinden. Yanıtlar da aynı yolla gider. VS Code için Kimi Code kendi panelinde sorar; “Aç” sizi oraya götürür."
        $0.agentHintGoose = "Goose’a hiçbir şey eklenmez: ada, Goose’un ~/.local/share/goose içinde tuttuğu oturumları okur: goose session, goose run, masaüstü uygulaması ve düzenleyicinizdeki goose acp. CLI sürümünde “İzin ver”, “Her zaman” ve “Reddet”, terminaline yazılan tuşlarla adada yanıtlanır; yanıtlar da aynı yolla gider. Masaüstü uygulaması ve düzenleyiciler kendi pencerelerinde sorar; “Aç” sizi oraya götürür."
        $0.agentHintOpenClaw = "~/.openclaw/extensions içinde adanın kendine ait bir eklenti; openclaw.json içinde sizin ayarlarınızın yanında açılır. openclaw tui, Control UI ve sohbet uygulamalarınızdan gelen oturumlar neyin çalıştığını gösterir ve OpenClaw sizi beklediğinde bunu belirtir. OpenClaw’un exec onaylarını açtığınızda, sorduğu komutlar için “İzin ver”, “Her zaman” ve “Reddet” adada yanıtlanır; yanıtlar doğrudan oturuma gider."
        $0.agentHintAider = "Aider’a hiçbir şey eklenmez: ada aider sürecini bulur, sohbet geçmişini ve terminalini okur. Evet/hayır soruları, adanın soruyu ekrandan okuyabildiği Terminal, iTerm2, tmux, WezTerm veya kitty içinde terminaline yazılan tuşlarla adada yanıtlanır; diğer yerlerde Aider içinde yanıtlarsınız. Yanıtlar da oraya yazılır."
        $0.agentHintAmp = "~/.config/amp/plugins içinde adanın kendine ait bir eklenti; amp ve Amp konuşmalarınızı yürüten runner’lar için. Konuşmalar neyin çalıştığını gösterir ve Amp sizi beklediğinde bunu belirtir. Amp varsayılan olarak hiçbir şey sormaz; kendi kurallarınızın veya eklentilerinizin sorduğu şeyler Amp içinde yanıtlanır, “Aç” sizi oraya götürür. Yanıtlar doğrudan konuşmaya gider."
        $0.agentHintDeepSeek = "~/.dsh içinde adanın kendine ait bir eklenti; ~/.dsh/cordis.patch.yml içinde sizinkilerin yanındaki tek bir satırla yüklenir. dsh web, DeepSeek Harness uygulaması, dsh headless ve dsh acp için. Oturumlar neyin çalıştığını gösterir ve DeepSeek Harness sizi beklediğinde bunu belirtir. “İzin ver”, “Reddet” ve soruları adada ya da kendi penceresinde, hangisi önce gelirse orada yanıtlanır; yanıtlar doğrudan oturuma gider. Zaten çalışan bir dsh, eklentideki bir değişikliği yeniden başlayınca alır."
        $0.agentHintCodeBuddy = "~/.codebuddy/settings.json içinde, sizinkilerin yanında, codebuddy ve CodeBuddy IDE için kancalar. Oturumlar neyin çalıştığını gösterir ve CodeBuddy sizi beklediğinde bunu belirtir. “İzin ver” ve “Reddet” adada yanıtlanır; ada, siz yanıtlayana kadar CodeBuddy Code isteğini bekletir: bunun yerine CodeBuddy içinde yanıtlamak için “Aç” düğmesine basın. Soruları ve planları da iTerm2, tmux, zellij, WezTerm, kitty veya Alacritty içinde tuşlarla adada yanıtlanır; yanıtlar terminaline yazılır. IDE kendi penceresinde sorar."
        $0.agentHintCommandCode = "~/.commandcode/mods içinde adanın kendine ait bir mod; cmd, cmd -p ve cmd acp için. Oturumlar neyin çalıştığını gösterir ve Command Code sizi beklediğinde bunu belirtir. “İzin ver”, “Reddet” ve soruları adada yanıtlanır; ada, siz yanıtlayana kadar Command Code isteğini bekletir: bunun yerine Command Code içinde yanıtlamak için “Aç” düğmesine basın. Planlar ve Command Code güvenlik denetimleri Command Code içinde yanıtlanır. Yanıtlar doğrudan oturuma gider. Zaten çalışan bir oturum, modu yeniden başlayınca alır."
        $0.agentHintMiniMax = "~/.minimax/hooks.json içinde, sizinkilerin yanında, mcode için kancalar. Oturumlar neyin çalıştığını gösterir ve MiniMax sizi beklediğinde bunu belirtir. “İzin ver” ve “Reddet” birkaç saniye boyunca adada yanıtlanır, çünkü MiniMax bir kancayı ancak bu kadar bekler; sonrasında MiniMax terminalinde sorar ve ada iTerm2, tmux, zellij, WezTerm, kitty veya Alacritty içinde yine tuşlarla yanıtlar. Soruları ve planları da aynı şekilde yanıtlanır. Yanıtlar terminaline yazılır."
        $0.agentHintMiMo = "~/.config/mimocode/plugins içinde adanın kendine ait bir eklenti; mimo ve motoru MiMo Code olan Xiaomi MiMo uygulaması için. Oturumlar neyin çalıştığını gösterir ve MiMo sizi beklediğinde bunu belirtir. “İzin ver”, “Reddet” ve soruları adada ya da MiMo içinde, hangisi önce gelirse orada yanıtlanır; yanıtlar doğrudan oturuma gider. MiMo eklentileri başlarken yükler: “Yükle” düğmesinden sonra zaten çalışan bir mimo veya Xiaomi MiMo’yu bir kez yeniden başlatın."
        $0.agentHintOhMyPi = "~/.omp/agent/extensions içinde adanın kendine ait bir uzantı; omp için. Oturumlar neyin çalıştığını gösterir ve Oh My Pi sizi beklediğinde bunu belirtir. “İzin ver”, “Reddet”, planlar ve soruları adada ya da Oh My Pi içinde, hangisi önce gelirse orada yanıtlanır; adanın gösteremediği bir form, bir güvenlik denetimi veya kısıtlı bir klasör Oh My Pi içinde yanıtlanır. Yanıtlar doğrudan oturuma gider. Zaten çalışan bir oturum, uzantıyı yeniden başlayınca alır."
        $0.agentHintQoder = "~/.qoder/settings.json içinde, sizinkilerin yanında, qodercli ve Qoder IDE için kancalar. Oturumlar neyin çalıştığını gösterir ve Qoder sizi beklediğinde bunu belirtir. “İzin ver”, “Reddet”, “Her zaman”, soruları ve planları adada ya da Qoder içinde, hangisi önce gelirse orada yanıtlanır; yanıtlar terminaline yazılır. IDE kendi penceresinde sorar. Qoder CN veya QoderWork için Hooks sayfasında ~/.qoder-cn ya da ~/.qoderwork ekleyin."
        $0.agentHintKilo = "~/.config/kilo içinde adanın kendine ait bir eklenti; kilo ve içinde kilo çalıştıran Kilo Desktop ile VS Code ve JetBrains’teki Kilo Code için. Oturumlar neyin çalıştığını gösterir ve Kilo sizi beklediğinde bunu belirtir. “İzin ver”, “Reddet”, soruları ve planları adada ya da Kilo içinde, hangisi önce gelirse orada yanıtlanır; yanıtlar doğrudan oturuma gider. Kilo eklentileri başlarken yükler: “Yükle” düğmesinden sonra zaten çalışan bir kilo’yu, Kilo Desktop’ı veya düzenleyiciyi bir kez yeniden başlatın."
        $0.agentHintTrae = "~/.trae/hooks.json içinde, sizinkilerin yanında, TRAE IDE, SOLO modu ve Agent penceresi için kancalar. Trae bunları, Trae’de Settings › Hooks › Global seçeneğini açtığınızda çalıştırır. Oturumlar neyin çalıştığını gösterir ve Trae sizi beklediğinde bunu belirtir; onayları ve soruları Trae içinde yanıtlanır. TRAE CN için Hooks sayfasında ~/.trae-cn ekleyin."
        $0.agentHintTraeCli = "~/.trae/cli/hooks.json içinde, sizinkilerin yanında, traecli için kancalar. TRAE CLI yeni kancalara bir kez güvenmenizi ister: “Trust all” seçeneğini seçip devam edin. Oturumlar neyin çalıştığını gösterir ve TRAE CLI sizi beklediğinde bunu belirtir. “İzin ver” ve “Reddet” adada yanıtlanır; ada, siz yanıtlayana kadar TRAE CLI isteğini bekletir. Oturumu açarsanız terminalinde sorar. Soruları ve planları orada yanıtlanır ve yanıtlar oraya yazılır."
        $0.agentHintKiro = "~/.kiro/hooks içinde adanın kendine ait bir kanca dosyası; kiro-cli için. Oturumlar neyin çalıştığını gösterir ve Kiro CLI sizi beklediğinde bunu belirtir. “İzin ver” ve “Reddet” adada yanıtlanır; ada, siz yanıtlayana kadar Kiro’nun isteğini bekletir. Oturumu açarsanız Kiro terminalinde sorar; ada orada da Terminal, iTerm2, tmux, zellij, WezTerm veya kitty içinde tuşlarla yanıtlayabilir. Yanıtlar da oraya yazılır."
        $0.agentHintDroid = "~/.factory içinde, sizinkilerin yanında, droid için kancalar. Oturumlar neyin çalıştığını gösterir ve Factory Droid sizi beklediğinde bunu belirtir. “İzin ver” ve “Reddet”, soruları ve spec’leri, Terminal, iTerm2, tmux, zellij, WezTerm veya kitty içinde terminaline yazılan tuşlarla adada yanıtlanır; diğer yerlerde Factory Droid içinde yanıtlarsınız. Yanıtlar da oraya yazılır."
        $0.agentHintHermes = "~/.hermes/config.yaml içinde, sizinkilerin yanında, hermes, terminal arayüzü ve uygulaması için kancalar. Hermes her yeni kancaya izin vermenizi bir kez ister: terminalinde y yazarak yanıtlayın ya da bir kez hermes --accept-hooks çalıştırın. O zamana kadar uygulaması ve ağ geçidi bunları atlar. “İzin ver”, “Reddet” ve soruları; terminal arayüzü, Ink arayüzü ve uygulaması için adada yanıtlanır. sudo parolası yine Hermes içinde yazılır. Telegram, Discord ve benzerlerinde yanıtladığı sohbetler listelenmez."
        $0.hermesOff = "Bunu açmak, adanın kancalarını ~/.hermes/config.yaml dosyasına sizinkilerin yanına ekler. Hermes daha sonra her birini çalıştırmadan önce terminalinde bir kez sorar."
        $0.hermesWaitingFormat = "Hermes adanın kancalarından %d tanesine henüz izin vermedi, bu yüzden bunları atlıyor. hermes bir terminalde sorduğunda y yazarak yanıtlayın ya da bir kez hermes --accept-hooks çalıştırın."
        $0.hermesApproved = "Hermes adanın kancalarını çalıştırıyor. İzin isteklerini ve sorularını adada yanıtlayabilirsiniz."
        $0.agentHintAntigravity = "~/.gemini/config/hooks.json içinde, sizinkilerin yanında, Antigravity uygulaması, Antigravity IDE ve agy için kancalar. Oturumlar ajanının ne çalıştırdığını gösterir; onaylar Antigravity’de kalır ve “Aç” sizi oraya götürür."
        $0.stepProject = "Proje"
        $0.stepAgent = "Ajan"
        $0.stepOptions = "Seçenekler"
        $0.stepPrompt = "İstem"
        $0.stepsLabel = "Adımlar"
        $0.stepLabelFormat = "Adım %1$d/%2$d: %3$@"
        $0.previousStep = "Geri"
        $0.nextStep = "İleri"
        $0.rememberedProject = "Geçen seferki gibi başlar. İsteme gitmek için tıklayın."
        $0.safeCommands = "Güvenli komutlar"
        $0.safeCommandsHelp = "Yalnızca bu oturumda, sormadan çalışır. Geri kalan her şey yine burada sorulur."
        $0.safeCountOne = "%d güvenli komut"
        $0.safeCountFew = "%d güvenli komut"
        $0.safeCountMany = "%d güvenli komut"
        $0.addCommand = "Komut ekle"
        $0.removeCommand = "Kaldır"
        $0.commandRefused = "Yalnızca düz komutlar: tırnak, ; | & > $ veya * olmadan."
        $0.replyWarpMultiplexer = "Oturum tmux veya zellij içinde çalıştığında yanıtlar Warp’a ulaşır"
        $0.unsureNotShownFormat = "Bu oturumun %@ sekmesinin önde olduğundan emin olunamadı, bu yüzden hiçbir şey yazılmadı"
        $0.unsureSeveralFormat = "Birden fazla %@ sekmesi bu oturumunki gibi göründü, bu yüzden hiçbir şey yazılmadı"
        $0.unsureTakenFormat = "Bu oturumun %@ sekmesinde önde başka bir şey çalışıyor, bu yüzden hiçbir şey yazılmadı"
        $0.replyJetBrainsBridge = "Yanıtlamak için JetBrains köprüsünü yükleyin"
        $0.replyJetBrainsRestartFormat = "Yanıtlamak için %@ uygulamasını yeniden başlatın"
        $0.bridgeSettings = "Ayarlar"
        $0.jetbrainsTitle = "JetBrains köprüsü"
        $0.jetbrainsNone = "JetBrains IDE bulunamadı"
        $0.jetbrainsHint = "“Aç”, bir oturumun proje penceresini herhangi bir JetBrains IDE’sinde bulur. Köprü eklentisiyle terminal sekmesini de seçer ve yanıtlar oraya yazılır. IDE, eklentiyi yeniden başladığında yükler."
        $0.installPlugin = "Eklentiyi Yükle"
        $0.updatePlugin = "Eklentiyi Güncelle"
        $0.removeBridge = "Kaldır"
        $0.jetbrainsRestartFormat = "Yüklemek için %@ uygulamasını yeniden başlatın"
        $0.jetbrainsRestartRemovedFormat = "Kaldırmak için %@ uygulamasını yeniden başlatın"
        $0.jetbrainsMissing = "Openbar’in bu sürümünde JetBrains köprüsü yok."
        $0.recentShow = "Son oturumlar"
        $0.recentBack = "Çalışan oturumlar"
        $0.recentSearch = "Ara"
        $0.recentResume = "Sürdür"
        $0.recentBackground = "Arka planda sürdür"
        $0.recentFork = "Çatalla"
        $0.recentFolder = "Klasörü aç"
        $0.recentCopy = "Sürdürme komutunu kopyala"
        $0.recentCopied = "Kopyalandı"
        $0.recentHide = "Gizle"
        $0.recentHidden = "Gizlendi"
        $0.recentUndo = "Geri Al"
        $0.recentClear = "Geçmişi Temizle"
        $0.recentClearConfirmFormat = "%d oturumu temizle"
        $0.recentEmptyTitle = "Son oturum yok"
        $0.recentEmptyDetail = "Oturumlar bittiklerinde burada görünür."
        $0.recentNoMatches = "Eşleşme yok"
        $0.recentFinished = "Bitti"
        $0.recentStopped = "Durduruldu"
        $0.recentLimit = "Sınıra ulaştı"
        $0.recentLimitResetsFormat = "Sınır %@ itibarıyla sıfırlanır"
        $0.recentWorktreeGone = "Worktree kaldırıldı"
        $0.recentRecreate = "Yeniden oluştur"
        $0.recentMainFolder = "Ana klasör"
        $0.recentFolderGone = "Klasör artık yok"
        $0.recentFailed = "İşe yaramadı"
        $0.recentMore = "Daha fazla"
        $0.recentAskPlaceholder = "Sırada ne yapsın?"
        $0.recentSetting = "Son oturumlar"
        $0.recentSettingHelp = "Biten ve sürdürülmeye hazır oturumlar. Birini gizlemek veya temizlemek ajanın kendi dosyalarına asla dokunmaz."
        $0.recentDays = "Saklama süresi"
        $0.recentDaysOne = "%d gün"
        $0.recentDaysFew = "%d gün"
        $0.recentDaysMany = "%d gün"
        $0.running = "Çalışıyor"
        $0.runningStop = "Durdur"
        $0.runningStopHold = "Başlattıklarıyla birlikte durdurmak için basılı tutun"
        $0.runningStopFailed = "Durdurulamadı. Yeniden denemek için basılı tutun."
        $0.runningOpenPortFormat = "%@ adresini tarayıcıda aç"
        $0.runningCountFormat = "%d çalışıyor"
        $0.endedMark = "Sona erdi"
        $0.endedReply = "Ajanı çıktı; çalışır bıraktıkları aşağıda."
        $0.runningGuess = "Ajanın altında değil: oturumun klasörü ve başlama zamanıyla eşleştirildi. Çalıştığı yerde durdurun."
        $0.asksYou = "Bir sorusu var"
        $0.shortSummary = "Kısa özet"
        $0.shortSummaryCaption = "Biten her tur için bir cümle: ne yapıldı ve oturumun sizden ne beklediği."
        $0.shortSummaryFound = "Varsa"
        $0.shortSummaryAsk = "Ajandan iste"
        $0.shortSummaryAskCaption = "Her istem, ajandan yanıtını Openbar için tek satırla bitirmesini de ister. Bu biraz token harcar ve satır terminalde de görünür."
        $0.shortSummaryPreviewsFormat = "Önce “%@” seçeneğini açın."
    }
}
