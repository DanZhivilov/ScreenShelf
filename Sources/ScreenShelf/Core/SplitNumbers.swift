import CoreGraphics
import Foundation

/// A piece of text as recognition gives it. Coordinates are pixels from the top left corner.
struct TextPiece {
    let text: String
    let box: CGRect
    /// Where a part of the text is.
    let place: (Range<String.Index>) -> CGRect
}

/// Card and phone numbers with wide gaps, as on a picture of a bank card. Recognition returns every group
/// of digits as a separate piece of text, and a single group doesn't look like anything private.
/// Also codes, which are private only near a word like "code".
enum SplitNumbers {
    // Groups of 4-4-4-4 or, on American Express, 4-6-5.
    private static let card = regex(#"(?<!\d)(?:\d{4}(?:[\s\-\u2010-\u2015]*\d{4}){3}|3[47]\d{2}[\s\-\u2010-\u2015]*\d{6}[\s\-\u2010-\u2015]*\d{5})(?!\d)"#)
    private static let phone = regex(#"(?<!\d)(?:\+\d{1,3}(?:[\s\-\u2010-\u2015()]*\d){9,11}|[78][\s\-\u2010-\u2015(]*\d{3}[\s\-\u2010-\u2015)]*\d{3}[\s\-\u2010-\u2015]*\d{2}[\s\-\u2010-\u2015]*\d{2})(?!\d)"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern)
    }

    static func places(in pieces: [TextPiece]) -> [PrivatePlace] {
        let rows = rows(pieces)
        return rows.flatMap { row in
            matches(in: row, card) { groups, _ in !PrivateNumbers.isTable(groups) } + matches(in: row, phone) { $1.allSatisfy { $0 < 2 } }
                + matches(in: row, PrivateNumbers.ibans) { $1.allSatisfy { $0 < 2 } }
        } + codes(in: rows)
    }

    /// Codes with a word like "code" in the same row, in the next one or far to the side.
    private static func codes(in rows: [[TextPiece]]) -> [PrivatePlace] {
        let lines = rows.map { row in
            (text: row.map(\.text).joined(separator: " "), box: row.dropFirst().reduce(row[0].box) { $0.union($1.box) })
        }
        return rows.indices.flatMap { index -> [PrivatePlace] in
            let box = lines[index].box
            let near = lines.filter { isNextLine($0.box, box) || isBeside($0.box, box) }
            // Under "Order No." there is an order, even if the next line is about a code.
            let isOrder = near.contains { ($0.box.midY < box.minY || $0.box.midX < box.minX) && PrivateNumbers.isAboutOrder($0.text) }
            let nearWord = !isOrder && near.contains { PrivateNumbers.isAboutCode($0.text) }
            return matches(in: rows[index], minimum: 1) { PrivateNumbers.codes(in: $0, nearCodeWord: nearWord) }
        }
    }

    /// Right above or below, with nothing in between: a code is often much larger than its label.
    private static func isNextLine(_ one: CGRect, _ other: CGRect) -> Bool {
        let gap = max(one.minY, other.minY) - min(one.maxY, other.maxY)
        let small = min(one.height, other.height), large = max(one.height, other.height)
        return gap > -small * 0.4 && gap < max(small * 1.5, large) && one.minX < other.maxX && other.minX < one.maxX
    }

    /// In one line, with the label on one side and the code on the other.
    private static func isBeside(_ one: CGRect, _ other: CGRect) -> Bool {
        let common = min(one.maxY, other.maxY) - max(one.minY, other.minY), small = min(one.height, other.height)
        let gap = max(one.minX, other.minX) - min(one.maxX, other.maxX)
        return common > small * 0.6 && gap > 0 && gap < small * 25
    }

    /// Pieces that go one after another in a line, not too far apart and with letters of the same size.
    private static func rows(_ pieces: [TextPiece]) -> [[TextPiece]] {
        var rest = pieces.sorted { $0.box.minX < $1.box.minX }
        var rows: [[TextPiece]] = []
        while !rest.isEmpty {
            var row = [rest.removeFirst()]
            while let index = rest.firstIndex(where: { follows($0.box, row[row.count - 1].box) }) {
                row.append(rest.remove(at: index))
            }
            rows.append(row)
        }
        return rows
    }

    private static func follows(_ next: CGRect, _ last: CGRect) -> Bool {
        let small = min(next.height, last.height), large = max(next.height, last.height)
        let common = min(next.maxY, last.maxY) - max(next.minY, last.minY)
        return common > small * 0.6 && large < small * 1.7 && (-0.5...6).contains(gap(last, next))
    }

    /// In heights of the text.
    private static func gap(_ left: CGRect, _ right: CGRect) -> CGFloat {
        (right.minX - left.maxX) / max(1, min(left.height, right.height))
    }

    private static func matches(in row: [TextPiece], _ regex: NSRegularExpression,
                                where isPrivate: (_ groups: [String], _ gaps: [CGFloat]) -> Bool) -> [PrivatePlace] {
        matches(in: row, { line in
            regex.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { Range($0.range, in: line) }
        }, where: isPrivate)
    }

    /// Numbers that are spread over several pieces. The rest is found in each piece on its own (minimum: 1 gives them too).
    private static func matches(in row: [TextPiece], minimum: Int = 2, _ find: (String) -> [Range<String.Index>],
                                where isPrivate: (_ groups: [String], _ gaps: [CGFloat]) -> Bool = { _, _ in true }) -> [PrivatePlace] {
        guard row.count >= minimum else { return [] }
        var line = "", starts: [Int] = []
        for piece in row {
            if !line.isEmpty { line += " " }
            starts.append(line.utf16.count)
            line += piece.text
        }
        return find(line).compactMap { number in
            let match = NSRange(number, in: line)
            var places: [CGRect] = [], used: [CGRect] = []
            for (piece, start) in zip(row, starts) {
                let part = NSRange(location: start, length: piece.text.utf16.count).intersection(match)
                guard let part, part.length > 0,
                      let range = Range(NSRange(location: part.location - start, length: part.length), in: piece.text) else { continue }
                places.append(piece.place(range))
                used.append(piece.box)
            }
            guard places.count >= minimum else { return nil }
            let groups = line[number].split { !$0.isNumber }.map(String.init)
            guard isPrivate(groups, zip(used, used.dropFirst()).map(gap)) else { return nil }
            return PrivatePlace(area: places.reduce(places[0]) { $0.union($1) }, texts: [String(line[number])])
        }
    }
}
