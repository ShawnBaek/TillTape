import Foundation

/// Words printed on receipts in one language. Loaded from `Resources/Rules/Languages`.
public struct ReceiptLanguageRules: Codable, Equatable, Sendable {
    /// BCP 47 identifier; matches the file name.
    public let language: String
    /// English name, used when talking to the model.
    public let name: String
    /// Labels for the final paid total.
    public let totalLabels: [String]
    /// Labels for amounts that are not the final total.
    public let subtotalLabels: [String]
    /// Other common receipt words. Only used to judge whether OCR read the photo the right way up.
    public let orientationHints: [String]?
    /// Single words that head the columns of an item table, such as "qty" and "price".
    public let columnHeadings: [String]?
    /// ISO 4217 code, only for a language whose receipts are practically always in one currency.
    /// Nil for English, Spanish, German and others that countries with different currencies share.
    public let currency: String?
}

/// Facts about receipts from one country. Loaded from `Resources/Rules/Countries`.
public struct ReceiptCountryRules: Codable, Equatable, Sendable {
    /// ISO 3166-1 alpha-2 code; matches the file name.
    public let country: String
    /// ISO 3166-1 alpha-3 code, which the model answers with.
    public let alpha3: String
    public let name: String
    /// ISO 4217 code.
    public let currency: String
    public let languages: [String]
    public let taxLabels: [String]
    /// Regular expressions for text that only an address in this country has, such as a province
    /// before a city, or only its tax numbers. Upper and lower case matter.
    public let addressClues: [String]?
    /// A regular expression for each ``ReceiptAddress/Kind`` whose first group is the value.
    /// Upper and lower case do not matter. A kind without a pattern is not split off.
    public let addressPatterns: [String: String]?
    /// What corrects misread addresses, or nil to keep them as read.
    public let addressCorrections: ReceiptAddressCorrections?
}

/// Facts about a country's addresses that show when a character was misread.
public struct ReceiptAddressCorrections: Codable, Equatable, Sendable {
    /// Regular expressions for text that no address has, such as a range that starts with a letter
    /// and ends with a number. Another reading that Vision offers is then used, if one fits.
    public let impossibleTexts: [String]?
    /// Every district name of three or more letters in each city, by how the city's
    /// printed name begins. Shorter names are too alike to correct.
    public let districts: [String: [String]]?
    /// Words after a number that a narrow receipt may split over two lines.
    public let breakableWords: [String]?
}

/// Every bundled language and country rule. Adding a JSON file is enough to extend it.
public struct ReceiptRules: Sendable {
    public let languages: [ReceiptLanguageRules]
    public let countries: [ReceiptCountryRules]

    let totalLabels: [ReceiptLabel]
    let subtotalLabels: [ReceiptLabel]
    let taxLabels: [ReceiptLabel]
    let orientationLabels: [ReceiptLabel]
    private let columnHeadings: Set<String>

    public static let shared: ReceiptRules = {
        do {
            return try ReceiptRules(directory: Bundle.module.bundleURL(forRules: "Rules"))
        }
        catch {
            preconditionFailure("TillTape's bundled rules are unreadable: \(error)")
        }
    }()

    public init(languages: [ReceiptLanguageRules], countries: [ReceiptCountryRules]) {
        self.languages = languages
        self.countries = countries
        totalLabels = Self.labels(languages.flatMap(\.totalLabels))
        subtotalLabels = Self.labels(languages.flatMap(\.subtotalLabels))
        taxLabels = Self.labels(countries.flatMap(\.taxLabels))
        columnHeadings = Set(languages.flatMap { $0.columnHeadings ?? [] }.map(ReceiptLabel.folded))
        orientationLabels = Self.labels(
            languages.flatMap {
                $0.totalLabels + $0.subtotalLabels + ($0.orientationHints ?? [])
            } + countries.flatMap { $0.taxLabels + [$0.currency] }
        )
    }

