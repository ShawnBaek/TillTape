import Foundation

/// Checks the currency the model read against what the receipt prints.
///
/// In the evaluation the model states a currency on receipts that print none, and about a third
/// of those are wrong (a dollar code on an Indonesian receipt). A wrong currency converts the
/// amount, while a missing one lets the app fall back to the receipt's country and then to the
/// trip's currency, which comes from the traveller's location. So a currency stands only when
/// the receipt prints its code or one of its symbols.
///
/// A symbol several currencies share ("$", "kr", "Rs") states a currency without saying which.
/// The model then picks one of them, and on a Singapore receipt printed with "$" it picked the
/// US dollar. So ``evidence(for:ocrLines:)`` tells such a symbol apart, and
/// ``ReceiptReadingEventEmitter`` keeps the expense's own currency when the receipt prints that
/// one just as well.
public enum ReceiptCurrencyVerifier {
    /// How a receipt prints a currency.
    public enum Evidence: Sendable {
        /// Neither the code nor a symbol of the currency is on the receipt.
        case notPrinted
        /// Only a symbol that other currencies use too, such as a bare dollar sign.
        case sharedSymbol
        /// The ISO 4217 code, or a symbol only this currency uses ("US$", "RM", "€").
        case unambiguous
    }

    /// Whether the receipt prints the currency: its ISO 4217 code as a word, or a symbol that a
    /// locale uses for it.
    ///
    /// A symbol several currencies share ("$") still counts, as the receipt then states a
    /// currency (see ``evidence(for:ocrLines:)`` for telling it apart). A symbol made of letters
    /// counts as a word in its own letter case ("Total (RM)", "Rp"), or in any case beside a
    /// number ("rp60.000", "125 KR"). A one-letter symbol ("R", "K") counts only beside a
    /// number, so an initial is not read as one. A dollar sign counts for every currency whose
    /// symbol ends in one ("HK$", "RD$"), as receipts print the bare sign.
    ///
    /// Time is O(n × s) for n characters of OCR text and s symbols of the currency.
    ///
    /// - Parameters:
    ///   - currencyCode: The ISO 4217 code the model read.
    ///   - ocrLines: Vision OCR lines of the receipt.
    public static func isPrinted(_ currencyCode: String, ocrLines: [String]) -> Bool {
        evidence(for: currencyCode, ocrLines: ocrLines) != .notPrinted
    }

    /// How the receipt prints the currency, by the rules of ``isPrinted(_:ocrLines:)``.
    ///
    /// A symbol is shared when the system's locales, or the receipt words listed here, use it
    /// for more than one currency. A bare dollar sign is shared by every dollar currency, while
    /// a dollar symbol with its letters ("US$", "HK$") is unambiguous when no letter stands
    /// directly before it: the "S$" inside "US$" is not the Singapore dollar's.
    ///
    /// Time is O(n × s) for n characters of OCR text and s symbols of the currency.
    ///
    /// - Parameters:
    ///   - currencyCode: An ISO 4217 code.
    ///   - ocrLines: Vision OCR lines of the receipt.
    public static func evidence(for currencyCode: String, ocrLines: [String]) -> Evidence {
        let code = currencyCode.uppercased()
        guard code.count == 3, code.allSatisfy(\.isLetter) else { return .notPrinted }
        let symbols = symbolsByCurrencyCode[code] ?? []
        var evidence = Evidence.notPrinted
        for line in ocrLines {
            if isWord(code, in: line.uppercased()) { return .unambiguous }
            for symbol in symbols {
                let isShared: Bool
                if symbol.hasSuffix("$"), line.contains("$") {
                    isShared =
                        symbol == "$" || isSharedSymbol(symbol) || !isWord(symbol, in: line)
                }
                else if !symbol.contains(where: \.isLetter) {
                    guard line.contains(symbol) else { continue }
                    isShared = isSharedSymbol(symbol)
                }
                else {
                    guard
                        isBesideNumber(symbol, in: line)
                            || (symbol.count > 1 && isWord(symbol, in: line))
                    else { continue }
                    isShared = isSharedSymbol(symbol)
                }
                guard isShared else { return .unambiguous }
                evidence = .sharedSymbol
            }
        }
        return evidence
    }

