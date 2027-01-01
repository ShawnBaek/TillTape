import Foundation

/// Decides which currency a receipt is in.
///
/// A currency the receipt clearly prints always stands, whether or not the model read it. Many
/// receipts print none, or only a symbol that several currencies share, such as "$". Then the
/// strongest hint decides:
///
/// 1. The printed address, as the country's rules recognize it.
/// 2. The country the model read.
/// 3. The language, when receipts in it are practically always in one currency.
/// 4. The fallback the app gave, such as the currency of where the device is. It comes last
///    because a receipt is often scanned after the trip.
///
/// A hint that fits a printed shared symbol goes before one that does not.
struct ReceiptCurrencyResolver {
    /// The ISO 3166-1 alpha-3 code of the one country whose rules recognize the printed address.
    let addressCountryCode: String?
    private let lines: [String]
    /// How the receipt prints the currency of each country that has rules.
    private let printed: [String: ReceiptCurrencyVerifier.Evidence]
    private let addressCurrencyCode: String?
    private let languageCurrencyCode: String?
    private let fallbackCurrencyCode: String?

    /// - Parameters:
    ///   - lines: The OCR lines of the receipt.
    ///   - fallbackCurrencyCode: The ISO 4217 code for a receipt that says nothing about its own.
    init(lines: [String], fallbackCurrencyCode: String?, rules: ReceiptRules = .shared) {
        self.lines = lines
        self.fallbackCurrencyCode = fallbackCurrencyCode.flatMap(Self.normalized)
        printed = Dictionary(
            uniqueKeysWithValues: Set(rules.countries.map(\.currency))
                .map {
                    ($0, ReceiptCurrencyVerifier.evidence(for: $0, ocrLines: lines))
                }
        )
        let countries = rules.countries(ofAddressIn: lines)
        addressCountryCode = countries.count == 1 ? countries.first?.alpha3 : nil
        let currencies = Set(countries.map(\.currency))
        addressCurrencyCode = currencies.count == 1 ? currencies.first : nil
        let language = ReceiptLanguageDetector.dominantLanguageIdentifier(
            from: lines,
            minimumConfidence: 0.9
        )
        languageCurrencyCode = rules.languages.first { $0.language == language }?.currency
    }

    /// The currency of the total.
    ///
    /// - Parameters:
    ///   - read: The ISO 4217 code the model read, which may be a guess.
    ///   - countryCode: The ISO 3166-1 code the model read, of two or three letters.
    func currencyCode(read: String?, countryCode: String?) -> String? {
        let read = read.flatMap(Self.normalized)
        if let read, evidence(for: read) == .unambiguous { return read }

        /// What the receipt says about itself, strongest first.
        let ownHints = [
            addressCurrencyCode,
            countryCode.flatMap(Self.currencyCode(ofCountry:)),
            languageCurrencyCode,
        ]
        .compactMap(\.self)
        let hints = ownHints + [fallbackCurrencyCode].compactMap(\.self)

        if let clear = hints.first(where: clearlyPrints) { return clear }
        if let clear = onlyClearCurrencyCode(besides: hints + [read].compactMap(\.self)) {
            return clear
        }
        if let fitting = hints.first(where: { evidence(for: $0) == .sharedSymbol }) {
            return fitting
        }
        if let read, evidence(for: read) == .sharedSymbol { return read }
        // The fallback knows nothing about the receipt, so a symbol it never uses rules it out.
        let printsSharedSymbol = printed.values.contains(.sharedSymbol)
        return printsSharedSymbol ? ownHints.first : hints.first
    }

    /// The one currency the receipt clearly prints although nothing names it, or nil when a
    /// candidate explains the receipt better.
    ///
    /// Letters such as "RM" can also stand for a room. So when the other lines print a shared
    /// symbol that fits a candidate but not this currency, such as "$", the candidate is better.
    private func onlyClearCurrencyCode(besides candidates: [String]) -> String? {
        let clear = printed.filter { $0.value == .unambiguous }.keys
        guard clear.count == 1, let currencyCode = clear.first else { return nil }
        let otherLines = lines.filter {
            ReceiptCurrencyVerifier.evidence(for: currencyCode, ocrLines: [$0]) != .unambiguous
        }
        func fitsOtherLines(_ code: String) -> Bool {
            ReceiptCurrencyVerifier.evidence(for: code, ocrLines: otherLines) == .sharedSymbol
        }
        return fitsOtherLines(currencyCode) || !candidates.contains(where: fitsOtherLines)
            ? currencyCode : nil
    }

    /// Whether the receipt prints the currency in a way no other currency is printed.
    private func clearlyPrints(_ currencyCode: String) -> Bool {
        evidence(for: currencyCode) == .unambiguous
    }

    private func evidence(for currencyCode: String) -> ReceiptCurrencyVerifier.Evidence {
        printed[currencyCode]
            ?? ReceiptCurrencyVerifier.evidence(for: currencyCode, ocrLines: lines)
    }

    /// The code in upper case, or nil when it cannot be an ISO 4217 code.
    private static func normalized(_ currencyCode: String) -> String? {
        let code = currencyCode.trimmingCharacters(in: .whitespaces).uppercased()
        return code.count == 3 && code.allSatisfy(\.isLetter) ? code : nil
    }

    /// The system's currency for an ISO 3166-1 country code.
    private static func currencyCode(ofCountry countryCode: String) -> String? {
        let region = Locale.Region(countryCode.uppercased())
        guard region.isISORegion else { return nil }
        return Locale(languageCode: .english, languageRegion: region).currency?.identifier
    }
}