    /// Reads `Languages/*.json` and `Countries/*.json`, in file name order.
    public init(directory: URL) throws {
        func load<Rule: Decodable>(_ folder: String) throws -> [Rule] {
            try FileManager.default
                .contentsOfDirectory(
                    at: directory.appending(path: folder),
                    includingPropertiesForKeys: nil
                )
                .filter { $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { try JSONDecoder().decode(Rule.self, from: Data(contentsOf: $0)) }
        }
        self.init(languages: try load("Languages"), countries: try load("Countries"))
    }

    /// Whether the line prints a label for the final paid total, and not only a subtotal.
    package func printsTotalLabel(_ line: String) -> Bool {
        totalLabels.contains { $0.matches(line) }
            && !subtotalLabels.contains { $0.matches(line) }
    }

    /// Whether the row is the heading of an item table: at least two of its words each head a
    /// column, and it prints no digit. One word is not enough, as "ITEM" may be part of a name,
    /// and "Latte Qty: 1 Price: $4.50" is an item.
    func printsColumnHeadings(_ row: String) -> Bool {
        guard !row.contains(where: \.isNumber) else { return false }
        let words = Self.headingWords(row).map(ReceiptLabel.folded)
        return Set(words.filter(columnHeadings.contains)).count >= 2
    }

    /// The words of a heading row, also where punctuation alone separates them: "Prezzo(€)".
    static func headingWords(_ row: String) -> [String] {
        row.split { $0.isWhitespace || "()/:|.".contains($0) }.map(String.init)
    }

    /// The countries whose ``ReceiptCountryRules/addressClues`` the lines show.
    ///
    /// The lines are searched as one text, because a narrow receipt splits an address over several.
    func countries(ofAddressIn lines: [String]) -> [ReceiptCountryRules] {
        let text = lines.joined(separator: "\n")
        return countries.filter { country in
            (country.addressClues ?? [])
                .contains { text.range(of: $0, options: .regularExpression) != nil }
        }
    }

    /// Tells the model which labels mean "final total", in the languages whose total or subtotal
    /// labels the receipt prints, or in every language when it prints none.
    ///
    /// The labels of all languages are about 300 tokens the model has to read before it can
    /// answer, and a receipt uses one or two of them.
    func totalGuidance(for rows: [String]) -> String {
        let printed = languages.filter { language in
            Self.labels(language.totalLabels + language.subtotalLabels)
                .contains { label in rows.contains(where: label.matches) }
        }
        let used = printed.isEmpty ? languages : printed
        let totals = used.map { "- \($0.name): \($0.totalLabels.joined(separator: ", "))" }
        let usedSubtotals = Self.labels(used.flatMap(\.subtotalLabels))
        let subtotals = (usedSubtotals.isEmpty ? subtotalLabels : usedSubtotals).map(\.text)
            .joined(separator: ", ")
        return """
            Recognize final paid total labels:
            \(totals.joined(separator: "\n"))
            Treat subtotal labels as intermediate amounts, not the final paid total, including \(subtotals).
            """
    }

    private static func labels(_ texts: [String]) -> [ReceiptLabel] {
        var seen = Set<String>()
        return texts.filter { seen.insert($0.lowercased()).inserted }.map(ReceiptLabel.init)
    }
}

extension Bundle {
    fileprivate func bundleURL(forRules name: String) throws -> URL {
        guard let url = url(forResource: name, withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return url
    }
}

/// A printed label that can be looked for in an OCR line.
struct ReceiptLabel: Equatable, Sendable {
    let text: String
    private let variants: [String]
    private let usesWordBoundaries: Bool

    init(_ text: String) {
        self.text = text
        let lowercased = Self.folded(text)
        let compact = lowercased.filter { !$0.isWhitespace }
        // Chinese, Japanese, Korean and Thai do not separate words reliably, and receipts often
        // spread them out ("합 계"), so those labels are matched with all spaces removed.
        usesWordBoundaries = lowercased.unicodeScalars.allSatisfy {
            $0.value < 0x0E00 || (0x1E00...0x1EFF).contains($0.value)
        }
        variants = usesWordBoundaries && compact != lowercased ? [lowercased, compact] : [compact]
    }

    /// Lowercased and without accents, which OCR often misreads ("Tống cộng" for "Tổng cộng").
    /// Only Latin letters change: marks carry meaning in Japanese and Thai.
    static func folded(_ text: String) -> String {
        String(
            text.lowercased()
                .map { character in
                    guard
                        let base = String(character).decomposedStringWithCanonicalMapping
                            .unicodeScalars.first
                            .map(
                                Character.init
                            ),
                        base.isASCII
                    else { return character }
                    return base
                }
        )
    }

    func matches(_ line: String) -> Bool {
        let lowercased = Self.folded(line)
        guard usesWordBoundaries else {
            return lowercased.filter { !$0.isWhitespace }.contains(variants[0])
        }
        return variants.contains { variant in
            lowercased.ranges(of: variant)
                .contains { range in
                    let before = lowercased[..<range.lowerBound].last
                    let after = lowercased[range.upperBound...].first
                    return before?.isLetter != true && after?.isLetter != true
                }
        }
    }
}
