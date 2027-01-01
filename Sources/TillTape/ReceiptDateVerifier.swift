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

        /// The ISO 8601 date in the first order that gives a date that exists, or nil.
        func isoDate(in orders: [[Part]]) -> String? {
            orders.lazy.compactMap(isoDate(in:)).first
        }

        /// The ISO 8601 date in `order`, or nil when there is no such date.
        func isoDate(in order: [Part]) -> String? {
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
            // A year of another calendar, such as the Buddhist 2569, stays as read.
            guard let year = components.year, let month = components.month,
                let day = components.day, (1990...2099).contains(year),
                components.isValidDate(in: Calendar(identifier: .gregorian))
            else { return nil }
            return "\(year)-\(ReceiptDateVerifier.twoDigits(month))"
                + "-\(ReceiptDateVerifier.twoDigits(day))"
        }
    }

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
            let printed = Set(
                ocrLines.flatMap(printedDates)
                    .compactMap { $0.isoDate(in: order) ?? $0.isoDate(in: yearFirst) }
            )
            guard printed.contains(swapped), !printed.contains(date) else { return read }
            return swapped + read[match.range.upperBound...]
        }

        let orders = [order, dayFirst, monthFirst, yearFirst].compactMap(\.self)
        guard let date = printedDates(in: read).first?.isoDate(in: orders) else { return read }
        return [date, time(in: read)].compactMap(\.self).joined(separator: "T")
    }

    /// The order of day, month and year in a country with bundled rules.
    private static func order(inCountry code: String) -> [Part]? {
        let code = code.uppercased()
        guard
            let country = ReceiptRules.shared.countries
                .first(where: { $0.country == code || $0.alpha3 == code }),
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

    /// The time in `text` as `HH:mm` or `HH:mm:ss`, or nil when it has none.
    private static func time(in text: String) -> String? {
        guard
            let match = text.firstMatch(
                of: /(\d{1,2}):(\d{2})(:\d{2})?(?: ?([AaPp])\.?[Mm])?(?!\d)/
            ),
            var hour = Int(match.1), let minute = Int(match.2), minute < 60
        else { return nil }
        if let half = match.4?.lowercased() {
            hour = hour % 12 + (half == "p" ? 12 : 0)
        }
        guard hour < 24 else { return nil }
        return "\(twoDigits(hour)):\(match.2)\(match.3 ?? "")"
    }

    private static func twoDigits(_ number: Int) -> String {
        number.formatted(
            .number.precision(.integerLength(2)).locale(Locale(identifier: "en_US_POSIX"))
        )
    }
}
