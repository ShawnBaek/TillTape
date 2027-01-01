import Foundation

/// Checks the total the model read against the amounts OCR found on the receipt.
///
/// In the CORD evaluation the image inputs read some totals with a digit added (156,000 as
/// 1,560,000). A total is printed on the receipt, so a total that OCR did not find, ten times a
/// printed amount, is a misread and the printed amount is used instead.
///
/// On receipts printed with decimals the model sometimes drops the decimal mark instead (127.20
/// read as 12720). A whole total that OCR did not find, a hundred times an amount printed with
/// two decimals, is that misread. It can add zeros too (4,90 read as 4900).
///
/// On faint print OCR loses the decimal mark itself and reads the total as two numbers ("42 65"
/// for 42.65), and the model joins them. So a number, one space and two digits is read as that
/// amount on a receipt that prints its other amounts with two decimals.
///
/// A total that differs from a printed amount by one changed digit is left alone: the evaluation
/// showed OCR misreads a digit as often as the model does (38,000 read as 35,000), and that rule
/// broke a correct total on more receipts than it fixed. A total with a digit dropped is left
/// alone too, unless OCR shows the gap ("7.4."): its digits are the start of the printed amount,
/// which is also how a total printed with three decimals looks.
public enum ReceiptTotalVerifier {
    /// The printed amount to use in place of `total`, or `nil` when `total` stands.
    ///
    /// `total` stands when OCR found it, when OCR found no amounts, or when no printed amount, or
    /// more than one, is a tenth of it. Before that, a whole `total` is replaced by the amount
    /// printed with two decimals that has its digits ("127.20" for 12720), unless the digits of
    /// `total` are also printed elsewhere as a number of their own: a 24,00 item on a bill of
    /// "2 400,00" does not make the total 24. Digits that only run through a longer number do
    /// not count, as OCR reads a currency sign as a digit on faint print ("$127 20" as
    /// "5127 20"). A dot or comma before three digits groups thousands, so a three-decimal
    /// currency ("12.720" dinar) is read as 12720 and found.
    ///
    /// The same amount printed with a space for its decimal mark ("127 20") counts as that
    /// amount too, when it is also printed with the mark or when the receipt prints at least
    /// ``splitEvidenceCount`` other amounts with two decimals. A space before three digits
    /// groups thousands ("12 720") and is not read this way.
    ///
    /// Receipts group digits in ways ``amount(_:)`` does not read: a space or apostrophe
    /// ("1 234,56", "1'234.50"), Indian lakh groups ("1,23,456.00"), or three decimals
    /// ("1.250" dinar). So `total` also stands when its digits appear in a line once everything
    /// but digits is removed: the receipt then prints it, whatever the grouping.
    ///
    /// Before that check, a total a thousand or ten thousand times an amount printed with two
    /// decimals becomes that amount, on a receipt that prints no thousands.
    ///
    /// A total that OCR found still changes when it cannot be whole: one with a fraction in a
    /// currency without decimals, which ``thousands(_:currencyCode:ocrLines:)`` explains, and one
    /// whose last decimal OCR lost, which ``amountWithLostDecimal(_:ocrLines:)`` explains. So does
    /// an amount that the receipt goes on to round or to add tax to, which
    /// ``amountAfterRounding(_:ocrLines:)`` and
    /// ``amountWithKoreanTax(_:currencyCode:ocrLines:)`` explain.
    ///
    /// Time is O(n) for n characters of OCR text.
    ///
    /// - Parameters:
    ///   - total: The total the model read.
    ///   - currencyCode: The ISO 4217 code of the total, or nil when unknown.
    ///   - ocrLines: Vision OCR lines of the receipt.
    public static func correctedTotal(
        _ total: Double,
        currencyCode: String? = nil,
        ocrLines: [String]
    ) -> Double? {
        guard total > 0, total <= largestAmount else { return nil }
        if let amount = thousands(total, currencyCode: currencyCode, ocrLines: ocrLines)
            ?? amountWithLostDecimal(total, ocrLines: ocrLines)
            ?? amountAfterRounding(total, ocrLines: ocrLines)
            ?? amountWithKoreanTax(total, currencyCode: currencyCode, ocrLines: ocrLines)
        {
            return amount
        }
        let printed = amounts(in: ocrLines)
        let totalKey = key(total)
        guard !printed.isEmpty, printed[totalKey] == nil else { return nil }
        let significantDigits = significantDigits(of: total)
        if totalKey.isMultiple(of: 100) {
            let candidateKey = totalKey / 100
            let twoDecimalAmounts = amounts(in: ocrLines, fractionDigits: 2)
            let withDecimalMark = twoDecimalAmounts[candidateKey]
            let readsSplitAmounts =
                withDecimalMark != nil || twoDecimalAmounts.count >= splitEvidenceCount
            let isSplit =
                readsSplitAmounts
                && ocrLines.contains { !splitAmountRanges(in: $0, key: candidateKey).isEmpty }
            if withDecimalMark != nil || isSplit {
                let otherText = ocrLines.map { line in
                    var other = line.replacing(/\d+(?:[.,]\d+)*/) { match in
                        let token = String(match.output)
                        let isCandidate =
                            fractionDigits(of: token) == 2
                            && amount(token).map(key) == candidateKey
                        return isCandidate ? " " : token
                    }
                    if readsSplitAmounts {
                        for range in splitAmountRanges(in: other, key: candidateKey).reversed() {
                            other.replaceSubrange(range, with: " ")
                        }
                    }
                    return other
                }
                return printsNumber(significantDigits, in: otherText)
                    ? nil : withDecimalMark ?? Double(candidateKey) / 100
            }
        }
        if let amount = amountWithAddedZeros(total, ocrLines: ocrLines) { return amount }
        guard !prints(significantDigits, in: ocrLines) else { return nil }

        let candidates = printed.filter { candidateKey, _ in
            candidateKey * 10 == totalKey
        }
        guard candidates.count == 1, let corrected = candidates.first?.value else {
            return nil
        }
        return corrected
    }

