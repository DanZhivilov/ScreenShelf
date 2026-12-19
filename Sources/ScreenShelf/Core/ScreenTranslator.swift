import Foundation
import NaturalLanguage
import Translation

/// Перевод текста со скрина системным переводчиком Apple, прямо на Маке.
/// Русский текст → на английский, любой другой → на русский.
/// Работает с языками, которые уже скачаны в macOS (Настройки → Основные → Язык и регион → Языки перевода).
enum ScreenTranslator {
    enum Failure: LocalizedError {
        case empty
        case languagesMissing

        var errorDescription: String? {
            switch self {
            case .empty:
                return "Текста на скрине не нашлось"
            case .languagesMissing:
                return "Скачай языки для перевода: Системные настройки → Основные → Язык и регион → Языки перевода"
            }
        }
    }

    struct Result {
        let text: String
        let sourceName: String
        let targetName: String
    }

    static func translate(_ text: String) async throws -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure.empty }

        let detected = NLLanguageRecognizer.dominantLanguage(for: trimmed)?.rawValue ?? "en"
        let sourceCode = detected.hasPrefix("ru") ? "ru" : detected
        let targetCode = sourceCode == "ru" ? "en" : "ru"
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: targetCode)

        let status = await LanguageAvailability().status(from: source, to: target)
        guard status == .installed else { throw Failure.languagesMissing }

        let session = TranslationSession(installedSource: source, target: target)
        let response = try await session.translate(trimmed)
        let names = Locale(identifier: "ru")
        return Result(
            text: response.targetText,
            sourceName: names.localizedString(forLanguageCode: sourceCode) ?? sourceCode,
            targetName: names.localizedString(forLanguageCode: targetCode) ?? targetCode
        )
    }
}
