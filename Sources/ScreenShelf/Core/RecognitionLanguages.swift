import Foundation
import Vision

/// Languages for text recognition: the ones the user has in macOS, then Russian and English.
/// Automatic detection covers every language, but the first time it meets a new script it loads
/// another model, which can take many seconds. So it's only a second try, never the default.
enum RecognitionLanguages {
    static func configure(_ request: VNRecognizeTextRequest, anyLanguage: Bool = false) {
        request.recognitionLevel = .accurate
        let supported = (try? request.supportedRecognitionLanguages()) ?? ["ru-RU", "en-US"]
        request.recognitionLanguages = list(preferred: Locale.preferredLanguages, supported: supported)
        request.automaticallyDetectsLanguage = anyLanguage
    }

    static func list(preferred: [String], supported: [String]) -> [String] {
        var result: [String] = []
        for identifier in preferred {
            guard let match = match(identifier, supported: supported),
                  match != "en-US", !result.contains(match) else { continue }
            result.append(match)
        }
        for fallback in ["ru-RU", "en-US"] where supported.contains(fallback) && !result.contains(fallback) {
            result.append(fallback)
        }
        return result
    }

    /// "de-AT" → "de-DE", "zh-Hant-TW" → "zh-Hant".
    private static func match(_ identifier: String, supported: [String]) -> String? {
        let language = Locale.Language(identifier: identifier)
        guard let code = language.languageCode?.identifier else { return nil }
        let withScript = "\(code)-\(language.script?.identifier ?? "")"
        return supported.first { $0 == identifier }
            ?? supported.first { $0 == withScript }
            ?? supported.first { $0.split(separator: "-").first.map(String.init) == code }
    }
}