    /// The printed amount a thousand times `total`, or `nil` when there is none or `total` can be
    /// right.
    ///
    /// The model takes the mark that groups thousands for a decimal mark (61,600 rupiah read as
    /// 61.6). Only a currency without decimals shows that this is wrong.
    private static func thousands(
        _ total: Double,
        currencyCode: String?,
        ocrLines: [String]
    ) -> Double? {
        guard let currencyCode, Locale.Currency(currencyCode).isISOCurrency,
            total != total.rounded()
        else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        guard formatter.maximumFractionDigits == 0 else { return nil }
        return amounts(in: ocrLines, fractionDigits: 3)[key(total * 1000)]
    }

    /// The amount printed with two decimals that begins with the digits of `total`, or `nil` when
    /// there is none, more than one, or `total` is printed with two decimals itself.
    ///
    /// OCR can lose the last digit of an amount and leave a mark in its place ("7.4." beside
    /// "7.49"). Without that mark an amount with one decimal stands: some receipts print "20.2",
    /// and after rounding "12.5" is right beside "12.56".
    private static func amountWithLostDecimal(_ total: Double, ocrLines: [String]) -> Double? {
        let totalKey = key(total)
        guard totalKey.isMultiple(of: 10), !totalKey.isMultiple(of: 100),
            ocrLines.contains(where: { line in
                line.matches(of: /(\d+(?:[.,]\d{3})*[.,]\d)[.,](?!\d)/)
                    .contains { amount(String($0.output.1)).map(key) == totalKey }
            })
        else { return nil }
        let printed = amounts(in: ocrLines, fractionDigits: 2)
        guard printed[totalKey] == nil else { return nil }
        let candidates = (1...9).compactMap { printed[totalKey + $0] }
        return candidates.count == 1 ? candidates.first : nil
    }

