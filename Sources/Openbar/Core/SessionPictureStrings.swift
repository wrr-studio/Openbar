// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation

/// Pictures between the person and a session (#659): Send to session under a
/// screenshot, and the pictures an agent made on its session's page. The
/// words are those of Windows and Linux.
struct SessionPictureStrings {
    let sendToSession: String
    let newWithPicture: String
    let words: String
    let find: String
    let sessions: String
    let sendToFormat: String
    let sentToFormat: String
    let textOnly: String
    let asking: String
    let ended: String
    let pickFirst: String
    let noMatch: String
    let addAnother: String
    let drawOn: String
    let useInReply: String
    let full: String
    let attached: String
    let cannotRead: String
    let title: String
    let showFormat: String
    let open: String
    let copy: String
    let reveal: String
    let reply: String
    let changed: String
    let gone: String
    let previous: String
    let next: String
    let compare: String
    let before: String
    let after: String
    let failed: String

    func sendTo(_ name: String) -> String { String(format: sendToFormat, name) }
    func sentTo(_ name: String) -> String { String(format: sentToFormat, name) }
    func show(_ name: String) -> String { String(format: showFormat, name) }

    static func forLanguage(_ language: AppLanguage) -> SessionPictureStrings {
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

extension SessionPictureStrings {
    static let enUS = SessionPictureStrings(
        sendToSession: "Send to session",
        newWithPicture: "New session with this picture",
        words: "Add a few words",
        find: "Find a session",
        sessions: "Sessions",
        sendToFormat: "Send to %@",
        sentToFormat: "Sent to %@",
        textOnly: "Takes text only",
        asking: "Waits for your answer",
        ended: "That session has ended. Pick another one.",
        pickFirst: "Pick a session first.",
        noMatch: "No session matches.",
        addAnother: "Add another screenshot",
        drawOn: "Draw on the picture",
        useInReply: "Put in the reply",
        full: "Up to 5 images per message",
        attached: "Attached images",
        cannotRead: "Cannot read image",
        title: "Pictures from this turn",
        showFormat: "Show %@ large",
        open: "Open",
        copy: "Copy",
        reveal: "Show in Finder",
        reply: "Reply about this",
        changed: "This file has changed since the turn ended.",
        gone: "This picture can’t be shown. It may be gone or not finished yet.",
        previous: "Previous picture",
        next: "Next picture",
        compare: "Compare before and after",
        before: "Before",
        after: "After",
        failed: "That didn’t work with this picture."
    )

    static let ptBR = SessionPictureStrings(
        sendToSession: "Enviar para a sessão",
        newWithPicture: "Nova sessão com esta imagem",
        words: "Adicione algumas palavras",
        find: "Buscar uma sessão",
        sessions: "Sessões",
        sendToFormat: "Enviar para %@",
        sentToFormat: "Enviado para %@",
        textOnly: "Aceita só texto",
        asking: "Aguarda sua resposta",
        ended: "Essa sessão terminou. Escolha outra.",
        pickFirst: "Escolha uma sessão primeiro.",
        noMatch: "Nenhuma sessão corresponde.",
        addAnother: "Adicionar outra captura",
        drawOn: "Desenhar na imagem",
        useInReply: "Colocar na resposta",
        full: "Até 5 imagens por mensagem",
        attached: "Imagens anexadas",
        cannotRead: "Não é possível ler a imagem",
        title: "Imagens deste turno",
        showFormat: "Mostrar %@ ampliada",
        open: "Abrir",
        copy: "Copiar",
        reveal: "Mostrar no Finder",
        reply: "Responder sobre isto",
        changed: "Este arquivo mudou desde o fim do turno.",
        gone: "Não é possível mostrar esta imagem. Ela pode ter sumido ou ainda não estar pronta.",
        previous: "Imagem anterior",
        next: "Próxima imagem",
        compare: "Comparar antes e depois",
        before: "Antes",
        after: "Depois",
        failed: "Não foi possível fazer isso com esta imagem."
    )

    static let tr = SessionPictureStrings(
        sendToSession: "Oturuma gönder",
        newWithPicture: "Bu resimle yeni oturum",
        words: "Birkaç söz ekleyin",
        find: "Oturum bul",
        sessions: "Oturumlar",
        sendToFormat: "Gönder: %@",
        sentToFormat: "Gönderildi: %@",
        textOnly: "Yalnızca metin alır",
        asking: "Yanıtınızı bekliyor",
        ended: "Bu oturum sona erdi. Başka birini seçin.",
        pickFirst: "Önce bir oturum seçin.",
        noMatch: "Eşleşen oturum yok.",
        addAnother: "Başka bir ekran görüntüsü ekle",
        drawOn: "Resmin üzerine çiz",
        useInReply: "Yanıta ekle",
        full: "Mesaj başına en fazla 5 görüntü",
        attached: "Eklendiği görüntüler",
        cannotRead: "Görüntü okunamıyor",
        title: "Bu turdaki resimler",
        showFormat: "%@ resmini büyük göster",
        open: "Aç",
        copy: "Kopyala",
        reveal: "Finder’da Göster",
        reply: "Bununla ilgili yanıtla",
        changed: "Bu dosya tur bittiğinden beri değişti.",
        gone: "Bu resim gösterilemiyor. Silinmiş ya da henüz tamamlanmamış olabilir.",
        previous: "Önceki resim",
        next: "Sonraki resim",
        compare: "Öncesi ve sonrasını karşılaştır",
        before: "Önce",
        after: "Sonra",
        failed: "Bu resimle yapılamadı."
    )

    static let ru = SessionPictureStrings(
        sendToSession: "Отправить в сессию",
        newWithPicture: "Новая сессия с этим изображением",
        words: "Добавьте пару слов",
        find: "Найти сессию",
        sessions: "Сессии",
        sendToFormat: "Отправить: %@",
        sentToFormat: "Отправлено: %@",
        textOnly: "Принимает только текст",
        asking: "Ждёт вашего ответа",
        ended: "Эта сессия завершилась. Выберите другую.",
        pickFirst: "Сначала выберите сессию.",
        noMatch: "Подходящих сессий нет.",
        addAnother: "Добавить ещё один снимок",
        drawOn: "Рисовать на изображении",
        useInReply: "Вставить в ответ",
        full: "До 5 изображений в сообщении",
        attached: "Прикрепленные изображения",
        cannotRead: "Не удается прочитать изображение",
        title: "Изображения этого хода",
        showFormat: "Показать %@ крупно",
        open: "Открыть",
        copy: "Копировать",
        reveal: "Показать в Finder",
        reply: "Ответить об этом",
        changed: "Файл изменился после окончания хода.",
        gone: "Изображение нельзя показать. Возможно, оно удалено или ещё не готово.",
        previous: "Предыдущее изображение",
        next: "Следующее изображение",
        compare: "Сравнить до и после",
        before: "До",
        after: "После",
        failed: "С этим изображением не получилось."
    )

    static let es = SessionPictureStrings(
        sendToSession: "Enviar a la sesión",
        newWithPicture: "Nueva sesión con esta imagen",
        words: "Añade unas palabras",
        find: "Buscar una sesión",
        sessions: "Sesiones",
        sendToFormat: "Enviar a %@",
        sentToFormat: "Enviado a %@",
        textOnly: "Solo admite texto",
        asking: "Espera tu respuesta",
        ended: "Esa sesión ha terminado. Elige otra.",
        pickFirst: "Elige primero una sesión.",
        noMatch: "Ninguna sesión coincide.",
        addAnother: "Añadir otra captura",
        drawOn: "Dibujar en la imagen",
        useInReply: "Poner en la respuesta",
        full: "Hasta 5 imágenes por mensaje",
        attached: "Imágenes adjuntas",
        cannotRead: "No se puede leer la imagen",
        title: "Imágenes de este turno",
        showFormat: "Ver %@ en grande",
        open: "Abrir",
        copy: "Copiar",
        reveal: "Mostrar en el Finder",
        reply: "Responder sobre esto",
        changed: "Este archivo ha cambiado desde que terminó el turno.",
        gone: "No se puede mostrar esta imagen. Puede que ya no exista o que no esté terminada.",
        previous: "Imagen anterior",
        next: "Imagen siguiente",
        compare: "Comparar antes y después",
        before: "Antes",
        after: "Después",
        failed: "No se pudo hacer con esta imagen."
    )

    static let sk = SessionPictureStrings(
        sendToSession: "Odoslať do relácie",
        newWithPicture: "Nová relácia s týmto obrázkom",
        words: "Pridajte pár slov",
        find: "Nájsť reláciu",
        sessions: "Relácie",
        sendToFormat: "Odoslať do: %@",
        sentToFormat: "Odoslané do: %@",
        textOnly: "Prijíma iba text",
        asking: "Čaká na vašu odpoveď",
        ended: "Táto relácia sa skončila. Vyberte inú.",
        pickFirst: "Najprv vyberte reláciu.",
        noMatch: "Žiadna relácia nezodpovedá.",
        addAnother: "Pridať ďalšiu snímku",
        drawOn: "Kresliť na obrázok",
        useInReply: "Vložiť do odpovede",
        full: "Až 5 obrázkov na správu",
        attached: "Priložené obrázky",
        cannotRead: "Nie je možné čítať obrázok",
        title: "Obrázky z tohto ťahu",
        showFormat: "Zobraziť %@ vo veľkom",
        open: "Otvoriť",
        copy: "Kopírovať",
        reveal: "Zobraziť vo Finderi",
        reply: "Odpovedať na toto",
        changed: "Tento súbor sa od konca ťahu zmenil.",
        gone: "Tento obrázok sa nedá zobraziť. Možno už neexistuje alebo ešte nie je hotový.",
        previous: "Predchádzajúci obrázok",
        next: "Ďalší obrázok",
        compare: "Porovnať pred a po",
        before: "Pred",
        after: "Po",
        failed: "S týmto obrázkom sa to nepodarilo."
    )

    static let de = SessionPictureStrings(
        sendToSession: "An Sitzung senden",
        newWithPicture: "Neue Sitzung mit diesem Bild",
        words: "Ein paar Worte dazu",
        find: "Sitzung suchen",
        sessions: "Sitzungen",
        sendToFormat: "An %@ senden",
        sentToFormat: "An %@ gesendet",
        textOnly: "Nimmt nur Text an",
        asking: "Wartet auf deine Antwort",
        ended: "Diese Sitzung ist beendet. Wähle eine andere.",
        pickFirst: "Wähle zuerst eine Sitzung.",
        noMatch: "Keine passende Sitzung.",
        addAnother: "Weiteren Screenshot hinzufügen",
        drawOn: "Auf dem Bild zeichnen",
        useInReply: "In die Antwort einfügen",
        full: "Bis zu 5 Bilder pro Nachricht",
        attached: "Angehängte Bilder",
        cannotRead: "Bild kann nicht gelesen werden",
        title: "Bilder aus diesem Durchgang",
        showFormat: "%@ groß anzeigen",
        open: "Öffnen",
        copy: "Kopieren",
        reveal: "Im Finder zeigen",
        reply: "Darauf antworten",
        changed: "Diese Datei wurde seit dem Ende des Durchgangs geändert.",
        gone: "Dieses Bild kann nicht angezeigt werden. Vielleicht fehlt es oder ist noch nicht fertig.",
        previous: "Vorheriges Bild",
        next: "Nächstes Bild",
        compare: "Vorher und nachher vergleichen",
        before: "Vorher",
        after: "Nachher",
        failed: "Das hat mit diesem Bild nicht geklappt."
    )

    static let fr = SessionPictureStrings(
        sendToSession: "Envoyer à la session",
        newWithPicture: "Nouvelle session avec cette image",
        words: "Ajoutez quelques mots",
        find: "Rechercher une session",
        sessions: "Sessions",
        sendToFormat: "Envoyer à %@",
        sentToFormat: "Envoyé à %@",
        textOnly: "N’accepte que du texte",
        asking: "Attend votre réponse",
        ended: "Cette session est terminée. Choisissez-en une autre.",
        pickFirst: "Choisissez d’abord une session.",
        noMatch: "Aucune session ne correspond.",
        addAnother: "Ajouter une autre capture",
        drawOn: "Dessiner sur l’image",
        useInReply: "Mettre dans la réponse",
        full: "Jusqu'à 5 images par message",
        attached: "Images attachées",
        cannotRead: "Impossible de lire l'image",
        title: "Images de ce tour",
        showFormat: "Afficher %@ en grand",
        open: "Ouvrir",
        copy: "Copier",
        reveal: "Afficher dans le Finder",
        reply: "Répondre à ce sujet",
        changed: "Ce fichier a changé depuis la fin du tour.",
        gone: "Impossible d’afficher cette image. Elle a peut-être disparu ou n’est pas encore terminée.",
        previous: "Image précédente",
        next: "Image suivante",
        compare: "Comparer avant et après",
        before: "Avant",
        after: "Après",
        failed: "Cela n’a pas fonctionné avec cette image."
    )

    static let it = SessionPictureStrings(
        sendToSession: "Invia alla sessione",
        newWithPicture: "Nuova sessione con questa immagine",
        words: "Aggiungi qualche parola",
        find: "Trova una sessione",
        sessions: "Sessioni",
        sendToFormat: "Invia a %@",
        sentToFormat: "Inviato a %@",
        textOnly: "Accetta solo testo",
        asking: "Attende la tua risposta",
        ended: "Quella sessione è terminata. Scegline un’altra.",
        pickFirst: "Scegli prima una sessione.",
        noMatch: "Nessuna sessione corrisponde.",
        addAnother: "Aggiungi un altro screenshot",
        drawOn: "Disegna sull’immagine",
        useInReply: "Inserisci nella risposta",
        full: "Fino a 5 immagini per messaggio",
        attached: "Immagini allegate",
        cannotRead: "Impossibile leggere l'immagine",
        title: "Immagini di questo turno",
        showFormat: "Mostra %@ in grande",
        open: "Apri",
        copy: "Copia",
        reveal: "Mostra nel Finder",
        reply: "Rispondi su questo",
        changed: "Questo file è cambiato dalla fine del turno.",
        gone: "Impossibile mostrare questa immagine. Potrebbe non esserci più o non essere ancora pronta.",
        previous: "Immagine precedente",
        next: "Immagine successiva",
        compare: "Confronta prima e dopo",
        before: "Prima",
        after: "Dopo",
        failed: "Non è riuscito con questa immagine."
    )

    static let ja = SessionPictureStrings(
        sendToSession: "セッションに送る",
        newWithPicture: "この画像で新しいセッション",
        words: "ひとこと添える",
        find: "セッションを検索",
        sessions: "セッション",
        sendToFormat: "%@ に送る",
        sentToFormat: "%@ に送りました",
        textOnly: "テキストのみ受け付けます",
        asking: "あなたの返答を待っています",
        ended: "そのセッションは終了しました。別のセッションを選んでください。",
        pickFirst: "先にセッションを選んでください。",
        noMatch: "一致するセッションはありません。",
        addAnother: "スクリーンショットを追加",
        drawOn: "画像に描く",
        useInReply: "返信に入れる",
        full: "メッセージごとに最大5枚の画像",
        attached: "添付画像",
        cannotRead: "画像を読み取れません",
        title: "このターンの画像",
        showFormat: "%@ を大きく表示",
        open: "開く",
        copy: "コピー",
        reveal: "Finderに表示",
        reply: "これについて返信",
        changed: "ターンの終了後にこのファイルは変更されました。",
        gone: "この画像は表示できません。削除されたか、まだ完成していない可能性があります。",
        previous: "前の画像",
        next: "次の画像",
        compare: "前後を比較",
        before: "前",
        after: "後",
        failed: "この画像ではできませんでした。"
    )

    static let ko = SessionPictureStrings(
        sendToSession: "세션으로 보내기",
        newWithPicture: "이 그림으로 새 세션",
        words: "몇 마디 덧붙이기",
        find: "세션 찾기",
        sessions: "세션",
        sendToFormat: "%@(으)로 보내기",
        sentToFormat: "%@(으)로 보냄",
        textOnly: "텍스트만 받습니다",
        asking: "답변을 기다리는 중",
        ended: "그 세션은 끝났습니다. 다른 세션을 고르세요.",
        pickFirst: "먼저 세션을 고르세요.",
        noMatch: "일치하는 세션이 없습니다.",
        addAnother: "스크린샷 하나 더 추가",
        drawOn: "그림에 그리기",
        useInReply: "답장에 넣기",
        full: "메시지당 최대 5개 이미지",
        attached: "첨부된 이미지",
        cannotRead: "이미지를 읽을 수 없음",
        title: "이번 턴의 그림",
        showFormat: "%@ 크게 보기",
        open: "열기",
        copy: "복사",
        reveal: "Finder에서 보기",
        reply: "이것에 대해 답장",
        changed: "턴이 끝난 뒤 이 파일이 바뀌었습니다.",
        gone: "이 그림을 표시할 수 없습니다. 없어졌거나 아직 완성되지 않았을 수 있습니다.",
        previous: "이전 그림",
        next: "다음 그림",
        compare: "전후 비교",
        before: "전",
        after: "후",
        failed: "이 그림으로는 할 수 없었습니다."
    )

    static let uk = SessionPictureStrings(
        sendToSession: "Надіслати в сесію",
        newWithPicture: "Нова сесія з цим зображенням",
        words: "Додайте кілька слів",
        find: "Знайти сесію",
        sessions: "Сесії",
        sendToFormat: "Надіслати: %@",
        sentToFormat: "Надіслано: %@",
        textOnly: "Приймає лише текст",
        asking: "Чекає на вашу відповідь",
        ended: "Ця сесія завершилася. Виберіть іншу.",
        pickFirst: "Спершу виберіть сесію.",
        noMatch: "Немає відповідних сесій.",
        addAnother: "Додати ще один знімок",
        drawOn: "Малювати на зображенні",
        useInReply: "Додати у відповідь",
        full: "До 5 зображень у повідомленні",
        attached: "Прикреплені зображення",
        cannotRead: "Неможливо прочитати зображення",
        title: "Зображення цього ходу",
        showFormat: "Показати %@ у великому розмірі",
        open: "Відкрити",
        copy: "Копіювати",
        reveal: "Показати у Finder",
        reply: "Відповісти про це",
        changed: "Файл змінився після завершення ходу.",
        gone: "Зображення не можна показати. Можливо, його вже немає або воно ще не готове.",
        previous: "Попереднє зображення",
        next: "Наступне зображення",
        compare: "Порівняти до і після",
        before: "До",
        after: "Після",
        failed: "З цим зображенням не вдалося."
    )

    static let pl = SessionPictureStrings(
        sendToSession: "Wyślij do sesji",
        newWithPicture: "Nowa sesja z tym obrazem",
        words: "Dodaj kilka słów",
        find: "Znajdź sesję",
        sessions: "Sesje",
        sendToFormat: "Wyślij do: %@",
        sentToFormat: "Wysłano do: %@",
        textOnly: "Przyjmuje tylko tekst",
        asking: "Czeka na Twoją odpowiedź",
        ended: "Ta sesja się zakończyła. Wybierz inną.",
        pickFirst: "Najpierw wybierz sesję.",
        noMatch: "Żadna sesja nie pasuje.",
        addAnother: "Dodaj kolejny zrzut ekranu",
        drawOn: "Rysuj na obrazie",
        useInReply: "Wstaw do odpowiedzi",
        full: "Maksymalnie 5 obrazów w wiadomości",
        attached: "Dołączone obrazy",
        cannotRead: "Nie można odczytać obrazu",
        title: "Obrazy z tej tury",
        showFormat: "Pokaż %@ w dużym rozmiarze",
        open: "Otwórz",
        copy: "Kopiuj",
        reveal: "Pokaż w Finderze",
        reply: "Odpowiedz na to",
        changed: "Ten plik zmienił się od końca tury.",
        gone: "Nie można pokazać tego obrazu. Mógł zniknąć albo nie jest jeszcze gotowy.",
        previous: "Poprzedni obraz",
        next: "Następny obraz",
        compare: "Porównaj przed i po",
        before: "Przed",
        after: "Po",
        failed: "Nie udało się tego zrobić z tym obrazem."
    )

    static let zhHans = SessionPictureStrings(
        sendToSession: "发送到会话",
        newWithPicture: "用这张图片新建会话",
        words: "添加几句话",
        find: "查找会话",
        sessions: "会话",
        sendToFormat: "发送到 %@",
        sentToFormat: "已发送到 %@",
        textOnly: "仅接受文字",
        asking: "正在等待你的答复",
        ended: "该会话已结束，请选择其他会话。",
        pickFirst: "请先选择一个会话。",
        noMatch: "没有匹配的会话。",
        addAnother: "再添加一张截图",
        drawOn: "在图片上绘制",
        useInReply: "放入回复",
        full: "每条消息最多可发送 5 张图片",
        attached: "已附加的图像",
        cannotRead: "无法读取图像",
        title: "本轮的图片",
        showFormat: "放大显示 %@",
        open: "打开",
        copy: "复制",
        reveal: "在访达中显示",
        reply: "就此回复",
        changed: "本轮结束后，此文件已更改。",
        gone: "无法显示这张图片。它可能已被删除或尚未完成。",
        previous: "上一张图片",
        next: "下一张图片",
        compare: "对比前后",
        before: "之前",
        after: "之后",
        failed: "无法对这张图片执行此操作。"
    )

    static let zhTW = SessionPictureStrings(
        sendToSession: "傳送到工作階段",
        newWithPicture: "用這張圖片新增工作階段",
        words: "加上幾句話",
        find: "尋找工作階段",
        sessions: "工作階段",
        sendToFormat: "傳送到 %@",
        sentToFormat: "已傳送到 %@",
        textOnly: "僅接受文字",
        asking: "正在等待你的答覆",
        ended: "該工作階段已結束，請選擇其他工作階段。",
        pickFirst: "請先選擇一個工作階段。",
        noMatch: "沒有符合的工作階段。",
        addAnother: "再加入一張螢幕截圖",
        drawOn: "在圖片上繪製",
        useInReply: "放入回覆",
        full: "每則訊息最多可附加 5 張圖片",
        attached: "已附加的圖片",
        cannotRead: "無法讀取圖片",
        title: "本回合的圖片",
        showFormat: "放大顯示 %@",
        open: "開啟",
        copy: "複製",
        reveal: "在 Finder 中顯示",
        reply: "就此回覆",
        changed: "本回合結束後，此檔案已變更。",
        gone: "無法顯示這張圖片。它可能已被刪除或尚未完成。",
        previous: "上一張圖片",
        next: "下一張圖片",
        compare: "比較前後",
        before: "之前",
        after: "之後",
        failed: "無法對這張圖片執行此操作。"
    )

    static let zhHK = SessionPictureStrings(
        sendToSession: "傳送到工作階段",
        newWithPicture: "用這張圖片新增工作階段",
        words: "加上幾句說話",
        find: "尋找工作階段",
        sessions: "工作階段",
        sendToFormat: "傳送到 %@",
        sentToFormat: "已傳送到 %@",
        textOnly: "只接受文字",
        asking: "正在等待你的答覆",
        ended: "該工作階段已結束，請選擇其他工作階段。",
        pickFirst: "請先選擇一個工作階段。",
        noMatch: "沒有相符的工作階段。",
        addAnother: "再加入一張螢幕截圖",
        drawOn: "在圖片上繪畫",
        useInReply: "放入回覆",
        full: "每則訊息最多可附加 5 張圖片",
        attached: "已附加的圖片",
        cannotRead: "無法讀取圖片",
        title: "本回合的圖片",
        showFormat: "放大顯示 %@",
        open: "開啟",
        copy: "複製",
        reveal: "在 Finder 中顯示",
        reply: "就此回覆",
        changed: "本回合結束後，此檔案已變更。",
        gone: "無法顯示這張圖片。它可能已被刪除或尚未完成。",
        previous: "上一張圖片",
        next: "下一張圖片",
        compare: "比較前後",
        before: "之前",
        after: "之後",
        failed: "無法對這張圖片執行此操作。"
    )
}
