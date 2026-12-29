import Foundation
import Translation
import Speech

enum Direction: String, CaseIterable, Identifiable, Codable {
    case german = "de-ru"
    case russian = "ru-de"
    var id: String { rawValue }
    var title: String { self == .german ? "DE → RU" : "RU → DE" }
    var sourceName: String { self == .german ? "Немецкий" : "Русский" }
    var targetName: String { self == .german ? "Русский" : "Немецкий" }
    var source: Locale.Language { .init(identifier: self == .german ? "de" : "ru") }
    var target: Locale.Language { .init(identifier: self == .german ? "ru" : "de") }
    var speechLocale: Locale { .init(identifier: self == .german ? "de-DE" : "ru-RU") }
    var recognizer: SFSpeechRecognizer? { SFSpeechRecognizer(locale: speechLocale) }
    var sample: String {
        self == .german ? "Guten Tag, wie geht es Ihnen heute?" : "Здравствуйте, как вы себя сегодня чувствуете?"
    }
}

struct Phrase: Codable, Identifiable, Hashable {
    let id: UUID
    let conversationID: UUID
    let date: Date
    let direction: Direction
    var original: String
    var translated: String
    var translatedSource: String? = nil
    var translationError: Bool = false
}

enum LocalHistory {
    private static func url() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
        var folder = base.appendingPathComponent("MediLingo", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Accessible during an ongoing listening session after the first device unlock.
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                              ofItemAtPath: folder.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder.appendingPathComponent("history.json")
    }

    static func load() throws -> [Phrase] {
        let path = try url()
        guard FileManager.default.fileExists(atPath: path.path) else { return [] }
        return try JSONDecoder().decode([Phrase].self, from: Data(contentsOf: path))
    }

    static func save(_ items: [Phrase]) throws {
        let path = try url()
        let bytes = try JSONEncoder().encode(items)
        try bytes.write(to: path, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

enum TranslatorFailure: LocalizedError {
    case permissions, models, offlineSpeech, activities, consent, noInput, busy
    var errorDescription: String? {
        switch self {
        case .permissions: "Откройте приложение и разрешите доступ к микрофону и распознаванию речи."
        case .models: "Языки не готовы. Откройте приложение и загрузите немецкий и русский."
        case .offlineSpeech: "Офлайн-распознавание для выбранного языка недоступно на этом iPhone."
        case .activities: "Разрешите «Эфир активности» для MediLingo в настройках iPhone."
        case .consent: "Сначала подтвердите в приложении, что собеседники согласны на распознавание и сохранение текста."
        case .noInput: "Микрофон недоступен. Проверьте аудиоустройства."
        case .busy: "Подождите, предыдущий запуск или остановка ещё выполняется."
        }
    }
}