    /// The printed amount that `total` was rounded to, or `nil` when the receipt does not round it.
    ///
    /// Where the smallest coin is five cents, a receipt prints the total, a rounding line and then
    /// the amount due (30.24, 0.01 and 30.25), and the model can take the first for the last. The
    /// amount due ends in 0 or 5, so a `total` that does too stands.
    private static func amountAfterRounding(_ total: Double, ocrLines: [String]) -> Double? {
        let totalKey = key(total)
        guard !totalKey.isMultiple(of: 5),
            ocrLines.contains(where: {
                $0.lowercased().filter { !$0.isWhitespace }.contains("rounding")
            })
        else { return nil }
        let printed = amounts(in: ocrLines, fractionDigits: 2)
        guard printed[totalKey] != nil else { return nil }
        let candidates = (1...4).filter { printed[$0] != nil }
            .flatMap { [totalKey - $0, totalKey + $0] }
            .filter { $0.isMultiple(of: 5) }
            .compactMap { printed[$0] }
        return candidates.count == 1 ? candidates.first : nil
    }

    /// The printed amount that is `total` with the Korean value-added tax, or `nil` when `total`
    /// is not the amount before tax.
    ///
    /// A Korean receipt splits the amount paid into the supply value and a tax of a tenth of it
    /// (23,428 and 2,342 of 25,770), and the model can take the supply value for the total. All
    /// three must be printed.
    ///
    /// The amount paid is a multiple of ten won, so a `total` that is one too stands: a discount or
    /// the change can also be a tenth of it (11,000 less 1,000).
    private static func amountWithKoreanTax(
        _ total: Double,
        currencyCode: String?,
        ocrLines: [String]
    ) -> Double? {
        guard currencyCode == "KRW", total >= 10, total == total.rounded(),
            total.remainder(dividingBy: 10) != 0
        else { return nil }
        let printed = amounts(in: ocrLines)
        guard printed[key(total)] != nil else { return nil }
        let tax = (total / 10).rounded(.down)
        let candidates = [tax, tax + 1].filter { printed[key($0)] != nil }
            .map { total + $0 }
            .filter { $0.remainder(dividingBy: 10) == 0 }
            .compactMap { printed[key($0)] }
        return candidates.count == 1 ? candidates.first : nil
    }

    /// The printed amount to use in place of an item's price, or `nil` when `price` stands.
    ///
    /// The model misreads item prices the way it misreads totals. An item that costs no more than
    /// the whole receipt is plausible and stands, because OCR loses digits too ("33, 00" for
    /// 33,000).
    ///
    /// - Parameters:
    ///   - price: The price the model read.
    ///   - total: The total of the receipt, after
    ///     ``correctedTotal(_:currencyCode:ocrLines:)``.
    ///   - ocrLines: Vision OCR lines of the receipt.
    static func correctedItemPrice(_ price: Double, total: Double?, ocrLines: [String]) -> Double? {
        guard let total, total > 0, price > total else { return nil }
        return correctedTotal(price, ocrLines: ocrLines).flatMap { $0 <= total ? $0 : nil }
    }

    /// The amount printed with two decimals that `total` is a thousand or ten thousand times of,
    /// or `nil` when there is none, more than one, or `total` is printed as a number of its own.
    ///
    /// The model sometimes drops the decimal mark and adds zeros as well (4,90 read as 4900 and
    /// 2.20 as 22000).
    ///
    /// A receipt that prints thousands ("61,600") is left alone. Its two-decimal amounts can be
    /// thousands that lost a digit in OCR ("33,00" for 33,000), and then `total` is right.
    static func amountWithAddedZeros(_ total: Double, ocrLines: [String]) -> Double? {
        guard amounts(in: ocrLines, fractionDigits: 3).isEmpty else { return nil }
        let printed = amounts(in: ocrLines, fractionDigits: 2)
        let totalKey = key(total)
        let candidates = [1000, 10_000].filter(totalKey.isMultiple(of:))
            .compactMap { printed[totalKey / $0] }
        guard candidates.count == 1, let candidate = candidates.first else { return nil }
        let otherText = ocrLines.map { line in
            line.replacing(/\d+(?:[.,]\d+)*/) { match in
                let token = String(match.output)
                return fractionDigits(of: token) == 2
                    && amount(token).map(key) == key(candidate) ? " " : token
            }
        }
        return printsNumber(significantDigits(of: total), in: otherText) ? nil : candidate
    }

