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
enum SplitNumbers {
    // Groups of 4-4-4-4 or, on American Express, 4-6-5.
    private static let card = regex(#"(?<!\d)(?:\d{4}(?:[\s\-\u2010-\u2015]*\d{4}){3}|3[47]\d{2}[\s\-\u2010-\u2015]*\d{6}[\s\-\u2010-\u2015]*\d{5})(?!\d)"#)
    private static let phone = regex(#"(?<!\d)(?:\+\d{1,3}(?:[\s\-\u2010-\u2015()]*\d){9,11}|[78][\s\-\u2010-\u2015(]*\d{3}[\s\-\u2010-\u2015)]*\d{3}[\s\-\u2010-\u2015]*\d{2}[\s\-\u2010-\u2015]*\d{2})(?!\d)"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern)
    }

    static func places(in pieces: [TextPiece]) -> [PrivatePlace] {
        rows(pieces).flatMap { row in
            matches(in: row, card) { groups, _ in !PrivateNumbers.isTable(groups) } + matches(in: row, phone) { $1.allSatisfy { $0 < 2 } }
        }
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
            if row.count > 1 { rows.append(row) }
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

    /// Numbers that are spread over several pieces. The rest is found in each piece on its own.
    private static func matches(in row: [TextPiece], _ regex: NSRegularExpression,
                                where isPrivate: (_ groups: [String], _ gaps: [CGFloat]) -> Bool) -> [PrivatePlace] {
        var line = "", starts: [Int] = []
        for piece in row {
            if !line.isEmpty { line += " " }
            starts.append(line.utf16.count)
            line += piece.text
        }
        return regex.matches(in: line, range: NSRange(location: 0, length: line.utf16.count)).compactMap { match in
            var places: [CGRect] = [], used: [CGRect] = []
            for (piece, start) in zip(row, starts) {
                let part = NSRange(location: start, length: piece.text.utf16.count).intersection(match.range)
                guard let part, part.length > 0,
                      let range = Range(NSRange(location: part.location - start, length: part.length), in: piece.text) else { continue }
                places.append(piece.place(range))
                used.append(piece.box)
            }
            guard places.count > 1, let number = Range(match.range, in: line) else { return nil }
            let groups = line[number].split { !$0.isNumber }.map(String.init)
            guard isPrivate(groups, zip(used, used.dropFirst()).map(gap)) else { return nil }
            return PrivatePlace(area: places.reduce(places[0]) { $0.union($1) }, texts: [String(line[number])])
        }
    }
}
