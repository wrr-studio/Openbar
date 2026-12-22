// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Words for the shelf's named folders. Windows and Linux carry the same
/// text under windows.files.* in windows/src/i18n/overrides.
struct ShelfFolderStrings {
    let newFolder: String
    let folderName: String
    let create: String
    let emptyFolder: String
    let folderFailed: String
    let moveToFolder: String
    let moveOutOfFolder: String
    let dissolveFolder: String
    let back: String
    let itemsOne: String
    let itemsFew: String
    let itemsMany: String

    /// "3 items", with the form the language wants for that number.
    /// The rules match ShelfTooltipStrings.form(for:).
    func itemCount(_ count: Int, agreement: CountAgreement) -> String {
        let magnitude = abs(count)
        let format: String
        switch agreement {
        case .oneAndMany:
            format = magnitude == 1 ? itemsOne : itemsMany
        case .byWholeNumber:
            format = magnitude == 1 ? itemsOne : (2...4).contains(magnitude) ? itemsFew : itemsMany
        case .oneThenLastDigits:
            let takesFew = (2...4).contains(magnitude % 10) && !(12...14).contains(magnitude % 100)
            format = magnitude == 1 ? itemsOne : takesFew ? itemsFew : itemsMany
        case .byLastDigits:
            if (11...14).contains(magnitude % 100) {
                format = itemsMany
            } else {
                switch magnitude % 10 {
                case 1: format = itemsOne
                case 2, 3, 4: format = itemsFew
                default: format = itemsMany
                }
            }
        }
        return String(format: format, count)
    }
}