    /// How many different amounts a receipt must print with two decimals before a number, a
    /// space and two digits is read as an amount that lost its decimal mark.
    static let splitEvidenceCount = 2

    /// Where `line` prints the amount with `key` as a whole number, one space and two digits
    /// ("42 65" for 42.65), in order.
    ///
    /// The whole number may group thousands ("1,261 40"). A first number with its own decimals
    /// ("12.50 73") is another amount, and so is a second number of any other length. Numbers
    /// inside a date, a time or a product code are not amounts: a slash or colon directly
    /// before the pair, or a slash, colon, percent sign or letter directly after it, rules it
    /// out ("18/01/2018 17:09", "YE44 35W").
    static func splitAmountRanges(in line: String, key: Int) -> [Range<String.Index>] {
        let tokens = line.matches(of: /\d+(?:[.,]\d+)*/)
        var ranges = [Range<String.Index>]()
        var index = 0
        while index + 1 < tokens.count {
            let whole = tokens[index]
            let fraction = tokens[index + 1]
            let wholeToken = String(whole.output)
            let hasDecimals = fractionDigits(of: wholeToken).map { $0 != 3 } ?? false
            let before =
                whole.range.lowerBound > line.startIndex
                ? line[line.index(before: whole.range.lowerBound)] : nil
            let after =
                fraction.range.upperBound < line.endIndex ? line[fraction.range.upperBound] : nil
            let isInDateOrCode =
                before == "/" || before == ":" || after == "/" || after == ":" || after == "%"
                || (after?.isLetter ?? false)
            guard !hasDecimals, !isInDateOrCode, fraction.output.count == 2,
                fraction.output.allSatisfy(\.isWholeNumber),
                line[whole.range.upperBound..<fraction.range.lowerBound] == " ",
                let wholeAmount = amount(wholeToken),
                let hundredths = Int(fraction.output),
                Self.key(wholeAmount) + hundredths == key
            else {
                index += 1
                continue
            }
            ranges.append(whole.range.lowerBound..<fraction.range.upperBound)
            index += 2
        }
        return ranges
    }

    /// Whether a line has `digits` in a row once everything but digits is removed.
    private static func prints(_ digits: String, in lines: [String]) -> Bool {
        lines.contains { String($0.filter(\.isWholeNumber)).contains(digits) }
    }

