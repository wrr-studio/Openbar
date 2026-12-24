// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// The Agents group in Settings (#615): its pages, their groups and the line
/// a folded group shows. Windows and Linux have the same texts under
/// `windows.settings.agentPages`.
struct AgentPagesStrings {
    /// The sidebar group with Sessions, Approvals, Phone and Hooks.
    let agents: String
    let approvals: String
    let approvalsLead: String
    let phone: String
    let whereTitle: String
    let listTitle: String
    /// Keep awake while an agent works, and Continue after the limit resets.
    let keepGoing: String
    let connections: String
    let whatLeaves: String
    /// A bot's state: its code is shown and the chat hasn't sent it yet.
    let waitingForCode: String
    /// How many of the agents show: on, then all.
    let agentsOn: String
    /// Over the agents found, in More agents.
    let foundHere: String
    let notFoundHere: String
    /// Quiet hours in a line: start and end.
    let quietRange: String
    /// Where a list (folders, hosts, containers) is empty.
    let none: String
    /// Sessions under Content: the row that leads to its page.
    let allOptions: String
    let allOptionsCaption: String
    let openSessions: String
}

extension FeatureStrings {
    static func agentPages(_ language: AppLanguage) -> AgentPagesStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .pl: return .pl
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension AgentPagesStrings {
    static let enUS = AgentPagesStrings(
        agents: "Agents",
        approvals: "Approvals",
        approvalsLead: "What agents may do without asking you, and what they may never do.",
        phone: "Phone",
        whereTitle: "Where sessions show",
        listTitle: "Session list",
        keepGoing: "Keep agents going",
        connections: "Connections",
        whatLeaves: "What leaves the computer",
        waitingForCode: "Waiting for the code",
        agentsOn: "%1$d of %2$d on",
        foundHere: "On this computer",
        notFoundHere: "Not on this computer",
        quietRange: "%1$@ to %2$@",
        none: "None",
        allOptions: "All session options",
        allOptionsCaption: "The list, sounds, quiet hours, voice replies and connections are on the Sessions page.",
        openSessions: "Open Sessions"
    )
    static let ptBR = AgentPagesStrings(
        agents: "Agentes",
        approvals: "Aprovações",
        approvalsLead: "O que os agentes podem fazer sem perguntar e o que nunca podem fazer.",
        phone: "Celular",
        whereTitle: "Onde as sessões aparecem",
        listTitle: "Lista de sessões",
        keepGoing: "Manter os agentes trabalhando",
        connections: "Conexões",
        whatLeaves: "O que sai do computador",
        waitingForCode: "Aguardando o código",
        agentsOn: "%1$d de %2$d ativados",
        foundHere: "Neste computador",
        notFoundHere: "Fora deste computador",
        quietRange: "Das %1$@ às %2$@",
        none: "Nenhum",
        allOptions: "Todas as opções de sessões",
        allOptionsCaption: "A lista, os sons, o horário de silêncio, as respostas por voz e as conexões ficam na página Sessões.",
        openSessions: "Abrir Sessões"
    )
    static let tr = AgentPagesStrings(
        agents: "Ajanlar",
        approvals: "Onaylar",
        approvalsLead: "Ajanların size sormadan neler yapabileceği ve neleri asla yapamayacağı.",
        phone: "Telefon",
        whereTitle: "Oturumların göründüğü yer",
        listTitle: "Oturum listesi",
        keepGoing: "Ajanlar çalışmaya devam etsin",
        connections: "Bağlantılar",
        whatLeaves: "Bilgisayardan ne çıkar",
        waitingForCode: "Kod bekleniyor",
        agentsOn: "%1$d/%2$d açık",
        foundHere: "Bu bilgisayarda",
        notFoundHere: "Bu bilgisayarda yok",
        quietRange: "%1$@ – %2$@",
        none: "Yok",
        allOptions: "Tüm oturum seçenekleri",
        allOptionsCaption: "Liste, sesler, sessiz saatler, sesli yanıtlar ve bağlantılar Oturumlar sayfasında.",
        openSessions: "Oturumları aç"
    )
    static let ru = AgentPagesStrings(
        agents: "Агенты",
        approvals: "Разрешения",
        approvalsLead: "Что агенты могут делать без вопросов, а чего не могут никогда.",
        phone: "Телефон",
        whereTitle: "Где видны сессии",
        listTitle: "Список сессий",
        keepGoing: "Чтобы агенты не останавливались",
        connections: "Подключения",
        whatLeaves: "Что уходит с компьютера",
        waitingForCode: "Ожидает код",
        agentsOn: "Включено: %1$d из %2$d",
        foundHere: "На этом компьютере",
        notFoundHere: "Нет на этом компьютере",
        quietRange: "С %1$@ до %2$@",
        none: "Нет",
        allOptions: "Все настройки сессий",
        allOptionsCaption: "Список, звуки, тихие часы, голосовые ответы и подключения находятся на странице «Сессии».",
        openSessions: "Открыть сессии"
    )
    static let es = AgentPagesStrings(
        agents: "Agentes",
        approvals: "Aprobaciones",
        approvalsLead: "Qué pueden hacer los agentes sin preguntarte y qué no pueden hacer nunca.",
        phone: "Móvil",
        whereTitle: "Dónde aparecen las sesiones",
        listTitle: "Lista de sesiones",
        keepGoing: "Que los agentes sigan trabajando",
        connections: "Conexiones",
        whatLeaves: "Qué sale del ordenador",
        waitingForCode: "Esperando el código",
        agentsOn: "%1$d de %2$d activados",
        foundHere: "En este ordenador",
        notFoundHere: "No están en este ordenador",
        quietRange: "De %1$@ a %2$@",
        none: "Ninguno",
        allOptions: "Todas las opciones de sesiones",
        allOptionsCaption: "La lista, los sonidos, las horas de silencio, las respuestas por voz y las conexiones están en la página Sesiones.",
        openSessions: "Abrir Sesiones"
    )
    static let sk = AgentPagesStrings(
        agents: "Agenti",
        approvals: "Povolenia",
        approvalsLead: "Čo môžu agenti robiť bez opýtania a čo nesmú nikdy.",
        phone: "Telefón",
        whereTitle: "Kde sa zobrazujú relácie",
        listTitle: "Zoznam relácií",
        keepGoing: "Aby agenti pokračovali",
        connections: "Pripojenia",
        whatLeaves: "Čo opúšťa počítač",
        waitingForCode: "Čaká na kód",
        agentsOn: "Zapnuté: %1$d z %2$d",
        foundHere: "Na tomto počítači",
        notFoundHere: "Nie sú na tomto počítači",
        quietRange: "Od %1$@ do %2$@",
        none: "Žiadne",
        allOptions: "Všetky možnosti relácií",
        allOptionsCaption: "Zoznam, zvuky, tiché hodiny, hlasové odpovede a pripojenia sú na stránke Relácie.",
        openSessions: "Otvoriť relácie"
    )
    static let de = AgentPagesStrings(
        agents: "Agenten",
        approvals: "Freigaben",
        approvalsLead: "Was Agenten ohne Nachfrage tun dürfen und was sie nie tun dürfen.",
        phone: "Handy",
        whereTitle: "Wo Sitzungen erscheinen",
        listTitle: "Sitzungsliste",
        keepGoing: "Agenten weiterarbeiten lassen",
        connections: "Verbindungen",
        whatLeaves: "Was den Computer verlässt",
        waitingForCode: "Wartet auf den Code",
        agentsOn: "%1$d von %2$d an",
        foundHere: "Auf diesem Computer",
        notFoundHere: "Nicht auf diesem Computer",
        quietRange: "%1$@ bis %2$@",
        none: "Keine",
        allOptions: "Alle Sitzungsoptionen",
        allOptionsCaption: "Liste, Töne, Ruhezeiten, Sprachantworten und Verbindungen stehen auf der Seite „Sitzungen“.",
        openSessions: "Sitzungen öffnen"
    )
    static let fr = AgentPagesStrings(
        agents: "Agents",
        approvals: "Autorisations",
        approvalsLead: "Ce que les agents peuvent faire sans vous demander, et ce qu’ils ne peuvent jamais faire.",
        phone: "Téléphone",
        whereTitle: "Où s’affichent les sessions",
        listTitle: "Liste des sessions",
        keepGoing: "Laisser les agents continuer",
        connections: "Connexions",
        whatLeaves: "Ce qui quitte l’ordinateur",
        waitingForCode: "En attente du code",
        agentsOn: "%1$d sur %2$d activés",
        foundHere: "Sur cet ordinateur",
        notFoundHere: "Absents de cet ordinateur",
        quietRange: "De %1$@ à %2$@",
        none: "Aucun",
        allOptions: "Toutes les options des sessions",
        allOptionsCaption: "La liste, les sons, les heures calmes, les réponses vocales et les connexions sont dans la page Sessions.",
        openSessions: "Ouvrir Sessions"
    )
    static let it = AgentPagesStrings(
        agents: "Agenti",
        approvals: "Approvazioni",
        approvalsLead: "Cosa possono fare gli agenti senza chiedere e cosa non possono fare mai.",
        phone: "Telefono",
        whereTitle: "Dove compaiono le sessioni",
        listTitle: "Elenco delle sessioni",
        keepGoing: "Far proseguire gli agenti",
        connections: "Connessioni",
        whatLeaves: "Cosa esce dal computer",
        waitingForCode: "In attesa del codice",
        agentsOn: "%1$d di %2$d attivi",
        foundHere: "Su questo computer",
        notFoundHere: "Non su questo computer",
        quietRange: "Dalle %1$@ alle %2$@",
        none: "Nessuno",
        allOptions: "Tutte le opzioni delle sessioni",
        allOptionsCaption: "L’elenco, i suoni, le ore di silenzio, le risposte vocali e le connessioni sono nella pagina Sessioni.",
        openSessions: "Apri Sessioni"
    )
    static let ja = AgentPagesStrings(
        agents: "エージェント",
        approvals: "許可",
        approvalsLead: "エージェントが確認なしにできることと、決してできないこと。",
        phone: "スマートフォン",
        whereTitle: "セッションを表示する場所",
        listTitle: "セッション一覧",
        keepGoing: "エージェントを止めない",
        connections: "接続",
        whatLeaves: "パソコンの外に送られる内容",
        waitingForCode: "コード待ち",
        agentsOn: "オン：%1$d/%2$d",
        foundHere: "このパソコンにあるもの",
        notFoundHere: "このパソコンにないもの",
        quietRange: "%1$@〜%2$@",
        none: "なし",
        allOptions: "セッションのすべてのオプション",
        allOptionsCaption: "一覧、サウンド、おやすみ時間、音声での返信、接続は「セッション」ページにあります。",
        openSessions: "セッションを開く"
    )
    static let ko = AgentPagesStrings(
        agents: "에이전트",
        approvals: "승인",
        approvalsLead: "에이전트가 묻지 않고 할 수 있는 일과 절대 할 수 없는 일.",
        phone: "휴대폰",
        whereTitle: "세션이 표시되는 곳",
        listTitle: "세션 목록",
        keepGoing: "에이전트가 계속 일하게 하기",
        connections: "연결",
        whatLeaves: "컴퓨터 밖으로 나가는 내용",
        waitingForCode: "코드 대기 중",
        agentsOn: "%1$d/%2$d개 켜짐",
        foundHere: "이 컴퓨터에 있음",
        notFoundHere: "이 컴퓨터에 없음",
        quietRange: "%1$@~%2$@",
        none: "없음",
        allOptions: "모든 세션 옵션",
        allOptionsCaption: "목록, 소리, 방해 금지 시간, 음성 답장, 연결은 세션 페이지에 있습니다.",
        openSessions: "세션 열기"
    )
    static let uk = AgentPagesStrings(
        agents: "Агенти",
        approvals: "Дозволи",
        approvalsLead: "Що агенти можуть робити без запитань, а чого не можуть ніколи.",
        phone: "Телефон",
        whereTitle: "Де видно сесії",
        listTitle: "Список сесій",
        keepGoing: "Щоб агенти не зупинялися",
        connections: "Підключення",
        whatLeaves: "Що виходить з комп’ютера",
        waitingForCode: "Очікує код",
        agentsOn: "Увімкнено: %1$d з %2$d",
        foundHere: "На цьому комп’ютері",
        notFoundHere: "Немає на цьому комп’ютері",
        quietRange: "З %1$@ до %2$@",
        none: "Немає",
        allOptions: "Усі параметри сесій",
        allOptionsCaption: "Список, звуки, тихі години, голосові відповіді та підключення розташовані на сторінці «Сесії».",
        openSessions: "Відкрити сесії"
    )
    static let pl = AgentPagesStrings(
        agents: "Agenci",
        approvals: "Zgody",
        approvalsLead: "Co agenci mogą robić bez pytania, a czego nie mogą nigdy.",
        phone: "Telefon",
        whereTitle: "Gdzie pokazują się sesje",
        listTitle: "Lista sesji",
        keepGoing: "Żeby agenci pracowali dalej",
        connections: "Połączenia",
        whatLeaves: "Co opuszcza komputer",
        waitingForCode: "Czeka na kod",
        agentsOn: "Włączone: %1$d z %2$d",
        foundHere: "Na tym komputerze",
        notFoundHere: "Nie ma na tym komputerze",
        quietRange: "Od %1$@ do %2$@",
        none: "Brak",
        allOptions: "Wszystkie opcje sesji",
        allOptionsCaption: "Lista, dźwięki, godziny ciszy, odpowiedzi głosowe i połączenia są na stronie Sesje.",
        openSessions: "Otwórz Sesje"
    )
    static let zhHans = AgentPagesStrings(
        agents: "代理",
        approvals: "审批",
        approvalsLead: "代理无需询问就能做什么，以及永远不能做什么。",
        phone: "手机",
        whereTitle: "会话显示在哪里",
        listTitle: "会话列表",
        keepGoing: "让代理持续工作",
        connections: "连接",
        whatLeaves: "哪些内容会离开电脑",
        waitingForCode: "等待代码",
        agentsOn: "已开启 %1$d/%2$d",
        foundHere: "在此电脑上",
        notFoundHere: "不在此电脑上",
        quietRange: "%1$@ 至 %2$@",
        none: "无",
        allOptions: "全部会话选项",
        allOptionsCaption: "列表、声音、安静时段、语音回复和连接都在“会话”页面。",
        openSessions: "打开会话"
    )
    static let zhTW = AgentPagesStrings(
        agents: "代理程式",
        approvals: "核准",
        approvalsLead: "代理程式不必詢問就能做什麼，以及永遠不能做什麼。",
        phone: "手機",
        whereTitle: "會話顯示在哪裡",
        listTitle: "會話列表",
        keepGoing: "讓代理程式持續工作",
        connections: "連線",
        whatLeaves: "哪些內容會離開電腦",
        waitingForCode: "等待代碼",
        agentsOn: "已開啟 %1$d/%2$d",
        foundHere: "在此電腦上",
        notFoundHere: "不在此電腦上",
        quietRange: "%1$@ 至 %2$@",
        none: "無",
        allOptions: "所有會話選項",
        allOptionsCaption: "列表、聲音、安靜時段、語音回覆和連線都在「會話」頁面。",
        openSessions: "開啟會話"
    )
    static let zhHK = AgentPagesStrings(
        agents: "代理程式",
        approvals: "核准",
        approvalsLead: "代理程式唔使問就可以做咩，同埋永遠唔可以做咩。",
        phone: "手機",
        whereTitle: "會話喺邊度顯示",
        listTitle: "會話列表",
        keepGoing: "令代理程式持續工作",
        connections: "連接",
        whatLeaves: "有咩內容會離開電腦",
        waitingForCode: "等緊代碼",
        agentsOn: "開咗 %1$d/%2$d",
        foundHere: "喺呢部電腦上",
        notFoundHere: "唔喺呢部電腦上",
        quietRange: "%1$@ 至 %2$@",
        none: "冇",
        allOptions: "所有會話選項",
        allOptionsCaption: "列表、聲音、安靜時段、語音回覆同連接都喺「會話」頁面。",
        openSessions: "開啟會話"
    )
}
