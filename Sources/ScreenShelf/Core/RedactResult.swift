import Foundation

/// What came out of "Hide Private Info" for one or many screenshots.
struct RedactResult {
    private(set) var hidden: [HistoryItem] = []
    private(set) var alreadyHidden: [HistoryItem] = []
    private(set) var nothingPrivate: [HistoryItem] = []
    private(set) var failed: [HistoryItem] = []
    /// GIFs and other files with many frames: nothing is ever hidden in them.
    private(set) var skipped: [HistoryItem] = []
    /// Files that ScreenShelf can't take.
    var unsupported: [URL] = []
    /// WebP files that are PNG now.
    private var converted = Set<UUID>()
    private(set) var places = 0
    /// Files whose names had something of it: without it now, or still with it.
    private var cleanedNames = Set<UUID>(), leftNames = Set<UUID>()

    var total: Int { hidden.count + alreadyHidden.count + nothingPrivate.count + failed.count + skipped.count + unsupported.count }

    mutating func skip(_ item: HistoryItem) {
        if !skipped.contains(where: { $0.id == item.id }) { skipped.append(item) }
    }

    mutating func convert(_ item: HistoryItem) { converted.insert(item.id) }

    static func formats(_ files: [URL]) -> String {
        Set(files.map { $0.pathExtension.isEmpty ? $0.lastPathComponent : $0.pathExtension.uppercased() }).sorted().joined(separator: ", ")
    }

    /// nil: it didn't work. A file that comes twice is counted once, and "hidden" stays "hidden".
    mutating func add(_ outcome: Redactor.Outcome?, name: PrivateName.Change = .unchanged, for item: HistoryItem) {
        switch name {
        case .unchanged: break
        case .cleaned: cleanedNames.insert(item.id); leftNames.remove(item.id)
        case .failed: leftNames.insert(item.id)
        }
        let wasHidden = hidden.contains { $0.id == item.id }
        if case let .hidden(count) = outcome { places += count } else if wasHidden, outcome != nil { return }
        hidden.removeAll { $0.id == item.id }
        alreadyHidden.removeAll { $0.id == item.id }
        nothingPrivate.removeAll { $0.id == item.id }
        failed.removeAll { $0.id == item.id }
        switch outcome {
        case .hidden: hidden.append(item)
        case .alreadyHidden: alreadyHidden.append(item)
        case .nothingPrivate: nothingPrivate.append(item)
        case nil: failed.append(item)
        }
    }

    /// Something private is still visible, on a picture or in a name.
    var isIncomplete: Bool { !failed.isEmpty || !skipped.isEmpty || !unsupported.isEmpty || !leftNames.isEmpty }

    var text: Phrase {
        if total == 1 {
            if !unsupported.isEmpty {
                let formats = Self.formats(unsupported)
                return Phrase("Личное не скрыто: \(formats) не поддерживается", "Private info not hidden: \(formats) isn’t supported")
            }
            if skipped.contains(where: { !$0.isGIF }) {
                return Phrase("Личное не скрыто: остался бы один кадр или страница", "Private info not hidden: only one frame or page would be left")
            }
            if !skipped.isEmpty { return Phrase("Личное в GIF не скрыто: пропала бы анимация", "GIF not hidden: the animation would be lost") }
            if !leftNames.isEmpty {
                return hidden.isEmpty
                    ? Phrase("Личное осталось в имени файла", "Private info is still in the file name")
                    : Phrase("Скрыто: \(places), но личное осталось в имени файла", "\(places) hidden, but private info is still in the file name")
            }
            if !hidden.isEmpty, !converted.isEmpty {
                return Phrase("Скрыто: \(places), теперь это PNG · скрин в буфере", "\(places) hidden, now a PNG · copied")
            }
            if !hidden.isEmpty {
                return cleanedNames.isEmpty
                    ? Phrase("Скрыто: \(places) · скрин в буфере", "\(places) hidden · screenshot copied")
                    : Phrase("Скрыто: \(places), имя очищено · скрин в буфере", "\(places) hidden, file name cleaned · copied")
            }
            if !cleanedNames.isEmpty { return Phrase("Скрин уже скрыт, имя файла очищено", "Already hidden, file name cleaned") }
            if !failed.isEmpty { return Phrase("Не получилось: личное не скрыто, скрин не изменён", "Something went wrong: nothing was hidden, screenshot unchanged") }
            if !alreadyHidden.isEmpty { return Phrase("Всё личное уже скрыто", "All private info is already hidden") }
            return Phrase("Личного не нашёл — скрин не изменён", "No private info found — screenshot unchanged")
        }
        let parts = [
            hidden.isEmpty ? nil : Phrase("Скрыто и в буфере: \(hidden.count)", "Hidden and copied: \(hidden.count)"),
            alreadyHidden.isEmpty ? nil : Phrase("уже скрыто: \(alreadyHidden.count)", "already hidden: \(alreadyHidden.count)"),
            nothingPrivate.isEmpty ? nil : Phrase("личного нет: \(nothingPrivate.count)", "nothing private: \(nothingPrivate.count)"),
            failed.isEmpty ? nil : Phrase("ошибка: \(failed.count)", "failed: \(failed.count)"),
            skipped.isEmpty ? nil : skipped.allSatisfy(\.isGIF)
                ? Phrase("GIF не скрыты: \(skipped.count)", "GIFs not hidden: \(skipped.count)")
                : Phrase("с анимацией или страницами не скрыты: \(skipped.count)", "animated or with pages, not hidden: \(skipped.count)"),
            unsupported.isEmpty ? nil : Phrase("не поддерживаются: \(unsupported.count)", "not supported: \(unsupported.count)"),
            leftNames.isEmpty ? nil : Phrase("личное в имени: \(leftNames.count)", "still in the file name: \(leftNames.count)"),
            converted.isEmpty ? nil : Phrase("WebP стали PNG: \(converted.count)", "WebP saved as PNG: \(converted.count)"),
            cleanedNames.isEmpty ? nil : Phrase("имён очищено: \(cleanedNames.count)", "file names cleaned: \(cleanedNames.count)"),
        ].compactMap { $0 }
        func joined(_ texts: [String]) -> String {
            let text = texts.joined(separator: " · ")
            return text.prefix(1).uppercased() + text.dropFirst()
        }
        return Phrase(joined(parts.map(\.ru)), joined(parts.map(\.en)))
    }

    /// Which files are not hidden, for the tooltip.
    var details: Phrase? {
        guard total > 1, !nothingPrivate.isEmpty || !failed.isEmpty || !skipped.isEmpty || !unsupported.isEmpty else { return nil }
        func names(_ items: [HistoryItem]) -> String { items.map(\.displayName).joined(separator: ", ") }
        let parts = [
            nothingPrivate.isEmpty ? nil : Phrase("Личного нет: \(names(nothingPrivate))", "Nothing private: \(names(nothingPrivate))"),
            skipped.isEmpty ? nil : Phrase("Анимация или страницы, личное не скрыто: \(names(skipped))", "Animated or with pages, not hidden: \(names(skipped))"),
            unsupported.isEmpty ? nil : Phrase("Не поддерживаются: \(unsupported.map(\.lastPathComponent).joined(separator: ", "))",
                                               "Not supported: \(unsupported.map(\.lastPathComponent).joined(separator: ", "))"),
            failed.isEmpty ? nil : Phrase("Ошибка: \(names(failed))", "Failed: \(names(failed))"),
        ].compactMap { $0 }
        return Phrase(parts.map(\.ru).joined(separator: "\n"), parts.map(\.en).joined(separator: "\n"))
    }
}
