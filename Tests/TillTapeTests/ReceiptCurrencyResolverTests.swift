import Testing

@testable import TillTape

@Suite("Receipt currency resolver")
struct ReceiptCurrencyResolverTests {
    /// A receipt and every hint about its currency.
    struct Hints: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let lines: [String]
        var read: String?
        var country: String?
        var appExpects: String?
        let expected: String?
    }

    static let korean = ["영수증", "아메리카노 4,500", "부가세 409", "합계 4,500"]
    static let english = ["RECEIPT", "Flat white 5.50", "Thank you for coming", "TOTAL 5.50"]

    @Test(
        arguments: [
            Hints(
                testDescription: "A clear print of a currency without rules stands for the country",
                lines: ["TOTAL HK$88.00"],
                read: "USD",
                country: "HKG",
                expected: "HKD"
            ),
            Hints(
                testDescription: "A clear print of a currency without rules beats the expected one",
                lines: ["TOTAL HK$88.00"],
                country: "HKG",
                appExpects: "SGD",
                expected: "HKD"
            ),
            Hints(
                testDescription: "A clear print that only the app expects stands",
                lines: ["TOTAL HK$88.00"],
                appExpects: "HKD",
                expected: "HKD"
            ),
            Hints(
                testDescription: "A room number is not the currency",
                lines: ["New York, NY 10001", "RM 204", "TOTAL $45.00"],
                read: "USD",
                country: "USA",
                expected: "USD"
            ),
            Hints(
                testDescription: "A clear dollar also stands for the bare signs beside it",
                lines: ["Coffee $8.90", "TOTAL US$8.90"],
                appExpects: "SGD",
                expected: "USD"
            ),
            Hints(
                testDescription: "A clear print stands when the model left the currency empty",
                lines: ["SUMME 12,50 €"],
                appExpects: "KRW",
                expected: "EUR"
            ),
            Hints(
                testDescription: "A clear print stands when the model misread it",
                lines: ["서울 강남구 테헤란로 1", "합계 US$8.90"],
                read: "KRW",
                expected: "USD"
            ),
            Hints(
                testDescription: "Of two clear prints the one a hint names stands",
                lines: ["서울 강남구 테헤란로 1", "합계 ₩12,000", "US$8.90"],
                expected: "KRW"
            ),
            Hints(
                testDescription: "An expected currency the printed symbol rules out is dropped",
                lines: ["TOTAL $8.90"],
                appExpects: "KRW",
                expected: nil
            ),
            Hints(
                testDescription: "The address stands beside a symbol it does not use",
                lines: ["서울 강남구 테헤란로 1", "$ 4,500"],
                appExpects: "JPY",
                expected: "KRW"
            ),
            Hints(
                testDescription: "A blank expected currency is no hint",
                lines: english,
                appExpects: " ",
                expected: nil
            ),
            Hints(
                testDescription: "A clear print beats every other hint",
                lines: ["서울 강남구 테헤란로 1", "합계 US$8.90"],
                read: "USD",
                country: "KOR",
                appExpects: "KRW",
                expected: "USD"
            ),
            Hints(
                testDescription:
                    "The address beats the model's country, the language and the expected currency",
                lines: english + ["313 Orchard Road", "Singapore 238895"],
                read: "USD",
                country: "USA",
                appExpects: "KRW",
                expected: "SGD"
            ),
            Hints(
                testDescription: "The address decides a shared dollar sign",
                lines: ["Singapore 238895", "TOTAL $8.90"],
                read: "USD",
                country: "USA",
                appExpects: "USD",
                expected: "SGD"
            ),
            Hints(
                testDescription: "An address split over two lines is found",
                lines: english + ["313 Orchard Road Singapore", "238895"],
                appExpects: "KRW",
                expected: "SGD"
            ),
            Hints(
                testDescription: "The model's country covers an address without rules",
                lines: ["TOTAL $88.00"],
                read: "USD",
                country: "HKG",
                appExpects: "KRW",
                expected: "HKD"
            ),
            Hints(
                testDescription: "The language beats the expected currency",
                lines: korean,
                appExpects: "SGD",
                expected: "KRW"
            ),
            Hints(
                testDescription: "English tells no currency, and the expected one is no proof",
                lines: english,
                appExpects: "SGD",
                expected: nil
            ),
            Hints(
                testDescription: "The expected currency settles a shared symbol",
                lines: ["TOTAL $8.90"],
                appExpects: "sgd",
                expected: "SGD"
            ),
            Hints(
                testDescription: "A hint the shared symbol cannot stand for is skipped",
                lines: ["TOTAL $8.90"],
                read: "USD",
                country: "KOR",
                appExpects: "SGD",
                expected: "SGD"
            ),
            Hints(
                testDescription:
                    "A shared symbol without a matching hint keeps the model's currency",
                lines: ["TOTAL $8.90"],
                read: "USD",
                appExpects: "KRW",
                expected: "USD"
            ),
            Hints(
                testDescription: "An unknown country is no hint",
                lines: english,
                country: "???",
                appExpects: "SGD",
                expected: nil
            ),
            Hints(
                testDescription: "A currency the model guessed is dropped when nothing supports it",
                lines: english,
                read: "USD",
                expected: nil
            ),
        ]
    )
    func strongestHintDecides(hints: Hints) {
        let resolver = ReceiptCurrencyResolver(
            lines: hints.lines,
            expectedCurrencyCode: hints.appExpects
        )
        #expect(
            resolver.currencyCode(read: hints.read, countryCode: hints.country) == hints.expected
        )
    }

    @Test("A weakly recognized language is no hint")
    func weakLanguage() {
        let lines = ["Dine In", "1. 24. Stir Fried Beef", "Banh Mi", "Cashier: Stall 02", "17.80"]
        let resolver = ReceiptCurrencyResolver(lines: lines, expectedCurrencyCode: "SGD")
        #expect(resolver.currencyCode(read: nil, countryCode: nil) == nil)
    }

    @Test(
        "Invoice numbers and amounts are not addresses",
        arguments: [
            ["Nº factura simplificada: S310105/0939060"],
            ["SUBTOTALE", "IN. 20911"],
            ["TOTAL", "OR 12345"],
            ["Order ID 12345"],
            ["CHECK IN 12345"],
            ["München, DE 80336"],
            ["ID 65027"],
            ["DE 80336"],
            ["IN 12345"],
            ["Ref", "CA 940401"],
            ["CA 12345"],
            ["TX 12345"],
            ["Order", "TN 10234"],
            ["Via Roma 1", "MI 20121"],
            ["Washington 12345"],
            ["CIF: RO12345678"],
            ["VAT DE123456789"],
            ["Hotel Berlin", "Customer VAT No: GB123456789"],
            ["Your VAT number GB123456789"],
            ["SSD 512 GB 123456789"],
            ["C.I.F. 12345678 R.C. J40/123/2010"],
            ["CIF: 12345678 S.C. Example SRL"],
            ["NIF: 501234567"],
            ["Receipt No. S123456"],
            ["Invoice S310105"],
            ["SKU B12 2EA"],
            ["MacBook Air M2 8GB"],
            ["T5 2XL 19.90"],
            ["Table A1", "2EA Coke"],
            ["Medan Selera Kampung Baru"],
            ["北海道牛乳 28"],
            ["Bún chả Hà Nội 12.50"],
        ]
    )
    func noAddress(lines: [String]) {
        #expect(ReceiptRules.shared.countries(ofAddressIn: lines).isEmpty)
    }

    @Test(
        "An address is recognized as its own country's only",
        arguments: [
            ("서울 강남구 테헤란로 1", "KR"), ("충북 흥덕구 복대동 107-1", "KR"),
            ("東京都渋谷区神南1-2-3", "JP"), ("广东省深圳市南山区", "CN"),
            ("Blk 768 Woodlands Ave 6 S730768", "SG"), ("51200 Kuala Lumpur", "MY"),
            ("Jl. Sudirman No. 1", "ID"), ("อ.เมือง จ.เชียงใหม่", "TH"),
            ("Quận 1, TP. HCM", "VN"), ("New York, NY 10001", "US"),
            ("2160 Example Turnpike\nCommack\nNY 11725", "US"),
            ("98 Example Hwy\nCommack, New York 11725-3432", "US"),
            ("C Example, 2-4\nCIF: B-12345678", "ES"), ("N.I.F. A12345678", "ES"),
            ("NIF: 12345678Z", "ES"), ("CIF: ESB12345678", "ES"), ("Denver\nCO 80202", "US"),
            ("10 Downing Street, London SW1A 2AA", "GB"),
            ("Southampton\nS040 7BE", "GB"), ("VAT NO:GB123456789", "GB"),
            ("VAT Reg. No. GB 123 4567 89", "GB"),
            ("VAT Registration Number: GB123456789", "GB"),
        ]
    )
    func addressCountry(address: String, country: String) {
        let countries = ReceiptRules.shared.countries(ofAddressIn: [address])
        #expect(countries.map(\.country) == [country])
    }
}
