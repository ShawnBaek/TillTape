import Foundation

/// Corrects misread characters in printed addresses, using what a country's rules say about them.
///
/// A line is changed only when the rules leave one possible reading: another reading that Vision
/// itself offered, or the only name in that city that is one letter away. Everything else
/// stays as it was read, so a faint address stays wrong rather than becoming a guess.
struct ReceiptAddressCorrector: Sendable {
    static let shared = ReceiptAddressCorrector(rules: .shared)

    private struct Area: Sendable {
        let name: String
        let districts: [String]
    }

    private let impossibleTexts: [String]
    private let areas: [Area]
    private let breakableWords: [String]

    init(rules: ReceiptRules) {
        var impossibleTexts: [String] = []
        var areas: [Area] = []
        var breakableWords: [String] = []
        for country in rules.countries {
            guard let corrections = country.addressCorrections else { continue }
            impossibleTexts += corrections.impossibleTexts ?? []
            breakableWords += corrections.breakableWords ?? []
            for (name, districts) in corrections.districts ?? [:] {
                areas.append(Area(name: name, districts: districts))
            }
        }
        self.impossibleTexts = impossibleTexts
        self.areas = areas
        self.breakableWords = breakableWords
    }

    /// Whether the line has text that no address can have, so other readings are worth asking for.
    func isImpossible(_ text: String) -> Bool {
        impossibleRange(in: text) != nil
    }

    private func impossibleRange(in text: String) -> Range<String.Index>? {
        for pattern in impossibleTexts {
            if let range = text.range(of: pattern, options: .regularExpression) { return range }
        }
        return nil
    }

    /// The line with its impossible part taken from the first alternative that agrees with the rest
    /// of it, or `text` when none does. Spaces may differ, as Vision's readings often do.
    func possibleReading(of text: String, alternatives: [String]) -> String {
        guard let range = impossibleRange(in: text) else { return text }
        let before = Self.compact(String(text[..<range.lowerBound]))
        let after = Self.compact(String(text[range.upperBound...]))
        let whole = Self.compact(text)
        for alternative in alternatives {
            let other = Self.compact(alternative)
            guard other.count == whole.count, other.hasPrefix(before), other.hasSuffix(after) else {
                continue
            }
            let part = String(other.dropFirst(before.count).dropLast(after.count))
            let result = text.replacingCharacters(in: range, with: part)
            if !isImpossible(result) { return result }
        }
        return text
    }

    /// Corrects district names, and words split over two lines.
    ///
    /// - Parameter lines: The lines of one photo, in reading order.
    func corrected(_ lines: [String]) -> [String] {
        var result: [String] = []
        for line in lines {
            let line = correctingDistrict(line)
            result.append(joining(line, after: result.last ?? ""))
        }
        return result
    }

    /// Replaces the word after a city's name when it is not a district there but nearly is one.
    private func correctingDistrict(_ line: String) -> String {
        var words = line.components(separatedBy: " ")
        for index in words.indices.dropLast() {
            for area in areas where words[index].hasPrefix(area.name) {
                let word = words[index + 1]
                if area.districts.contains(word) { return line }
                var near: [String] = []
                for district in area.districts
                where district.last == word.last && Self.isOneLetterAway(district, word) {
                    near.append(district)
                }
                guard near.count == 1 else { continue }
                words[index + 1] = near[0]
                return words.joined(separator: " ")
            }
        }
        return line
    }

    /// Corrects the second half of a word whose first half ends the line before.
    private func joining(_ line: String, after previous: String) -> String {
        for word in breakableWords {
            for length in 1..<max(word.count, 1) {
                let tail = String(word.dropFirst(length))
                let rest = String(line.dropFirst(tail.count))
                if previous.hasSuffix(String(word.prefix(length))),
                    previous.dropLast(length).last?.isNumber == true,
                    rest.first?.isNumber == true,
                    Self.isOneLetterAway(String(line.prefix(tail.count)), tail)
                {
                    return tail + rest
                }
            }
        }
        return line
    }

    private static func compact(_ text: String) -> String {
        text.components(separatedBy: .whitespaces).joined()
    }

    /// Whether two words of the same length differ in one letter. A Korean syllable counts as its
    /// two or three letters, so `시` and `서` differ in one and `시` and `청` in three.
    private static func isOneLetterAway(_ first: String, _ second: String) -> Bool {
        let first = Array(first.decomposedStringWithCanonicalMapping.utf16)
        let second = Array(second.decomposedStringWithCanonicalMapping.utf16)
        guard first.count == second.count else { return false }
        var differences = 0
        for index in first.indices where first[index] != second[index] { differences += 1 }
        return differences == 1
    }
}
