// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Openbar

/// The holiday look's words: its settings page, its greeting and the snowman.
struct FestiveStrings {
    let title: String
    let intro: String
    let look: String
    let lookCaption: String
    let inSeason: String
    let always: String
    let never: String
    let snow: String
    let snowCaption: String
    let lights: String
    let lightsCaption: String
    let outfits: String
    let outfitsCaption: String
    let visits: String
    let visitsCaption: String
    let tryIt: String
    let tryItCaption: String
    let stillNote: String
    let hide: String
    let show: String
    let greeting: String
    let greetingDetail: String
    let snowmanTip: String
    let newYearIn: String
    let happyNewYear: String

    /// What the page is found by in the settings search, beside its title.
    var searchKeywords: [String] { [look, snow, lights, outfits, visits] }

    static func localized(_ language: AppLanguage) -> FestiveStrings {
        switch language {
        case .enUS:
            return .init(title: "Holidays", intro: "Snow, lights and winter outfits around Openbar.",
                         look: "Holiday look", lookCaption: "In season, it shows from 1 December to 7 January.",
                         inSeason: "In season", always: "Always", never: "Never",
                         snow: "Snow and a snowman",
                         snowCaption: "Snow piles up in the open island. Push it with the pointer, or press an empty spot and drag to roll a snowball.",
                         lights: "Fairy lights",
                         lightsCaption: "They ripple while agents work, turn amber when a session waits and sweep green when one finishes.",
                         outfits: "Winter outfits", outfitsCaption: "For the companion, the Openbar icon and sessions you haven’t dressed yourself.",
                         visits: "Sleigh and fireworks", visitsCaption: "A sleigh flies past now and then, and fireworks open the New Year.",
                         tryIt: "Try it here", tryItCaption: "Throw a snowball at the snowman.",
                         stillNote: "Reduced motion is on, so nothing falls or blinks.",
                         hide: "Hide Holiday Look", show: "Show Holiday Look",
                         greeting: "It’s snowing in Openbar", greetingDetail: "Open to throw a snowball",
                         snowmanTip: "Finished today: %@. Each one dresses the snowman.",
                         newYearIn: "New Year in %@", happyNewYear: "Happy New Year!")
        case .ptBR:
            return .init(title: "Festas", intro: "Neve, luzes e roupas de inverno no Openbar.",
                         look: "Visual de festas", lookCaption: "Na temporada, aparece de 1º de dezembro a 7 de janeiro.",
                         inSeason: "Na temporada", always: "Sempre", never: "Nunca",
                         snow: "Neve e um boneco de neve",
                         snowCaption: "A neve se acumula na ilha aberta. Empurre-a com o ponteiro ou pressione um lugar vazio e arraste para fazer uma bola de neve.",
                         lights: "Luzinhas",
                         lightsCaption: "Ondulam enquanto os agentes trabalham, ficam âmbar quando uma sessão espera e verdes quando uma termina.",
                         outfits: "Roupas de inverno", outfitsCaption: "Para o companheiro, o ícone do Openbar e as sessões que você não vestiu.",
                         visits: "Trenó e fogos", visitsCaption: "De vez em quando passa um trenó, e fogos abrem o Ano Novo.",
                         tryIt: "Experimente aqui", tryItCaption: "Jogue uma bola de neve no boneco.",
                         stillNote: "A redução de movimento está ativada, então nada cai nem pisca.",
                         hide: "Ocultar visual de festas", show: "Mostrar visual de festas",
                         greeting: "Neva no Openbar", greetingDetail: "Abra e jogue bolas de neve",
                         snowmanTip: "Concluídas hoje: %@. Cada uma veste o boneco de neve.",
                         newYearIn: "Ano Novo em %@", happyNewYear: "Feliz Ano Novo!")
        case .tr:
            return .init(title: "Yılbaşı", intro: "Openbar’da kar, ışıklar ve kış kıyafetleri.",
                         look: "Yılbaşı görünümü", lookCaption: "Mevsiminde 1 Aralık’tan 7 Ocak’a kadar görünür.",
                         inSeason: "Mevsiminde", always: "Her zaman", never: "Hiçbir zaman",
                         snow: "Kar ve kardan adam",
                         snowCaption: "Açık adada kar birikir. İmleçle itin ya da boş bir yere basıp sürükleyerek kartopu yapın.",
                         lights: "Işık dizisi",
                         lightsCaption: "Ajanlar çalışırken dalgalanır, bir oturum beklerken kehribar olur, biri bitince yeşil yanar.",
                         outfits: "Kış kıyafetleri", outfitsCaption: "Yol arkadaşı, Openbar simgesi ve kendiniz giydirmediğiniz oturumlar için.",
                         visits: "Kızak ve havai fişek", visitsCaption: "Arada bir kızak geçer, yeni yıl havai fişekle başlar.",
                         tryIt: "Burada deneyin", tryItCaption: "Kardan adama kartopu atın.",
                         stillNote: "Hareketi azaltma açık, bu yüzden hiçbir şey düşmez veya yanıp sönmez.",
                         hide: "Yılbaşı görünümünü gizle", show: "Yılbaşı görünümünü göster",
                         greeting: "Openbar’da kar yağıyor", greetingDetail: "Açın ve bir kartopu atın",
                         snowmanTip: "Bugün biten: %@. Her biri kardan adamı giydirir.",
                         newYearIn: "Yeni yıla %@", happyNewYear: "Mutlu yıllar!")
        case .ru:
            return .init(title: "Праздники", intro: "Снег, огоньки и зимние наряды в Openbar.",
                         look: "Праздничный вид", lookCaption: "В сезон показывается с 1 декабря по 7 января.",
                         inSeason: "В сезон", always: "Всегда", never: "Никогда",
                         snow: "Снег и снеговик",
                         snowCaption: "В открытом острове копится снег. Сгребайте его указателем или нажмите на пустое место и потяните, чтобы скатать снежок.",
                         lights: "Гирлянда",
                         lightsCaption: "Переливается, пока агенты работают, желтеет, когда сессия ждёт, и вспыхивает зелёным, когда сессия завершается.",
                         outfits: "Зимние наряды", outfitsCaption: "Для компаньона, значка Openbar и сессий, которые вы не одевали сами.",
                         visits: "Сани и фейерверк", visitsCaption: "Иногда пролетают сани, а Новый год начинается с фейерверка.",
                         tryIt: "Попробуйте здесь", tryItCaption: "Бросьте снежок в снеговика.",
                         stillNote: "Включено уменьшение движения, поэтому ничего не падает и не мигает.",
                         hide: "Скрыть праздничный вид", show: "Показать праздничный вид",
                         greeting: "В Openbar снег", greetingDetail: "Откройте и бросьте снежок",
                         snowmanTip: "Завершено сегодня: %@. Каждая сессия наряжает снеговика.",
                         newYearIn: "Новый год через %@", happyNewYear: "С Новым годом!")
        case .es:
            return .init(title: "Fiestas", intro: "Nieve, luces y ropa de invierno en Openbar.",
                         look: "Aspecto festivo", lookCaption: "En temporada, se muestra del 1 de diciembre al 7 de enero.",
                         inSeason: "En temporada", always: "Siempre", never: "Nunca",
                         snow: "Nieve y un muñeco de nieve",
                         snowCaption: "La nieve se acumula en la isla abierta. Empújala con el puntero, o pulsa un sitio vacío y arrastra para hacer una bola de nieve.",
                         lights: "Luces navideñas",
                         lightsCaption: "Ondean mientras los agentes trabajan, se ponen ámbar cuando una sesión espera y verdes cuando una termina.",
                         outfits: "Ropa de invierno", outfitsCaption: "Para el compañero, el icono de Openbar y las sesiones que no hayas vestido tú.",
                         visits: "Trineo y fuegos artificiales", visitsCaption: "De vez en cuando pasa un trineo, y los fuegos artificiales abren el Año Nuevo.",
                         tryIt: "Pruébalo aquí", tryItCaption: "Lanza una bola de nieve al muñeco.",
                         stillNote: "La reducción de movimiento está activada, así que nada cae ni parpadea.",
                         hide: "Ocultar aspecto festivo", show: "Mostrar aspecto festivo",
                         greeting: "Nieva en Openbar", greetingDetail: "Ábrelo y lanza bolas de nieve",
                         snowmanTip: "Terminadas hoy: %@. Cada una viste al muñeco de nieve.",
                         newYearIn: "Año Nuevo en %@", happyNewYear: "¡Feliz Año Nuevo!")
        case .sk:
            return .init(title: "Sviatky", intro: "Sneh, svetielka a zimné oblečenie v Openbare.",
                         look: "Sviatočný vzhľad", lookCaption: "V sezóne sa zobrazuje od 1. decembra do 7. januára.",
                         inSeason: "V sezóne", always: "Vždy", never: "Nikdy",
                         snow: "Sneh a snehuliak",
                         snowCaption: "V otvorenom ostrove sa hromadí sneh. Odhŕňajte ho kurzorom alebo stlačte prázdne miesto a ťahaním uguľajte snehovú guľu.",
                         lights: "Svetielka",
                         lightsCaption: "Vlnia sa, kým agenti pracujú, zožltnú, keď relácia čaká, a zazelenajú sa, keď nejaká skončí.",
                         outfits: "Zimné oblečenie", outfitsCaption: "Pre spoločníka, ikonu Openbar a relácie, ktoré ste neobliekli sami.",
                         visits: "Sane a ohňostroj", visitsCaption: "Občas preletia sane a Nový rok otvorí ohňostroj.",
                         tryIt: "Vyskúšajte tu", tryItCaption: "Hoďte do snehuliaka snehovú guľu.",
                         stillNote: "Obmedzenie pohybu je zapnuté, preto nič nepadá ani nebliká.",
                         hide: "Skryť sviatočný vzhľad", show: "Zobraziť sviatočný vzhľad",
                         greeting: "V Openbare sneží", greetingDetail: "Otvorte a hoďte snehovú guľu",
                         snowmanTip: "Dnes dokončené: %@. Každá relácia oblečie snehuliaka.",
                         newYearIn: "Nový rok o %@", happyNewYear: "Šťastný nový rok!")
        case .de:
            return .init(title: "Feiertage", intro: "Schnee, Lichter und Winterkleidung in Openbar.",
                         look: "Festlicher Look", lookCaption: "In der Saison erscheint er vom 1. Dezember bis zum 7. Januar.",
                         inSeason: "In der Saison", always: "Immer", never: "Nie",
                         snow: "Schnee und ein Schneemann",
                         snowCaption: "In der offenen Insel sammelt sich Schnee. Schieb ihn mit dem Zeiger, oder drücke auf eine freie Stelle und ziehe, um einen Schneeball zu rollen.",
                         lights: "Lichterkette",
                         lightsCaption: "Sie wogt, während Agenten arbeiten, wird bernsteinfarben, wenn eine Sitzung wartet, und grün, wenn eine fertig ist.",
                         outfits: "Winterkleidung", outfitsCaption: "Für den Begleiter, das Openbar-Symbol und Sitzungen, die du nicht selbst eingekleidet hast.",
                         visits: "Schlitten und Feuerwerk", visitsCaption: "Ab und zu fliegt ein Schlitten vorbei, und Feuerwerk eröffnet das neue Jahr.",
                         tryIt: "Hier ausprobieren", tryItCaption: "Wirf einen Schneeball auf den Schneemann.",
                         stillNote: "„Bewegung reduzieren“ ist an, darum fällt und blinkt nichts.",
                         hide: "Festlichen Look ausblenden", show: "Festlichen Look einblenden",
                         greeting: "Schnee in Openbar", greetingDetail: "Öffnen und Schneeball werfen",
                         snowmanTip: "Heute fertig: %@. Jede Sitzung zieht den Schneemann weiter an.",
                         newYearIn: "Neujahr in %@", happyNewYear: "Frohes neues Jahr!")
        case .fr:
            return .init(title: "Fêtes", intro: "De la neige, des lumières et des tenues d’hiver dans Openbar.",
                         look: "Décor de fête", lookCaption: "En saison, il s’affiche du 1er décembre au 7 janvier.",
                         inSeason: "En saison", always: "Toujours", never: "Jamais",
                         snow: "Neige et bonhomme de neige",
                         snowCaption: "La neige s’accumule dans l’île ouverte. Poussez-la avec le pointeur, ou appuyez sur un endroit vide et faites glisser pour rouler une boule de neige.",
                         lights: "Guirlande lumineuse",
                         lightsCaption: "Elle ondule pendant que les agents travaillent, passe à l’ambre quand une session attend et au vert quand une session se termine.",
                         outfits: "Tenues d’hiver", outfitsCaption: "Pour le compagnon, l’icône d’Openbar et les sessions que vous n’avez pas habillées vous-même.",
                         visits: "Traîneau et feux d’artifice", visitsCaption: "Un traîneau passe de temps en temps, et des feux d’artifice ouvrent la nouvelle année.",
                         tryIt: "Essayez ici", tryItCaption: "Lancez une boule de neige sur le bonhomme.",
                         stillNote: "La réduction des animations est activée, donc rien ne tombe ni ne clignote.",
                         hide: "Masquer le décor de fête", show: "Afficher le décor de fête",
                         greeting: "Il neige sur Openbar", greetingDetail: "Ouvrez et lancez une boule",
                         snowmanTip: "Terminées aujourd’hui\u{00A0}: %@. Chacune habille le bonhomme de neige.",
                         newYearIn: "Nouvel An dans %@", happyNewYear: "Bonne année\u{00A0}!")
        case .it:
            return .init(title: "Feste", intro: "Neve, luci e abiti invernali in Openbar.",
                         look: "Aspetto delle feste", lookCaption: "In stagione, appare dal 1° dicembre al 7 gennaio.",
                         inSeason: "In stagione", always: "Sempre", never: "Mai",
                         snow: "Neve e un pupazzo di neve",
                         snowCaption: "La neve si accumula nell’isola aperta. Spingila con il puntatore, oppure premi un punto vuoto e trascina per fare una palla di neve.",
                         lights: "Lucine",
                         lightsCaption: "Ondeggiano mentre gli agenti lavorano, diventano ambra quando una sessione aspetta e verdi quando una finisce.",
                         outfits: "Abiti invernali", outfitsCaption: "Per il compagno, l’icona di Openbar e le sessioni che non hai vestito tu.",
                         visits: "Slitta e fuochi d’artificio", visitsCaption: "Ogni tanto passa una slitta, e i fuochi d’artificio aprono l’anno nuovo.",
                         tryIt: "Provalo qui", tryItCaption: "Lancia una palla di neve al pupazzo.",
                         stillNote: "La riduzione del movimento è attiva, quindi nulla cade o lampeggia.",
                         hide: "Nascondi aspetto delle feste", show: "Mostra aspetto delle feste",
                         greeting: "Nevica in Openbar", greetingDetail: "Aprilo e tira una palla di neve",
                         snowmanTip: "Finite oggi: %@. Ognuna veste il pupazzo di neve.",
                         newYearIn: "Anno nuovo tra %@", happyNewYear: "Buon anno!")
        case .ja:
            return .init(title: "ホリデー", intro: "Openbar に雪とイルミネーション、冬の衣装を。",
                         look: "ホリデーの装い", lookCaption: "「シーズン中」では 12 月 1 日から 1 月 7 日まで表示します。",
                         inSeason: "シーズン中", always: "常に", never: "表示しない",
                         snow: "雪と雪だるま",
                         snowCaption: "開いたアイランドに雪が積もります。ポインタで雪をかいたり、空いた場所を押してドラッグすると雪玉を転がせます。",
                         lights: "イルミネーション",
                         lightsCaption: "エージェントの作業中は波打ち、セッションが待っていると琥珀色に、終わると緑に光ります。",
                         outfits: "冬の衣装", outfitsCaption: "コンパニオン、Openbar のアイコン、自分で着せ替えていないセッションに。",
                         visits: "そりと花火", visitsCaption: "ときどきそりが通り過ぎ、新年は花火で始まります。",
                         tryIt: "ここで試す", tryItCaption: "雪だるまに雪玉を投げてみてください。",
                         stillNote: "視差効果を減らす設定がオンのため、降ったり点滅したりしません。",
                         hide: "ホリデーの装いを隠す", show: "ホリデーの装いを表示",
                         greeting: "Openbar に雪が降っています", greetingDetail: "開いて雪玉を投げよう",
                         snowmanTip: "今日完了したセッション：%@。1 つごとに雪だるまが着飾ります。",
                         newYearIn: "新年まで %@", happyNewYear: "あけましておめでとうございます！")
        case .ko:
            return .init(title: "연말연시", intro: "Openbar에 눈과 전구, 겨울 옷을 더합니다.",
                         look: "연말연시 꾸밈", lookCaption: "시즌 중에는 12월 1일부터 1월 7일까지 표시됩니다.",
                         inSeason: "시즌 중", always: "항상", never: "안 함",
                         snow: "눈과 눈사람",
                         snowCaption: "열린 아일랜드에 눈이 쌓입니다. 포인터로 밀거나 빈 곳을 누른 채 드래그해 눈덩이를 굴려 보세요.",
                         lights: "꼬마전구",
                         lightsCaption: "에이전트가 일하는 동안 물결치고, 세션이 기다리면 호박색으로, 끝나면 초록색으로 빛납니다.",
                         outfits: "겨울 옷", outfitsCaption: "컴패니언과 Openbar 아이콘, 직접 옷을 입히지 않은 세션에 입힙니다.",
                         visits: "썰매와 불꽃놀이", visitsCaption: "가끔 썰매가 지나가고, 새해는 불꽃놀이로 시작합니다.",
                         tryIt: "여기서 해 보기", tryItCaption: "눈사람에게 눈덩이를 던져 보세요.",
                         stillNote: "동작 줄이기가 켜져 있어 아무것도 내리거나 깜박이지 않습니다.",
                         hide: "연말연시 꾸밈 가리기", show: "연말연시 꾸밈 보기",
                         greeting: "Openbar에 눈이 옵니다", greetingDetail: "열어서 눈덩이를 던져 보세요",
                         snowmanTip: "오늘 완료: %@. 하나마다 눈사람이 꾸며집니다.",
                         newYearIn: "새해까지 %@", happyNewYear: "새해 복 많이 받으세요!")
        case .uk:
            return .init(title: "Свята", intro: "Сніг, вогники й зимове вбрання в Openbar.",
                         look: "Святковий вигляд", lookCaption: "У сезон показується з 1 грудня до 7 січня.",
                         inSeason: "У сезон", always: "Завжди", never: "Ніколи",
                         snow: "Сніг і сніговик",
                         snowCaption: "У відкритому острові накопичується сніг. Згрібайте його вказівником або натисніть на порожнє місце й потягніть, щоб скачати сніжку.",
                         lights: "Гірлянда",
                         lightsCaption: "Переливається, поки агенти працюють, жовтіє, коли сесія чекає, і спалахує зеленим, коли сесія завершується.",
                         outfits: "Зимове вбрання", outfitsCaption: "Для компаньйона, значка Openbar і сесій, які ви не вдягали самі.",
                         visits: "Сани й феєрверк", visitsCaption: "Іноді пролітають сани, а Новий рік починається з феєрверка.",
                         tryIt: "Спробуйте тут", tryItCaption: "Киньте сніжку в сніговика.",
                         stillNote: "Увімкнено зменшення руху, тому нічого не падає й не блимає.",
                         hide: "Сховати святковий вигляд", show: "Показати святковий вигляд",
                         greeting: "В Openbar іде сніг", greetingDetail: "Відкрийте й киньте сніжку",
                         snowmanTip: "Завершено сьогодні: %@. Кожна сесія вбирає сніговика.",
                         newYearIn: "Новий рік за %@", happyNewYear: "З Новим роком!")
        case .pl:
            return .init(title: "Święta", intro: "Śnieg, światełka i zimowe stroje w Openbarze.",
                         look: "Świąteczny wygląd", lookCaption: "W sezonie pokazuje się od 1 grudnia do 7 stycznia.",
                         inSeason: "W sezonie", always: "Zawsze", never: "Nigdy",
                         snow: "Śnieg i bałwan",
                         snowCaption: "W otwartej wyspie zbiera się śnieg. Odgarniaj go kursorem albo naciśnij puste miejsce i przeciągnij, żeby ulepić śnieżkę.",
                         lights: "Światełka",
                         lightsCaption: "Falują, gdy agenci pracują, robią się bursztynowe, gdy sesja czeka, i zielone, gdy któraś skończy.",
                         outfits: "Zimowe stroje", outfitsCaption: "Dla towarzysza, ikony Openbar i sesji, których nie ubierasz samodzielnie.",
                         visits: "Sanie i fajerwerki", visitsCaption: "Co jakiś czas przelatują sanie, a Nowy Rok zaczyna się od fajerwerków.",
                         tryIt: "Wypróbuj tutaj", tryItCaption: "Rzuć śnieżką w bałwana.",
                         stillNote: "Ograniczanie ruchu jest włączone, więc nic nie pada ani nie mruga.",
                         hide: "Ukryj świąteczny wygląd", show: "Pokaż świąteczny wygląd",
                         greeting: "W Openbarze pada śnieg", greetingDetail: "Otwórz i rzuć śnieżką",
                         snowmanTip: "Skończone dzisiaj: %@. Każda sesja ubiera bałwana.",
                         newYearIn: "Nowy Rok za %@", happyNewYear: "Szczęśliwego Nowego Roku!")
        case .zhHans:
            return .init(title: "节日", intro: "为 Openbar 添上雪花、彩灯和冬装。",
                         look: "节日外观", lookCaption: "选择“当季”时，从 12 月 1 日显示到 1 月 7 日。",
                         inSeason: "当季", always: "始终", never: "从不",
                         snow: "雪和雪人",
                         snowCaption: "展开的灵动岛里会积雪。用指针推开积雪，或按住空白处拖动来滚雪球。",
                         lights: "彩灯",
                         lightsCaption: "智能体工作时灯光起伏，会话等待时变为琥珀色，完成时亮起绿色。",
                         outfits: "冬装", outfitsCaption: "给伙伴、Openbar 图标和你没有亲自打扮的会话穿上。",
                         visits: "雪橇和烟花", visitsCaption: "雪橇偶尔飞过，新年由烟花开启。",
                         tryIt: "在这里试试", tryItCaption: "向雪人扔个雪球。",
                         stillNote: "已开启减弱动态效果，因此不会飘雪或闪烁。",
                         hide: "隐藏节日外观", show: "显示节日外观",
                         greeting: "Openbar 下雪了", greetingDetail: "打开它，扔个雪球",
                         snowmanTip: "今天已完成：%@。每完成一个，雪人就多一件装扮。",
                         newYearIn: "距新年 %@", happyNewYear: "新年快乐！")
        case .zhTW:
            return .init(title: "節日", intro: "為 Openbar 添上雪花、燈飾和冬裝。",
                         look: "節日外觀", lookCaption: "選擇「當季」時，從 12 月 1 日顯示到 1 月 7 日。",
                         inSeason: "當季", always: "永遠", never: "永不",
                         snow: "雪和雪人",
                         snowCaption: "展開的動態島裡會積雪。用指標推開積雪，或按住空白處拖曳來滾雪球。",
                         lights: "燈飾",
                         lightsCaption: "代理程式工作時燈光起伏，工作階段等待時變成琥珀色，完成時亮起綠色。",
                         outfits: "冬裝", outfitsCaption: "給夥伴、Openbar 圖示和你沒有親自打扮的工作階段穿上。",
                         visits: "雪橇和煙火", visitsCaption: "雪橇偶爾飛過，新年由煙火揭開。",
                         tryIt: "在這裡試試", tryItCaption: "向雪人丟顆雪球。",
                         stillNote: "已開啟減少動態效果，因此不會飄雪或閃爍。",
                         hide: "隱藏節日外觀", show: "顯示節日外觀",
                         greeting: "Openbar 下雪了", greetingDetail: "打開它，丟顆雪球",
                         snowmanTip: "今天已完成：%@。每完成一個，雪人就多一件裝扮。",
                         newYearIn: "距離新年 %@", happyNewYear: "新年快樂！")
        case .zhHK:
            return .init(title: "節日", intro: "為 Openbar 添上雪花、燈飾和冬裝。",
                         look: "節日外觀", lookCaption: "選擇「當季」時，由 12 月 1 日顯示至 1 月 7 日。",
                         inSeason: "當季", always: "永遠", never: "永不",
                         snow: "雪和雪人",
                         snowCaption: "展開的動態島內會積雪。用指標推開積雪，或按住空白位置拖曳來滾雪球。",
                         lights: "燈飾",
                         lightsCaption: "代理程式工作時燈光起伏，工作階段等待時變成琥珀色，完成時亮起綠色。",
                         outfits: "冬裝", outfitsCaption: "給夥伴、Openbar 圖示和你沒有親自打扮的工作階段穿上。",
                         visits: "雪橇和煙花", visitsCaption: "雪橇偶爾飛過，新年由煙花揭開。",
                         tryIt: "在這裏試試", tryItCaption: "向雪人掟個雪球。",
                         stillNote: "已開啟減少動態效果，因此不會飄雪或閃爍。",
                         hide: "隱藏節日外觀", show: "顯示節日外觀",
                         greeting: "Openbar 落雪了", greetingDetail: "打開它，掟個雪球",
                         snowmanTip: "今日已完成：%@。每完成一個，雪人就多一件裝扮。",
                         newYearIn: "距離新年 %@", happyNewYear: "新年快樂！")
        }
    }
}
