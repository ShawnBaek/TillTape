import Foundation

/// Decides which currency a receipt is in.
///
/// A currency the receipt clearly prints always stands. Many receipts print none, or only a symbol
/// that several currencies share, such as "$". Then the strongest hint decides:
///
/// 1. The printed address, as the country's rules recognize it.
/// 2. The country the model read.
/// 3. The language, when receipts in it are practically always in one currency.
/// 4. The fallback the app gave, such as the currency of where the device is. It comes last
///    because a receipt is often scanned after the trip.
struct ReceiptCurrencyResolver {
    /// The ISO 3166-1 alpha-3 code of the one country whose rules recognize the printed address.
    let addressCountryCode: String?
    private let lines: [String]
    private let addressCurrencyCode: String?
    private let languageCurrencyCode: String?
    private let fallbackCurrencyCode: String?

    /// - Parameters:
    ///   - lines: The OCR lines of the receipt.
    ///   - fallbackCurrencyCode: The ISO 4217 code for a receipt that says nothing about its own.
    init(lines: [String], fallbackCurrencyCode: String?, rules: ReceiptRules = .shared) {
        self.lines = lines
        self.fallbackCurrencyCode = fallbackCurrencyCode?.uppercased()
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
        let hints = [
            addressCurrencyCode,
            countryCode.flatMap(Self.currencyCode(ofCountry:)),
            languageCurrencyCode,
            fallbackCurrencyCode,
        ]
        .compactMap(\.self)
        switch read.map({ ReceiptCurrencyVerifier.evidence(for: $0, ocrLines: lines) }) {
        case .unambiguous:
            return read
        case .sharedSymbol:
            return hints.first { ReceiptCurrencyVerifier.isPrinted($0, ocrLines: lines) } ?? read
        case .notPrinted, nil:
            return hints.first
        }
    }

    /// Whether the receipt prints the currency in a way no other currency is printed.
    func clearlyPrints(_ currencyCode: String) -> Bool {
        ReceiptCurrencyVerifier.evidence(for: currencyCode, ocrLines: lines) == .unambiguous
    }

    /// The system's currency for an ISO 3166-1 country code.
    private static func currencyCode(ofCountry countryCode: String) -> String? {
        let region = Locale.Region(countryCode.uppercased())
        guard region.isISORegion else { return nil }
        return Locale(languageCode: .english, languageRegion: region).currency?.identifier
    }
}