extension FeatureStrings {
    static func shelfFolders(_ language: AppLanguage) -> ShelfFolderStrings {
        switch language {
        case .enUS: return ShelfFolderStrings(
            newFolder: "New folder",
            folderName: "Folder name",
            create: "Create",
            emptyFolder: "This folder is empty",
            folderFailed: "Couldn’t create the folder. Check the name or free up space on the shelf.",
            moveToFolder: "Move to folder",
            moveOutOfFolder: "Move out of folder",
            dissolveFolder: "Ungroup folder",
            back: "Back",
            itemsOne: "%d item",
            itemsFew: "%d items",
            itemsMany: "%d items")
        case .ptBR: return ShelfFolderStrings(
            newFolder: "Nova pasta",
            folderName: "Nome da pasta",
            create: "Criar",
            emptyFolder: "Esta pasta está vazia",
            folderFailed: "Não foi possível criar a pasta. Verifique o nome ou libere espaço na prateleira.",
            moveToFolder: "Mover para a pasta",
            moveOutOfFolder: "Tirar da pasta",
            dissolveFolder: "Desagrupar pasta",
            back: "Voltar",
            itemsOne: "%d item",
            itemsFew: "%d itens",
            itemsMany: "%d itens")
        case .es: return ShelfFolderStrings(
            newFolder: "Nueva carpeta",
            folderName: "Nombre de la carpeta",
            create: "Crear",
            emptyFolder: "Esta carpeta está vacía",
            folderFailed: "No se pudo crear la carpeta. Revisa el nombre o libera espacio en el estante.",
            moveToFolder: "Mover a la carpeta",
            moveOutOfFolder: "Sacar de la carpeta",
            dissolveFolder: "Desagrupar carpeta",
            back: "Atrás",
            itemsOne: "%d elemento",
            itemsFew: "%d elementos",
            itemsMany: "%d elementos")
        case .sk: return ShelfFolderStrings(
            newFolder: "Nový priečinok",
            folderName: "Názov priečinka",
            create: "Vytvoriť",
            emptyFolder: "Tento priečinok je prázdny",
            folderFailed: "Priečinok sa nepodarilo vytvoriť. Skontrolujte názov alebo uvoľnite miesto na polici.",
            moveToFolder: "Presunúť do priečinka",
            moveOutOfFolder: "Vybrať z priečinka",
            dissolveFolder: "Zrušiť priečinok",
            back: "Späť",
            itemsOne: "%d položka",
            itemsFew: "%d položky",
            itemsMany: "%d položiek")
        case .de: return ShelfFolderStrings(
            newFolder: "Neuer Ordner",
            folderName: "Ordnername",
            create: "Erstellen",
            emptyFolder: "Dieser Ordner ist leer",
            folderFailed: "Der Ordner konnte nicht erstellt werden. Prüfe den Namen oder schaffe Platz in der Ablage.",
            moveToFolder: "In Ordner verschieben",
            moveOutOfFolder: "Aus dem Ordner nehmen",
            dissolveFolder: "Ordner auflösen",
            back: "Zurück",
            itemsOne: "%d Element",
            itemsFew: "%d Elemente",
            itemsMany: "%d Elemente")
        case .fr: return ShelfFolderStrings(
            newFolder: "Nouveau dossier",
            folderName: "Nom du dossier",
            create: "Créer",
            emptyFolder: "Ce dossier est vide",
            folderFailed: "Impossible de créer le dossier. Vérifiez le nom ou libérez de la place sur l’étagère.",
            moveToFolder: "Déplacer dans un dossier",
            moveOutOfFolder: "Sortir du dossier",
            dissolveFolder: "Dégrouper le dossier",
            back: "Retour",
            itemsOne: "%d élément",
            itemsFew: "%d éléments",
            itemsMany: "%d éléments")
        case .it: return ShelfFolderStrings(
            newFolder: "Nuova cartella",
            folderName: "Nome della cartella",
            create: "Crea",
            emptyFolder: "Questa cartella è vuota",
            folderFailed: "Impossibile creare la cartella. Controlla il nome o libera spazio sul ripiano.",
            moveToFolder: "Sposta nella cartella",
            moveOutOfFolder: "Togli dalla cartella",
            dissolveFolder: "Separa cartella",
            back: "Indietro",
            itemsOne: "%d elemento",
            itemsFew: "%d elementi",
            itemsMany: "%d elementi")
        case .ru: return ShelfFolderStrings(
            newFolder: "Новая папка",
            folderName: "Название папки",
            create: "Создать",
            emptyFolder: "Эта папка пуста",
            folderFailed: "Не удалось создать папку. Проверьте название или освободите место на полке.",
            moveToFolder: "Переместить в папку",
            moveOutOfFolder: "Убрать из папки",
            dissolveFolder: "Разгруппировать папку",
            back: "Назад",
            itemsOne: "%d элемент",
            itemsFew: "%d элемента",
            itemsMany: "%d элементов")
        case .tr: return ShelfFolderStrings(
            newFolder: "Yeni klasör",
            folderName: "Klasör adı",
            create: "Oluştur",
            emptyFolder: "Bu klasör boş",
            folderFailed: "Klasör oluşturulamadı. Adı kontrol edin veya rafta yer açın.",
            moveToFolder: "Klasöre taşı",
            moveOutOfFolder: "Klasörden çıkar",
            dissolveFolder: "Klasörü dağıt",
            back: "Geri",
            itemsOne: "%d öğe",
            itemsFew: "%d öğe",
            itemsMany: "%d öğe")
        case .ja: return ShelfFolderStrings(
            newFolder: "新規フォルダ",
            folderName: "フォルダ名",
            create: "作成",
            emptyFolder: "このフォルダは空です",
            folderFailed: "フォルダを作成できませんでした。名前を確認するか、シェルフの空きを増やしてください。",
            moveToFolder: "フォルダへ移動",
            moveOutOfFolder: "フォルダから出す",
            dissolveFolder: "フォルダを解除",
            back: "戻る",
            itemsOne: "%d 件",
            itemsFew: "%d 件",
            itemsMany: "%d 件")
        case .ko: return ShelfFolderStrings(
            newFolder: "새 폴더",
            folderName: "폴더 이름",
            create: "만들기",
            emptyFolder: "이 폴더는 비어 있습니다",
            folderFailed: "폴더를 만들 수 없습니다. 이름을 확인하거나 선반의 공간을 확보하세요.",
            moveToFolder: "폴더로 이동",
            moveOutOfFolder: "폴더에서 빼기",
            dissolveFolder: "폴더 해제",
            back: "뒤로",
            itemsOne: "%d개 항목",
            itemsFew: "%d개 항목",
            itemsMany: "%d개 항목")
        case .zhHans: return ShelfFolderStrings(
            newFolder: "新建文件夹",
            folderName: "文件夹名称",
            create: "创建",
            emptyFolder: "此文件夹为空",
            folderFailed: "无法创建文件夹。请检查名称，或在暂存架上腾出空间。",
            moveToFolder: "移到文件夹",
            moveOutOfFolder: "移出文件夹",
            dissolveFolder: "取消文件夹",
            back: "返回",
            itemsOne: "%d 项",
            itemsFew: "%d 项",
            itemsMany: "%d 项")
        case .zhTW: return ShelfFolderStrings(
            newFolder: "新增資料夾",
            folderName: "資料夾名稱",
            create: "建立",
            emptyFolder: "此資料夾是空的",
            folderFailed: "無法建立資料夾。請檢查名稱，或在暫存架上騰出空間。",
            moveToFolder: "移到資料夾",
            moveOutOfFolder: "移出資料夾",
            dissolveFolder: "取消資料夾",
            back: "返回",
            itemsOne: "%d 個項目",
            itemsFew: "%d 個項目",
            itemsMany: "%d 個項目")
        case .zhHK: return ShelfFolderStrings(
            newFolder: "新增資料夾",
            folderName: "資料夾名稱",
            create: "建立",
            emptyFolder: "此資料夾是空的",
            folderFailed: "無法建立資料夾。請檢查名稱，或在暫存架上騰出空間。",
            moveToFolder: "移到資料夾",
            moveOutOfFolder: "移出資料夾",
            dissolveFolder: "取消資料夾",
            back: "返回",
            itemsOne: "%d 個項目",
            itemsFew: "%d 個項目",
            itemsMany: "%d 個項目")
        case .uk: return ShelfFolderStrings(
            newFolder: "Нова папка",
            folderName: "Назва папки",
            create: "Створити",
            emptyFolder: "Ця папка порожня",
            folderFailed: "Не вдалося створити папку. Перевірте назву або звільніть місце на полиці.",
            moveToFolder: "Перемістити в папку",
            moveOutOfFolder: "Вийняти з папки",
            dissolveFolder: "Розгрупувати папку",
            back: "Назад",
            itemsOne: "%d елемент",
            itemsFew: "%d елементи",
            itemsMany: "%d елементів")
        case .pl: return ShelfFolderStrings(
            newFolder: "Nowy folder",
            folderName: "Nazwa folderu",
            create: "Utwórz",
            emptyFolder: "Ten folder jest pusty",
            folderFailed: "Nie udało się utworzyć folderu. Sprawdź nazwę lub zwolnij miejsce na półce.",
            moveToFolder: "Przenieś do folderu",
            moveOutOfFolder: "Wyjmij z folderu",
            dissolveFolder: "Rozgrupuj folder",
            back: "Wstecz",
            itemsOne: "%d element",
            itemsFew: "%d elementy",
            itemsMany: "%d elementów")
        }
    }
}