    /// Whether more than one currency uses `symbol`.
    private static func isSharedSymbol(_ symbol: String) -> Bool {
        (currencyCountBySymbol[symbol] ?? 0) > 1
    }

    /// The number of currencies that use each symbol of ``symbolsByCurrencyCode``.
    private static let currencyCountBySymbol: [String: Int] = {
        var counts = [String: Int]()
        for symbols in symbolsByCurrencyCode.values {
            for symbol in symbols {
                counts[symbol, default: 0] += 1
            }
        }
        return counts
    }()

    /// The symbols the system's locales use for each currency, without the code itself.
    private static let symbolsByCurrencyCode: [String: Set<String>] = {
        var symbols = [String: Set<String>]()
        for identifier in Locale.availableIdentifiers {
            let locale = Locale(identifier: identifier)
            guard let code = locale.currency?.identifier.uppercased(),
                let symbol = locale.currencySymbol?
                    .trimmingCharacters(in: .whitespaces.union(.controlCharacters))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\u{200E}\u{200F}")),
                !symbol.isEmpty, symbol.uppercased() != code
            else { continue }
            symbols[code, default: []].insert(symbol)
        }
        for (code, words) in localWordsByCurrencyCode {
            symbols[code, default: []].formUnion(words)
        }
        return symbols
    }()

    /// Words and signs receipts print for a currency that the system's locales do not list as
    /// its symbol: the local word (원, 円, บาท), a common abbreviation (Rs, Fr.) or a fullwidth
    /// sign (￥). 元 is left out: Chinese, Taiwanese and Hong Kong receipts all print it.
    private static let localWordsByCurrencyCode: [String: Set<String>] = [
        "KRW": ["원", "￦"],
        "JPY": ["円", "￥"],
        "INR": ["Rs"],
        "PKR": ["Rs"],
        "LKR": ["Rs"],
        "NPR": ["Rs"],
        "CHF": ["Fr", "SFr"],
        "THB": ["บาท", "Baht"],
        "VND": ["đ", "₫"],
        "EUR": ["Euro"],
        "IDR": ["Rp"],
        "MYR": ["RM"],
        "PHP": ["₱"],
        "SEK": ["kr"],
        "NOK": ["kr"],
        "DKK": ["kr"],
        "ISK": ["kr"],
    ]

    /// Whether `word` is in `line` with no letter directly before or after it.
    private static func isWord(_ word: String, in line: String) -> Bool {
        line.ranges(of: word)
            .contains { range in
                let before =
                    range.lowerBound > line.startIndex
                    ? line[line.index(before: range.lowerBound)] : nil
                let after = range.upperBound < line.endIndex ? line[range.upperBound] : nil
                return !(before?.isLetter ?? false) && !(after?.isLetter ?? false)
            }
    }

    /// Whether a symbol made of letters is in `line` as a word, in any letter case, with a number
    /// directly before or after it, or with only spaces and full stops between ("RP. 60.000").
    private static func isBesideNumber(_ symbol: String, in line: String) -> Bool {
        let line = line.uppercased()
        let symbol = symbol.uppercased()
        return line.ranges(of: symbol)
            .contains { range in
                let before = line[..<range.lowerBound]
                let after = line[range.upperBound...]
                guard !(before.last?.isLetter ?? false), !(after.first?.isLetter ?? false) else {
                    return false
                }
                let isGap: (Character) -> Bool = { $0 == " " || $0 == "." }
                let numberBefore = before.reversed().drop(while: isGap).first?.isNumber ?? false
                let numberAfter = after.drop(while: isGap).first?.isNumber ?? false
                return numberBefore || numberAfter
            }
    }
}
