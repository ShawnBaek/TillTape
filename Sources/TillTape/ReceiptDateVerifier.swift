import Foundation

/// Corrects the purchase date the model read, by the order in which the receipt's country writes
/// day, month and year.
///
/// The model sometimes copies the date as printed ("30/11/24 11:57") instead of writing ISO 8601,
/// or takes the day for the month (01/12/24 as 12 January on an Italian receipt).
enum ReceiptDateVerifier {
    private enum Part { case day, month, year }

    /// A date as printed: three numbers, whose order is not known yet.
    private struct PrintedDate {
        let numbers: [Substring]

        /// The ISO 8601 date, or nil when the receipt does not settle it.
        ///
        /// A date that starts with a full year has one reading. Any other is read in `order`. When
        /// that gives no date, a date with a full year is still clear if only one order fits
        /// (12/25/2026). In an unknown country so is 12/25/26, which cannot start with its year.
        func isoDate(in order: [Part]?) -> String? {
            if numbers[0].count == 4 { return isoDate(ordered: yearFirst) }
            if let order, let date = isoDate(ordered: order) { return date }
            let hasFullYear = numbers[2].count == 4
            guard hasFullYear || (order == nil && isoDate(ordered: yearFirst) == nil) else {
                return nil
            }
            let dates = Set([dayFirst, monthFirst].compactMap(isoDate(ordered:)))
            return dates.count == 1 ? dates.first : nil
        }

        /// The ISO 8601 date in `order`, or nil when there is no such date.
        private func isoDate(ordered order: [Part]) -> String? {
            var components = DateComponents()
            for (part, text) in zip(order, numbers) {
                guard let number = Int(text) else { return nil }
                switch part {
                case .day where text.count <= 2: components.day = number
                case .month where text.count <= 2: components.month = number
                case .year where text.count == 2: components.year = 2000 + number
                case .year where text.count == 4: components.year = number
                default: return nil
                }
            }
            guard let year = components.year, let month = components.month,
                let day = components.day, plausibleYears.contains(year),
                components.isValidDate(in: Calendar(identifier: .gregorian))
            else { return nil }
            return "\(year)-\(twoDigits(month))-\(twoDigits(day))"
        }
    }

    /// Leaves out the years of other calendars, such as the Buddhist 2569, also printed as 69.
    private static let plausibleYears = 1990...2049
    private static let yearFirst: [Part] = [.year, .month, .day]
    private static let dayFirst: [Part] = [.day, .month, .year]
    private static let monthFirst: [Part] = [.month, .day, .year]

    /// The date as ISO 8601, or `read` when nothing on the receipt corrects it.
    ///
    /// - Parameters:
    ///   - read: The purchase date the model read, with the time when printed.
    ///   - countryCode: The ISO 3166-1 code of the receipt's country, or nil when unknown. Day and
    ///     month are only swapped in a known country.
    ///   - ocrLines: The printed lines.
    static func correctedCreatedAt(
        _ read: String,
        countryCode: String?,
        ocrLines: [String]
    ) -> String {
        let order = countryCode.flatMap(order(inCountry:))
        if let match = read.prefixMatch(of: /(\d{4})-(\d{2})-(\d{2})(?!\d)/) {
            guard let order, order.last == .year else { return read }
            let date = String(match.0)
            let swapped = "\(match.1)-\(match.3)-\(match.2)"
            let printed = Set(ocrLines.flatMap(printedDates).compactMap { $0.isoDate(in: order) })
            guard printed.contains(swapped), !printed.contains(date) else { return read }
            return swapped + read[match.range.upperBound...]
        }

        guard
            let match = read.prefixMatch(
                of: /(\d{1,4}) ?([.\/\-]) ?(\d{1,2}) ?\2 ?(\d{4}|\d{1,2})(?![.\/\-]?\d)/
            ),
            let date = PrintedDate(numbers: [match.1, match.3, match.4]).isoDate(in: order),
            let time = isoTime(read[match.range.upperBound...])
        else { return read }
        return date + time
    }

    /// The order of day, month and year in a country with bundled rules.
    private static func order(inCountry code: String) -> [Part]? {
        let code = code.uppercased()
        guard
            let country = ReceiptRules.shared.countries
                .first(where: { $0.country == code || $0.alpha3 == code }),
            // A Japanese year of two digits can be one of the era: 08 is 2026 as well as 2008.
            country.country != "JP",
            let language = country.languages.first,
            let format = DateFormatter.dateFormat(
                fromTemplate: "yMd",
                options: 0,
                locale: Locale(
                    languageCode: Locale.LanguageCode(language),
                    languageRegion: Locale.Region(country.country)
                )
            )
        else { return nil }
        var order = [Part]()
        for character in format {
            let part: Part? =
                switch character {
                case "d": .day
                case "M": .month
                case "y": .year
                default: nil
                }
            if let part, !order.contains(part) { order.append(part) }
        }
        return order.count == 3 ? order : nil
    }

    /// Every three numbers in `text` with the same mark between them.
    private static func printedDates(in text: String) -> [PrintedDate] {
        text.matches(
            of:
                /(?:^|[^\d.\/\-]|[^\d][.\/\-])(\d{1,4})(?: ?([.\/\-]) ?)(\d{1,2}) ?\2 ?(\d{4}|\d{1,2})(?![.\/\-]?\d)/
        )
        .map { PrintedDate(numbers: [$0.1, $0.3, $0.4]) }
    }

    /// The text after a date as the time of ISO 8601, or nil when it is anything but a time.
    ///
    /// - Returns: An empty string for no text, and otherwise the time after a `T`, with the seconds
    ///   and the time zone when the text has them.
    private static func isoTime(_ text: Substring) -> String? {
        guard text.contains(where: { !$0.isWhitespace }) else { return "" }
        let pattern =
            /[T,\s]*(am|pm|오전|오후|上午|下午|午前|午後)?\s*(\d{1,2})[:.h](\d{2})(?:[:.](\d{2}))?\s*(?:([ap])\.?\s?(?:m\.?)?)?\s*(Z|[+\-]\d{2}:?\d{2})?\s*/
            .ignoresCase()
        guard let match = text.wholeMatch(of: pattern),
            var hour = Int(match.2), hour < 24, let minute = Int(match.3), minute < 60
        else { return nil }
        if let half = match.1 ?? match.5 {
            let isAfternoon = ["p", "pm", "오후", "下午", "午後"].contains(half.lowercased())
            guard isAfternoon || hour <= 12 else { return nil }
            hour = hour % 12 + (isAfternoon ? 12 : 0)
        }
        let seconds = match.4.map { ":\($0)" } ?? ""
        return "T\(twoDigits(hour)):\(match.3)\(seconds)\(match.6 ?? "")"
    }

    private static func twoDigits(_ number: Int) -> String {
        number.formatted(
            .number.precision(.integerLength(2)).locale(Locale(identifier: "en_US_POSIX"))
        )
    }
}
