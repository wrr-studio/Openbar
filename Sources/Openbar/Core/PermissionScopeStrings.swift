// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Words for the privacy pages of macOS 27.3, where a permission can cover
/// chosen apps or folders only. The names of the pages and of the Choose Apps
/// button are Apple's own, from support.apple.com/149699 in each language.
struct PermissionScopeStrings {
    let privacy: String
    let appControl: String
    let fullDisk: String
    let stepAdd: String
    let stepChoose: String
    let stepConfirm: String
    let stepWiden: String
    let staleHint: String
    let partial: String
    let partialFolders: String
    let partialNote: String
    let everyAppNote: String
    let deniedFormat: String
    let usesFormat: String
    let diskHint: String

    var appControlPath: String { "\(privacy) › \(appControl)" }
    var fullDiskPath: String { "\(privacy) › \(fullDisk)" }
    var uses: String { String(format: usesFormat, appControl) }
    var diskSteps: String { "\(fullDiskPath)\n\(diskHint)" }
    func denied(_ app: String) -> String { String(format: deniedFormat, app) }

    /// What to do on the page, in order. Someone who allowed chosen apps has
    /// to add Openbar again to allow every app.
    func steps(widening: Bool) -> [String] {
        widening ? [appControlPath, stepWiden, stepConfirm] : [appControlPath, stepAdd, stepChoose, stepConfirm]
    }
}

