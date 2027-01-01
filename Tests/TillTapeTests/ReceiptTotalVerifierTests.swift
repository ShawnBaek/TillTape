import CoreImage
import Testing

@testable import TillTape

@Suite("Receipt total check against OCR")
struct ReceiptTotalVerifierTests {
    @Test("A total that OCR found stands")
    func keepsPrintedTotal() {
        #expect(
            ReceiptTotalVerifier.correctedTotal(156_000, ocrLines: ["Total 156,000", "1,560,000"])
                == nil
        )
    }

    @Test("A total with a digit added becomes the printed amount; with one dropped it stands")
    func correctsTenfold() {
        let lines = ["Subtotal 141,818", "Total 156,000"]
        #expect(ReceiptTotalVerifier.correctedTotal(1_560_000, ocrLines: lines) == 156_000)
        #expect(ReceiptTotalVerifier.correctedTotal(15_600, ocrLines: lines) == nil)
    }

    @Test("A total with one changed digit stands, as OCR misreads digits too")
    func keepsOneDigitDifference() {
        #expect(ReceiptTotalVerifier.correctedTotal(38_000, ocrLines: ["TOTAL 35,000"]) == nil)
    }

    @Test("Barcodes and other long digit runs are not amounts")
    func skipsLongDigitRuns() {
        let lines = ["합계 27,640", "2023051710096669000276406161", "8801068912821"]
        #expect(ReceiptTotalVerifier.amount("2023051710096669000276406161") == nil)
        #expect(ReceiptTotalVerifier.correctedTotal(276_400, ocrLines: lines) == 27_640)
        #expect(ReceiptTotalVerifier.correctedTotal(1e30, ocrLines: lines) == nil)
    }

    @Test("A total stands when no printed amount is a tenth of it")
    func keepsAmbiguousTotal() {
        #expect(ReceiptTotalVerifier.correctedTotal(52_000, ocrLines: ["51,300", "46,636"]) == nil)
        #expect(
            ReceiptTotalVerifier.correctedTotal(15_700, ocrLines: ["156,000", "1,560"]) == nil
        )
        #expect(ReceiptTotalVerifier.correctedTotal(12, ocrLines: []) == nil)
    }

    @Test(
        "A total printed with another country's digit grouping stands",
        arguments: [
            (1_234.56, ["TOTAL 1 234,56", "12.345,60"]),
            (1_234.5, ["Total CHF 1'234.50", "123.45"]),
            (123_456.0, ["Grand Total 1,23,456.00", "12,345.60"]),
            (1.25, ["Total KWD 1.250", "12.50"]),
            (12_500.0, ["合計 ¥12,500", "お預り ¥125,000"]),
        ]
    )
    func keepsTotalInOtherGrouping(total: Double, lines: [String]) {
        #expect(ReceiptTotalVerifier.correctedTotal(total, ocrLines: lines) == nil)
    }

    @Test(
        "Printed numbers read as amounts",
        arguments: [
            ("60.000", 60_000.0), ("1,234,567", 1_234_567.0), ("8.90", 8.9), ("1.234,56", 1_234.56),
            ("909", 909.0), ("1,234.56", 1_234.56), ("12,50", 12.5), ("0.99", 0.99),
        ]
    )
    func readsAmounts(token: String, amount: Double) {
        #expect(ReceiptTotalVerifier.amount(token) == amount)
    }

    @Test("A number whose groups are not thousands is not an amount")
    func rejectsOtherNumbers() {
        #expect(ReceiptTotalVerifier.amount("12.3456") == nil)
    }

    @Test(
        "Digits inside a longer number do not keep a total without its decimal mark",
        arguments: [
            ["Coffee 4.50", "Cake 38.15", "TOTAL 42 65", "REF 114265"],
            ["Total 542 65", "Card $42.65", "Tax 3.10"],
            ["Total 842.65", "Card $42.65", "Tax 3.10"],
            ["Total 542 65", "Card $42 65", "Tax 3.10", "Item 9.90"],
        ]
    )
    func restoresDecimalMarkBesideLongerNumber(lines: [String]) {
        #expect(ReceiptTotalVerifier.correctedTotal(4_265, ocrLines: lines) == 42.65)
    }

    @Test(
        "A total printed as a number of its own stands beside the same digits with two decimals",
        arguments: [
            ["Total 4 265,00", "Item 42,65"],
            ["Total 4'265", "Item 42.65"],
        ]
    )
    func keepsTotalPrintedInGroups(lines: [String]) {
        #expect(ReceiptTotalVerifier.correctedTotal(4_265, ocrLines: lines) == nil)
    }

    @Test("A total without its decimal mark becomes the amount printed with two decimals")
    func restoresDecimalMark() {
        #expect(
            ReceiptTotalVerifier.correctedTotal(
                12_720.0,
                ocrLines: ["SUBTOTAL 120.00", "TOTAL 127.20", "CASH 150.00"]
            ) == 127.2
        )
        #expect(
            ReceiptTotalVerifier.correctedTotal(1_250.0, ocrLines: ["TOTAL 12,50"]) == 12.5
        )
    }

    @Test(
        "A total whose decimal mark was read as a space becomes that amount",
        arguments: [
            (4_265.0, ["Coffee 4.50", "Cake 38.15", "Total Amount $42 65"], 42.65),
            (4_265.0, ["Coffee 4.50", "Total Amount $42 65", "CARD $42.65"], 42.65),
            (4_265.0, ["Coffee 4.50", "Cake 38.15", "TOTAL 42 65", "CARD 42 65"], 42.65),
            (126_140.0, ["Room 1,200.00", "Tax 61.40", "TOTAL 1,261 40"], 1_261.4),
            (4_205.0, ["Coffee 4.50", "Cake 37.55", "TOTAL 42 05"], 42.05),
        ]
    )
    func restoresDecimalMarkReadAsSpace(total: Double, lines: [String], printed: Double) {
        #expect(ReceiptTotalVerifier.correctedTotal(total, ocrLines: lines) == printed)
    }

    @Test(
        "A total stands when a number, a space and two digits is not its amount",
        arguments: [
            (4_265.0, ["Coffee 4.50", "TOTAL 42 65"]),
            (4_265.0, ["Coffee 4,500", "Cake 38,150", "TOTAL 42 65"]),
            (4_265.0, ["Coffee 4.50", "Cake 38.15", "TOTAL 4 265"]),
            (4_265.0, ["Coffee 4.50", "Cake 38.15", "QTY 42 65", "TOTAL 4,265"]),
            (4_265.0, ["Coffee 4.50", "Cake 38.15", "TOTAL 42  65"]),
            (4_265.0, ["Coffee 4.50", "Cake 38.15", "TOTAL 42 650"]),
            (4_265.0, ["Coffee 4.50", "Cake 38.15", "TOTAL 4.2 65"]),
            (4_265.5, ["Coffee 4.50", "Cake 38.15", "TOTAL 42 65"]),
        ]
    )
    func keepsTotalWithoutSplitEvidence(total: Double, lines: [String]) {
        #expect(ReceiptTotalVerifier.correctedTotal(total, ocrLines: lines) == nil)
    }

    @Test("Every reading replaces a total that lost its decimal mark and keeps its currency")
    @MainActor
    func printedTotalEventKeepsCurrency() {
        let lines = ["Coffee 4.50", "Cake 38.15", "Total Amount $42 65"]
        var draft = ReceiptExtractionDraft()
        draft.apply(ReceiptExtractionEvent(kind: .total, currencyCode: "SGD", totalPrice: 4_265))

        let event = ReceiptAnalyzer.printedTotalEvent(for: draft, ocrLines: lines)
        #expect(event?.totalPrice == 42.65)
        if let event { draft.apply(event) }
        #expect(draft.totalPrice == 42.65)
        #expect(draft.currencyCode == "SGD")
        #expect(ReceiptAnalyzer.printedTotalEvent(for: draft, ocrLines: lines) == nil)
    }

    @Test("A split amount is found once per printing, whatever comes before it")
    func findsSplitAmounts() {
        #expect(ReceiptTotalVerifier.splitAmountRanges(in: "1 42 65", key: 4_265).count == 1)
        #expect(ReceiptTotalVerifier.splitAmountRanges(in: "$42 65 $42 65", key: 4_265).count == 2)
        #expect(ReceiptTotalVerifier.splitAmountRanges(in: "42 65", key: 4_266).isEmpty)
        #expect(ReceiptTotalVerifier.splitAmountRanges(in: "12.50 65", key: 1_265).isEmpty)
        #expect(ReceiptTotalVerifier.splitAmountRanges(in: "RM42 65", key: 4_265).count == 1)
    }

    @Test(
        "Numbers in a date, a time or a product code are not a split amount",
        arguments: [
            ("18/01/2018 17:09:21", 201_817), ("22 Mar 18 12:44 PM", 1_812),
            ("Start: 20/11/2017 03 PM", 201_703), ("YE44 35W TRACK", 4_435), ("VAT 42 65%", 4_265),
        ]
    )
    func ignoresDatesAndCodes(line: String, key: Int) {
        #expect(ReceiptTotalVerifier.splitAmountRanges(in: line, key: key).isEmpty)
    }

    @Test(
        "A total stands when no amount with two decimals has its digits",
        arguments: [
            (12_720.0, ["TOTAL 12.720"]),
            (12_720.0, ["TOTAL 12,720", "TAX 127.20"]),
            (12_720.0, ["TOTAL 1,272.0"]),
            (2_400.0, ["Pivo 24,00", "CELKEM 2 400,00"]),
            (3_500.0, ["Pad Thai 35.00", "TOTAL 3, 500.00"]),
            (120_000.0, ["Room 1,200.00", "TOTAL 1,20,000.00"]),
            (127.2, ["TOTAL 127.20"]),
            (12_720.5, ["TOTAL 127.20"]),
        ]
    )
    func keepsTotalWithoutDecimalEvidence(total: Double, lines: [String]) {
        #expect(ReceiptTotalVerifier.correctedTotal(total, ocrLines: lines) == nil)
    }

    @Test("A thousands group that OCR set apart with a space is one amount")
    func spacedThousands() {
        #expect(ReceiptTotalVerifier.amounts(in: ["합계: 6, 940"])[694000] == 6940)
        #expect(ReceiptTotalVerifier.amounts(in: ["1, 234, 567"])[123_456_700] == 1_234_567)
        #expect(ReceiptTotalVerifier.amounts(in: ["2, 40"])[24000] == nil)
    }

    @Test("Decimals that OCR set apart with a space belong to their amount")
    func joinsDecimalsAfterASpace() {
        #expect(ReceiptTotalVerifier.amounts(in: ["TOTALE COMPLESSIVO 5, 57"])[557] == 5.57)
        #expect(ReceiptTotalVerifier.amounts(in: ["Total (SGD) 2. 20"])[220] == 2.2)
        #expect(ReceiptTotalVerifier.amounts(in: ["TOTAL 1.234, 56"])[123_456] == 1234.56)
        #expect(ReceiptTotalVerifier.joiningDecimals("26. 04. 2026") == "26. 04. 2026")
        #expect(ReceiptTotalVerifier.joiningDecimals("1.50, 25") == "1.50, 25")
        #expect(ReceiptTotalVerifier.joiningDecimals("2, 405") == "2, 405")
    }

    @Test(
        "The model reads an amount that OCR split as one number",
        arguments: [
            ("2. 20", "2.20"), ("0. 60-", "0.60-"), ("1, 17 B", "1,17 B"), ("8. 13€", "8.13€"),
            ("***TOTAL RP38. 000", "***TOTAL RP38.000"), ("1, 980*", "1,980*"),
            ("1, 234, 567", "1,234,567"), ("1.234, 56", "1.234,56"),
        ]
    )
    func joinsSplitAmounts(line: String, joined: String) {
        #expect(ReceiptTotalVerifier.joiningSplitAmounts(line) == joined)
    }

    @Test(
        "Lists, dates and sizes are not split amounts",
        arguments: [
            "1. 100 Plus", "2. 50 CENT COOKIE", "1. 24. Stir Fried Beef", "2026. 10. 11",
            "26. 04. 2026", "1. 500ml", "001 해태써니텐오렌지 1. 5L", "12. 1.051",
            "SEKSYEN 10. 43300 SERI KEMBANGAN.", "1.50, 25",
        ]
    )
    func keepsOtherNumbers(line: String) {
        #expect(ReceiptTotalVerifier.joiningSplitAmounts(line) == line)
    }

    @Test("Rows join an amount within its own line only")
    func rowsJoinSplitAmounts() throws {
        func line(_ text: String, x: Double, y: Double) -> ReceiptOCRTextLine {
            ReceiptOCRTextLine(
                text: text,
                confidence: 1,
                boundingBox: CGRect(x: x, y: y, width: 0.2, height: 0.02)
            )
        }
        let lines = [
            line("Total (SGD)", x: 0.1, y: 0.5), line("2. 20", x: 0.7, y: 0.5),
            line("Qty 2.", x: 0.1, y: 0.4), line("20", x: 0.7, y: 0.4),
        ]
        let result = ReceiptOCRResult(
            image: try #require(
                CIContext()
                    .createCGImage(.black, from: CGRect(x: 0, y: 0, width: 4, height: 4))
            ),
            textLines: lines,
            score: ReceiptOCRQualityScorer.score(lines),
            rotationDegrees: 0,
            paper: nil
        )
        #expect(result.recognizedRows == ["Total (SGD) 2.20", "Qty 2. 20"])
    }

    @Test(
        "A total that lost its decimal mark and gained zeros becomes the printed amount",
        arguments: [
            (4900, ["TOTAL TTC:", "4,64", "4,90 EUR", "0,26", "4,90"], 4.9),
            (19000, ["19,00", "19,00 2", "18,01", "19,00 EUR"], 19),
            (22000, ["2.80", "0.60-", "2.20", "0.18"], 2.2),
        ] as [(Double, [String], Double)]
    )
    func removesAddedZeros(total: Double, lines: [String], printed: Double) {
        #expect(ReceiptTotalVerifier.correctedTotal(total, ocrLines: lines) == printed)
    }

    @Test(
        "A total stands on a receipt that prints thousands or the total in full",
        arguments: [
            (19000, ["19,00", "19 000"]),
            (19000, ["19,00", "19.000"]),
            (4900, ["4,90", "4'900.-"]),
            (33000, ["커피 23,000", "케이크 10,000", "합계 33, 00"]),
            (23000, ["33, 00", "23,00", "61,600"]),
            (19000, ["Tax 19.00%", "Total 519,000"]),
        ] as [(Double, [String])]
    )
    func keepsFullTotalBesideSmallAmount(total: Double, lines: [String]) {
        #expect(ReceiptTotalVerifier.correctedTotal(total, ocrLines: lines) == nil)
    }

    @Test("A total stands when two printed amounts could be the one it was misread from")
    func keepsTotalWithTwoOrigins() {
        #expect(ReceiptTotalVerifier.correctedTotal(19000, ocrLines: ["19,00", "1,90"]) == nil)
    }

    @Test(
        "A fraction in a currency without decimals is a misread thousands mark",
        arguments: [
            (61.6, "IDR", 61_600), (61.6, "VND", 61_600), (61.6, nil, nil), (61.6, "EUR", nil),
            (61.6, "KWD", nil), (61, "IDR", nil), (23.5, "IDR", nil), (61.6, "$", nil),
        ] as [(Double, String?, Double?)]
    )
    func thousands(total: Double, currency: String?, expected: Double?) {
        #expect(
            ReceiptTotalVerifier.correctedTotal(
                total,
                currencyCode: currency,
                ocrLines: ["TOTAL", "61,60", "61,600"]
            ) == expected
        )
    }

    @Test(
        "A total that lost its last digit becomes the one amount it begins",
        arguments: [
            (["Card Sales", "7.4.", "GBP 7.49"], 7.49),
            (["Card Sales 7,4,", "7,49"], 7.49),
            (["Total 7.4.", "7.40", "7.49"], nil),
            (["Total 7.4.", "7.42", "7.49"], nil),
            (["Total 7.4.", "17.49"], nil),
            (["Total 7.4."], nil),
            (["Total 7", "7.49"], nil),
            (["应收 7.46", "抹零 0.06", "实收 7.4"], nil),
            (["Sub Total 7.42", "Rounding -0.02", "Total 7.4"], nil),
        ] as [([String], Double?)]
    )
    func lostDecimal(lines: [String], expected: Double?) {
        #expect(ReceiptTotalVerifier.correctedTotal(7.4, ocrLines: lines) == expected)
    }

    @Test(
        "A total that the receipt rounds becomes the amount due",
        arguments: [
            (30.24, ["Total:", "30.24", "Rounding:", "0.01", "Amount Due 30.25"], 30.25),
            (30.27, ["Total 30.27", "Round ing -0.02", "30.25"], 30.25),
            (30.25, ["Total 30.24", "Rounding 0.01", "Amount Due 30.25"], nil),
            (30.24, ["Total 30.24", "Rounding 0.00", "Item 30.25"], nil),
            (30.24, ["Total 30.24", "Item 0.01", "Item 30.25"], nil),
        ] as [(Double, [String], Double?)]
    )
    func roundsTotal(total: Double, lines: [String], expected: Double?) {
        #expect(ReceiptTotalVerifier.correctedTotal(total, ocrLines: lines) == expected)
    }

    @Test(
        "A Korean supply value becomes the amount with tax when all three are printed",
        arguments: [
            (23428, "KRW", ["23,428", "2. 342", "50,540", "25,770"], 25770),
            (4091, "KRW", ["과세물품 4,091", "부가세 409", "합계 4,500"], 4500),
            (10000, "KRW", ["합계 11,000", "할인 -1,000", "결제금액 10,000"], nil),
            (20000, "KRW", ["합계 20,000", "받은금액 22,000", "거스름돈 2,000"], nil),
            (25770, "KRW", ["23,428", "2,342", "25,770"], nil),
            (23428, "KRW", ["23,428", "25,770"], nil),
            (23428, "KRW", ["23,428", "2,342"], nil),
            (23428, "JPY", ["23,428", "2,342", "25,770"], nil),
            (23428, nil, ["23,428", "2,342", "25,770"], nil),
        ] as [(Double, String?, [String], Double?)]
    )
    func addsKoreanTax(total: Double, currency: String?, lines: [String], expected: Double?) {
        #expect(
            ReceiptTotalVerifier.correctedTotal(total, currencyCode: currency, ocrLines: lines)
                == expected
        )
    }

    @Test("Only an item that costs more than the whole receipt is checked")
    func correctsImpossibleItemPrice() {
        let lines = ["2,95", "1,95", "4,90 EUR"]
        #expect(
            ReceiptTotalVerifier.correctedItemPrice(295, total: 4.9, ocrLines: lines) == 2.95
        )
        let thousands = ["33, 00", "23,00", "61,600"]
        #expect(
            ReceiptTotalVerifier.correctedItemPrice(33000, total: 61600, ocrLines: thousands)
                == nil
        )
        #expect(ReceiptTotalVerifier.correctedItemPrice(295, total: nil, ocrLines: lines) == nil)
    }
}