    /// Whether a line prints `digits` as a number of its own: whole groups of digits in a row
    /// that spell it, with only spaces, dots, commas or apostrophes between them ("2 400" and
    /// "2'400,00" for "2400").
    ///
    /// Digits that only run through a longer group do not count. OCR reads a currency sign as
    /// a digit on faint print ("$42 65" as "542 65"), and that line prints 542 and 65, not
    /// 4265.
    private static func printsNumber(_ digits: String, in lines: [String]) -> Bool {
        lines.contains { line in
            line.matches(of: /\d+(?:[ .,'’]+\d+)*/)
                .contains { run in
                    let groups = run.output.split(whereSeparator: { !$0.isWholeNumber })
                    return groups.indices.contains { start in
                        var spelled = ""
                        for group in groups[start...] where spelled.count < digits.count {
                            spelled += group
                        }
                        return spelled == digits
                    }
                }
        }
    }

    /// The number of digits after the last dot or comma of a printed number, or `nil` when it
    /// has neither.
    private static func fractionDigits(of token: String) -> Int? {
        let groups = token.split(whereSeparator: { $0 == "." || $0 == "," })
        return groups.count > 1 ? groups.last?.count : nil
    }

    /// Every amount printed in the OCR lines, keyed by ``key(_:)``.
    ///
    /// A dot or comma before exactly three digits groups thousands ("60.000" is 60000), as in the
    /// model's total rule; a dot or comma before one or two final digits is a decimal mark.
    ///
    /// - Parameters:
    ///   - ocrLines: Vision OCR lines of the receipt.
    ///   - fractionDigits: When set, only amounts printed with this many decimals.
    package static func amounts(in ocrLines: [String], fractionDigits: Int? = nil) -> [Int: Double]
    {
        var amounts = [Int: Double]()
        for line in ocrLines.map({ joiningDecimals(joiningThousands($0)) }) {
            for match in line.matches(of: /\d+(?:[.,]\d+)*/) {
                let token = String(match.output)
                if let fractionDigits, Self.fractionDigits(of: token) != fractionDigits {
                    continue
                }
                guard let amount = amount(token), amount > 0 else { continue }
                amounts[key(amount)] = amount
            }
        }
        return amounts
    }

    /// The line with thousands groups that OCR set apart with a space ("6, 940") joined again.
    static func joiningThousands(_ line: String) -> String {
        line.replacing(/(\d)([.,]) (?=\d{3}(?!\d))/) { "\($0.output.1)\($0.output.2)" }
    }

    /// The line with decimals that OCR set apart with a space ("5, 57") joined again.
    ///
    /// Only a whole number takes decimals, and only when no other mark or digit follows them, so
    /// dates ("26. 04. 2026") and neighboring amounts ("1.50, 25") stay as they are.
    static func joiningDecimals(_ line: String) -> String {
        line.replacing(/(^|[^\d.,])(\d+(?:[.,]\d{3})*[.,]) (\d{2})(?![\d.,])/) {
            "\($0.output.1)\($0.output.2)\($0.output.3)"
        }
    }

    /// The line with the amounts that OCR split after a dot or comma joined again, as the model
    /// reads it: "2. 20" becomes "2.20" and "6, 940" becomes "6,940".
    ///
    /// The model takes a split amount for two numbers or adds digits to it. A mark and a space
    /// also follow a number in a list ("1. 100 Plus") and the parts of a date ("2026. 10. 11"),
    /// so a line where a word follows the digits, or with such a date, stays as it is.
    static func joiningSplitAmounts(_ line: String) -> String {
        guard !line.contains(/\d[.,] \d+[.,] \d{1,2}(?!\d)/),
            !line.contains(/\d[.,] \d{2,3} ?\p{L}{2}/)
        else { return line }
        return joiningDecimals(joiningThousands(line))
    }

    /// The largest amount a receipt total is checked against. Longer digit runs are barcodes,
    /// card numbers or approval numbers, and their hundredths would not fit ``key(_:)``.
    static let largestAmount = 1_000_000_000_000.0

    /// The amount a printed number stands for, or `nil` when it is not an amount.
    static func amount(_ token: String) -> Double? {
        var groups = token.split(whereSeparator: { $0 == "." || $0 == "," }).map(String.init)
        guard !groups.isEmpty else { return nil }
        var fraction = ""
        if groups.count > 1, let last = groups.last, last.count <= 2 {
            fraction = last
            groups.removeLast()
        }
        guard groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        guard
            let amount = Double(
                fraction.isEmpty ? groups.joined() : groups.joined() + "." + fraction
            ),
            amount <= largestAmount
        else { return nil }
        return amount
    }

    /// The digits of an amount without its trailing fraction zeros: "156000" for 156000,
    /// "125" for 1.25. Any way of printing the amount contains them in this order.
    static func significantDigits(of amount: Double) -> String {
        var digits = String(key(amount))
        for _ in 0..<2 where digits.count > 1 && digits.hasSuffix("0") {
            digits.removeLast()
        }
        return digits
    }

    /// The amount in hundredths, so amounts compare exactly. `amount` is at most
    /// ``largestAmount``.
    package static func key(_ amount: Double) -> Int {
        Int((amount * 100).rounded())
    }
}