extension FeatureStrings {
    static func permissionScope(_ language: AppLanguage) -> PermissionScopeStrings {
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

extension PermissionScopeStrings {
    static let enUS = PermissionScopeStrings(
        privacy: "Privacy & Security",
        appControl: "System & App Protection Override",
        fullDisk: "Full Disk Access",
        stepAdd: "Add Openbar with + if it isn’t in the list.",
        stepChoose: "Allow every app, or click Choose Apps and pick them yourself.",
        stepConfirm: "Confirm with your password or Touch ID, then come back here.",
        stepWiden: "Remove Openbar with −, add it again with + and allow every app.",
        staleHint: "Already in the list? Remove it with −, then add it again.",
        partial: "Allowed for some apps",
        partialFolders: "Allowed for some folders",
        partialNote: "Openbar works only in the apps you chose.",
        everyAppNote: "This works only when Openbar is allowed to control every app.",
        deniedFormat: "Openbar isn’t allowed to control %@.",
        usesFormat: "Uses the “%@” permission.",
        diskHint: "Add Openbar with + if it isn’t in the list. You can choose only the folders you need. Access only applies after you reopen the app."
    )

    static let ptBR = PermissionScopeStrings(
        privacy: "Privacidade e Segurança",
        appControl: "Ignorar a Proteção do Sistema e dos Apps",
        fullDisk: "Acesso Total ao Disco",
        stepAdd: "Adicione o Openbar com + se ele não estiver na lista.",
        stepChoose: "Permita todos os apps ou clique em Escolher Apps e selecione quais.",
        stepConfirm: "Confirme com a senha ou o Touch ID e volte para cá.",
        stepWiden: "Remova o Openbar com −, adicione de novo com + e permita todos os apps.",
        staleHint: "Já está na lista? Remova com − e adicione de novo.",
        partial: "Permitido para alguns apps",
        partialFolders: "Permitido para algumas pastas",
        partialNote: "O Openbar só funciona nos apps que você escolheu.",
        everyAppNote: "Isto só funciona quando o Openbar pode controlar todos os apps.",
        deniedFormat: "O Openbar não tem permissão para controlar %@.",
        usesFormat: "Usa a permissão “%@”.",
        diskHint: "Adicione o Openbar com + se ele não estiver na lista. Você pode escolher só as pastas necessárias. O acesso só vale depois de reabrir o app."
    )

    static let tr = PermissionScopeStrings(
        privacy: "Gizlilik ve Güvenlik",
        appControl: "Sistem ve Uygulama Korumasını Geçersiz Kılma",
        fullDisk: "Tam Disk Erişimi",
        stepAdd: "Openbar listede yoksa + ile ekleyin.",
        stepChoose: "Tüm uygulamalara izin verin veya Uygulamaları Seç’i tıklayıp kendiniz seçin.",
        stepConfirm: "Parolanızla veya Touch ID ile onaylayın, sonra buraya dönün.",
        stepWiden: "Openbar’ı − ile kaldırın, + ile yeniden ekleyin ve tüm uygulamalara izin verin.",
        staleHint: "Zaten listede mi? − ile kaldırıp yeniden ekleyin.",
        partial: "Bazı uygulamalar için izinli",
        partialFolders: "Bazı klasörler için izinli",
        partialNote: "Openbar yalnızca seçtiğiniz uygulamalarda çalışır.",
        everyAppNote: "Bu, yalnızca Openbar’ın tüm uygulamaları denetlemesine izin verildiğinde çalışır.",
        deniedFormat: "Openbar’ın şu uygulamayı denetleme izni yok: %@.",
        usesFormat: "“%@” iznini kullanır.",
        diskHint: "Openbar listede yoksa + ile ekleyin. Yalnızca gereken klasörleri seçebilirsiniz. Erişim, uygulamayı yeniden açınca geçerli olur."
    )

    static let ru = PermissionScopeStrings(
        privacy: "Конфиденциальность и безопасность",
        appControl: "Обход защиты системы и приложений",
        fullDisk: "Полный доступ к диску",
        stepAdd: "Добавьте Openbar кнопкой «+», если его нет в списке.",
        stepChoose: "Разрешите все приложения или нажмите «Выбрать приложения» и отметьте нужные.",
        stepConfirm: "Подтвердите паролем или Touch ID и вернитесь сюда.",
        stepWiden: "Удалите Openbar кнопкой «−», добавьте снова кнопкой «+» и разрешите все приложения.",
        staleHint: "Уже есть в списке? Удалите кнопкой «−» и добавьте снова.",
        partial: "Разрешено для некоторых приложений",
        partialFolders: "Разрешено для некоторых папок",
        partialNote: "Openbar работает только в выбранных вами приложениях.",
        everyAppNote: "Это работает, только когда Openbar разрешено управлять всеми приложениями.",
        deniedFormat: "Openbar не разрешено управлять приложением %@.",
        usesFormat: "Использует разрешение «%@».",
        diskHint: "Добавьте Openbar кнопкой «+», если его нет в списке. Можно выбрать только нужные папки. Доступ начнёт действовать после повторного открытия приложения."
    )

    static let es = PermissionScopeStrings(
        privacy: "Privacidad y seguridad",
        appControl: "Anulación de las protecciones del sistema y las apps",
        fullDisk: "Acceso completo al disco",
        stepAdd: "Añade Openbar con + si no está en la lista.",
        stepChoose: "Permite todas las apps o haz clic en Seleccionar apps y elígelas tú.",
        stepConfirm: "Confirma con tu contraseña o Touch ID y vuelve aquí.",
        stepWiden: "Quita Openbar con −, añádelo otra vez con + y permite todas las apps.",
        staleHint: "¿Ya está en la lista? Quítalo con − y añádelo otra vez.",
        partial: "Permitido en algunas apps",
        partialFolders: "Permitido en algunas carpetas",
        partialNote: "Openbar funciona solo en las apps que elegiste.",
        everyAppNote: "Esto solo funciona cuando Openbar puede controlar todas las apps.",
        deniedFormat: "Openbar no tiene permiso para controlar %@.",
        usesFormat: "Usa el permiso «%@».",
        diskHint: "Añade Openbar con + si no está en la lista. Puedes elegir solo las carpetas necesarias. El acceso se aplica al volver a abrir la app."
    )

    static let sk = PermissionScopeStrings(
        privacy: "Súkromie a bezpečnosť",
        appControl: "Obchádzanie ochrany systému a apiek",
        fullDisk: "Plný prístup k disku",
        stepAdd: "Ak Openbar nie je v zozname, pridajte ho tlačidlom +.",
        stepChoose: "Povoľte všetky apky alebo kliknite na Vybrať apky a vyberte ich sami.",
        stepConfirm: "Potvrďte heslom alebo cez Touch ID a vráťte sa sem.",
        stepWiden: "Odstráňte Openbar tlačidlom −, znova ho pridajte tlačidlom + a povoľte všetky apky.",
        staleHint: "Už je v zozname? Odstráňte ho tlačidlom − a pridajte znova.",
        partial: "Povolené pre niektoré apky",
        partialFolders: "Povolené pre niektoré priečinky",
        partialNote: "Openbar funguje iba v apkách, ktoré ste vybrali.",
        everyAppNote: "Toto funguje, iba keď Openbar smie ovládať všetky apky.",
        deniedFormat: "Openbar nemá povolenie ovládať %@.",
        usesFormat: "Používa povolenie „%@“.",
        diskHint: "Ak Openbar nie je v zozname, pridajte ho tlačidlom +. Môžete vybrať iba potrebné priečinky. Prístup začne platiť po opätovnom otvorení apky."
    )

    static let de = PermissionScopeStrings(
        privacy: "Datenschutz & Sicherheit",
        appControl: "Umgehen von Schutzfunktionen für System und Apps",
        fullDisk: "Festplattenvollzugriff",
        stepAdd: "Füge Openbar mit + hinzu, falls es nicht in der Liste steht.",
        stepChoose: "Erlaube alle Apps oder klicke auf „Apps auswählen“ und wähle sie selbst.",
        stepConfirm: "Bestätige mit Passwort oder Touch ID und komm hierher zurück.",
        stepWiden: "Entferne Openbar mit −, füge es mit + wieder hinzu und erlaube alle Apps.",
        staleHint: "Schon in der Liste? Mit − entfernen und neu hinzufügen.",
        partial: "Für einige Apps erlaubt",
        partialFolders: "Für einige Ordner erlaubt",
        partialNote: "Openbar funktioniert nur in den Apps, die du ausgewählt hast.",
        everyAppNote: "Das funktioniert nur, wenn Openbar alle Apps steuern darf.",
        deniedFormat: "Openbar darf %@ nicht steuern.",
        usesFormat: "Nutzt die Berechtigung „%@“.",
        diskHint: "Füge Openbar mit + hinzu, falls es nicht in der Liste steht. Du kannst nur die nötigen Ordner auswählen. Der Zugriff gilt erst nach dem erneuten Öffnen der App."
    )

    static let fr = PermissionScopeStrings(
        privacy: "Confidentialité et sécurité",
        appControl: "Ignorer les protections du système et des apps",
        fullDisk: "Accès complet au disque",
        stepAdd: "Ajoutez Openbar avec + s’il n’est pas dans la liste.",
        stepChoose: "Autorisez toutes les apps, ou cliquez sur Choisir des apps et sélectionnez-les.",
        stepConfirm: "Confirmez avec votre mot de passe ou Touch ID, puis revenez ici.",
        stepWiden: "Retirez Openbar avec −, ajoutez-le à nouveau avec + et autorisez toutes les apps.",
        staleHint: "Déjà dans la liste\u{00A0}? Retirez-le avec −, puis ajoutez-le à nouveau.",
        partial: "Autorisé pour certaines apps",
        partialFolders: "Autorisé pour certains dossiers",
        partialNote: "Openbar fonctionne uniquement dans les apps que vous avez choisies.",
        everyAppNote: "Cela fonctionne uniquement si Openbar peut contrôler toutes les apps.",
        deniedFormat: "Openbar n’est pas autorisé à contrôler %@.",
        usesFormat: "Utilise l’autorisation «\u{00A0}%@\u{00A0}».",
        diskHint: "Ajoutez Openbar avec + s’il n’est pas dans la liste. Vous pouvez choisir uniquement les dossiers nécessaires. L’accès s’applique après la réouverture de l’app."
    )

    static let it = PermissionScopeStrings(
        privacy: "Privacy e sicurezza",
        appControl: "Ignora protezioni di sistema e app",
        fullDisk: "Accesso completo al disco",
        stepAdd: "Aggiungi Openbar con + se non è nell’elenco.",
        stepChoose: "Consenti tutte le app oppure fai clic su Scegli app e selezionale tu.",
        stepConfirm: "Conferma con la password o Touch ID, poi torna qui.",
        stepWiden: "Rimuovi Openbar con −, aggiungilo di nuovo con + e consenti tutte le app.",
        staleHint: "È già nell’elenco? Rimuovilo con − e aggiungilo di nuovo.",
        partial: "Consentito per alcune app",
        partialFolders: "Consentito per alcune cartelle",
        partialNote: "Openbar funziona solo nelle app che hai scelto.",
        everyAppNote: "Funziona solo quando Openbar può controllare tutte le app.",
        deniedFormat: "Openbar non può controllare %@.",
        usesFormat: "Usa il permesso “%@”.",
        diskHint: "Aggiungi Openbar con + se non è nell’elenco. Puoi scegliere solo le cartelle necessarie. L’accesso vale dopo aver riaperto l’app."
    )

    static let ja = PermissionScopeStrings(
        privacy: "プライバシーとセキュリティ",
        appControl: "システムとアプリの保護の上書き",
        fullDisk: "フルディスクアクセス",
        stepAdd: "リストにない場合は「+」でOpenbarを追加してください。",
        stepChoose: "すべてのアプリを許可するか、「アプリを選択」をクリックして選んでください。",
        stepConfirm: "パスワードまたはTouch IDで確認し、ここに戻ってください。",
        stepWiden: "「−」でOpenbarを削除し、「+」で追加し直して、すべてのアプリを許可してください。",
        staleHint: "すでにリストにありますか？「−」で削除してから追加し直してください。",
        partial: "一部のアプリで許可",
        partialFolders: "一部のフォルダで許可",
        partialNote: "Openbarは選択したアプリでのみ動作します。",
        everyAppNote: "Openbarにすべてのアプリの制御を許可した場合にのみ動作します。",
        deniedFormat: "Openbarには%@の制御が許可されていません。",
        usesFormat: "「%@」の権限を使います。",
        diskHint: "リストにない場合は「+」でOpenbarを追加してください。必要なフォルダだけを選べます。アクセスはアプリを開き直すと有効になります。"
    )

    static let ko = PermissionScopeStrings(
        privacy: "개인정보 보호 및 보안",
        appControl: "시스템 및 앱 보호 기능 오버라이드",
        fullDisk: "전체 디스크 접근 권한",
        stepAdd: "목록에 없으면 +로 Openbar를 추가하세요.",
        stepChoose: "모든 앱을 허용하거나 ‘앱 선택’을 클릭해 직접 고르세요.",
        stepConfirm: "암호 또는 Touch ID로 확인한 다음 여기로 돌아오세요.",
        stepWiden: "−로 Openbar를 제거하고 +로 다시 추가한 다음 모든 앱을 허용하세요.",
        staleHint: "이미 목록에 있나요? −로 제거한 다음 다시 추가하세요.",
        partial: "일부 앱에 허용됨",
        partialFolders: "일부 폴더에 허용됨",
        partialNote: "Openbar는 선택한 앱에서만 작동합니다.",
        everyAppNote: "Openbar가 모든 앱을 제어하도록 허용해야 작동합니다.",
        deniedFormat: "Openbar에 %@ 제어 권한이 없습니다.",
        usesFormat: "‘%@’ 권한을 사용합니다.",
        diskHint: "목록에 없으면 +로 Openbar를 추가하세요. 필요한 폴더만 선택할 수 있습니다. 앱을 다시 열어야 접근 권한이 적용됩니다."
    )

    static let uk = PermissionScopeStrings(
        privacy: "Приватність і безпека",
        appControl: "Дозвіл на обхід захисту системи та програм",
        fullDisk: "Повний доступ до диска",
        stepAdd: "Додайте Openbar кнопкою «+», якщо його немає у списку.",
        stepChoose: "Дозвольте всі програми або натисніть «Вибрати програми» і позначте потрібні.",
        stepConfirm: "Підтвердьте паролем або Touch ID і поверніться сюди.",
        stepWiden: "Вилучіть Openbar кнопкою «−», додайте знову кнопкою «+» і дозвольте всі програми.",
        staleHint: "Уже є у списку? Вилучіть кнопкою «−» і додайте знову.",
        partial: "Дозволено для деяких програм",
        partialFolders: "Дозволено для деяких папок",
        partialNote: "Openbar працює лише у вибраних вами програмах.",
        everyAppNote: "Це працює, лише коли Openbar дозволено керувати всіма програмами.",
        deniedFormat: "Openbar не має дозволу керувати програмою %@.",
        usesFormat: "Використовує дозвіл «%@».",
        diskHint: "Додайте Openbar кнопкою «+», якщо його немає у списку. Можна вибрати лише потрібні папки. Доступ почне діяти після повторного відкриття програми."
    )

    static let pl = PermissionScopeStrings(
        privacy: "Prywatność i ochrona",
        appControl: "Obejście ochrony systemowej i aplikacji",
        fullDisk: "Pełny dostęp do dysku",
        stepAdd: "Dodaj Openbar przyciskiem +, jeśli nie ma go na liście.",
        stepChoose: "Zezwól na wszystkie aplikacje albo kliknij Wybierz aplikacje i wskaż je samodzielnie.",
        stepConfirm: "Potwierdź hasłem lub Touch ID, a potem wróć tutaj.",
        stepWiden: "Usuń Openbar przyciskiem −, dodaj ponownie przyciskiem + i zezwól na wszystkie aplikacje.",
        staleHint: "Jest już na liście? Usuń go przyciskiem − i dodaj ponownie.",
        partial: "Dozwolone dla części aplikacji",
        partialFolders: "Dozwolone dla części folderów",
        partialNote: "Openbar działa tylko w wybranych przez Ciebie aplikacjach.",
        everyAppNote: "To działa tylko wtedy, gdy Openbar może sterować wszystkimi aplikacjami.",
        deniedFormat: "Openbar nie ma zgody na sterowanie aplikacją %@.",
        usesFormat: "Używa uprawnienia „%@”.",
        diskHint: "Dodaj Openbar przyciskiem +, jeśli nie ma go na liście. Możesz wybrać tylko potrzebne foldery. Dostęp zacznie działać po ponownym otwarciu aplikacji."
    )

    static let zhHans = PermissionScopeStrings(
        privacy: "隐私与安全性",
        appControl: "系统与 App 保护覆盖",
        fullDisk: "完全磁盘访问权限",
        stepAdd: "如果列表中没有 Openbar，请点按“+”添加。",
        stepChoose: "允许所有 App，或点按“选取 App”自行选择。",
        stepConfirm: "用密码或触控 ID 确认，然后回到这里。",
        stepWiden: "点按“−”移除 Openbar，再点按“+”重新添加，并允许所有 App。",
        staleHint: "已在列表中？请点按“−”移除，然后重新添加。",
        partial: "已允许部分 App",
        partialFolders: "已允许部分文件夹",
        partialNote: "Openbar 仅在你选择的 App 中有效。",
        everyAppNote: "仅当允许 Openbar 控制所有 App 时，此功能才有效。",
        deniedFormat: "Openbar 未获准控制“%@”。",
        usesFormat: "使用“%@”权限。",
        diskHint: "如果列表中没有 Openbar，请点按“+”添加。你可以只选择需要的文件夹。重新打开 App 后访问权限才会生效。"
    )

    static let zhTW = PermissionScopeStrings(
        privacy: "隱私權與安全性",
        appControl: "覆蓋系統與 App 防護",
        fullDisk: "完全取用磁碟",
        stepAdd: "如果清單中沒有 Openbar，請按一下「+」加入。",
        stepChoose: "允許所有 App，或按一下「選擇 App」自行選擇。",
        stepConfirm: "用密碼或 Touch ID 確認，然後回到這裡。",
        stepWiden: "按一下「−」移除 Openbar，再按一下「+」重新加入，並允許所有 App。",
        staleHint: "已在清單中？請按一下「−」移除，然後重新加入。",
        partial: "已允許部分 App",
        partialFolders: "已允許部分檔案夾",
        partialNote: "Openbar 只在你選擇的 App 中運作。",
        everyAppNote: "只有允許 Openbar 控制所有 App 時，此功能才會運作。",
        deniedFormat: "Openbar 未獲准控制「%@」。",
        usesFormat: "使用「%@」權限。",
        diskHint: "如果清單中沒有 Openbar，請按一下「+」加入。你可以只選擇需要的檔案夾。重新開啟 App 後取用權限才會生效。"
    )

    static let zhHK = PermissionScopeStrings(
        privacy: "私隱與保安",
        appControl: "系統與App保護覆蓋",
        fullDisk: "完整磁碟取用",
        stepAdd: "如果列表中沒有 Openbar，請按一下「+」加入。",
        stepChoose: "允許所有 App，或按一下「選擇 App」自行選擇。",
        stepConfirm: "用密碼或 Touch ID 確認，然後返回這裡。",
        stepWiden: "按一下「−」移除 Openbar，再按一下「+」重新加入，並允許所有 App。",
        staleHint: "已在列表中？請按一下「−」移除，然後重新加入。",
        partial: "已允許部分 App",
        partialFolders: "已允許部分資料夾",
        partialNote: "Openbar 只在你選擇的 App 中運作。",
        everyAppNote: "只有允許 Openbar 控制所有 App 時，此功能才會運作。",
        deniedFormat: "Openbar 未獲准控制「%@」。",
        usesFormat: "使用「%@」權限。",
        diskHint: "如果列表中沒有 Openbar，請按一下「+」加入。你可以只選擇需要的資料夾。重新開啟 App 後取用權限才會生效。"
    )
}
