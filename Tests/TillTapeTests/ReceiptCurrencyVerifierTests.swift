import Testing

@testable import TillTape

@Suite("Receipt currency check against printed text")
struct ReceiptCurrencyVerifierTests {
    @Test(
        "A printed code or symbol keeps the currency",
        arguments: [
            ("MYR", ["TOTAL RM 12.50"]),
            ("MYR", ["TOTAL RM12.50"]),
            ("MYR", ["Amount (MYR)"]),
            ("MYR", ["Total (RM) : 436.20"]),
            ("MYR", ["Qty RM Tax", "TOTAL 12.50"]),
            ("IDR", ["TOTAL Rp 60.000"]),
            ("IDR", ["total rp60.000"]),
            ("KRW", ["합계 ₩12,000"]),
            ("KRW", ["합계 12,000원"]),
            ("JPY", ["合計 ￥1,230"]),
            ("INR", ["TOTAL Rs.250"]),
            ("CHF", ["TOTAL Fr. 12.50"]),
            ("USD", ["TOTAL $8.90"]),
            ("SGD", ["TOTAL $8.90"]),
            ("HKD", ["TOTAL $120.00"]),
            ("IDR", ["TOTAL RP. 60.000"]),
            ("EUR", ["SUMME 12,50 €"]),
            ("SEK", ["ATT BETALA 125 kr"]),
        ]
    )
    func keepsPrintedCurrency(code: String, lines: [String]) {
        #expect(ReceiptCurrencyVerifier.isPrinted(code, ocrLines: lines))
    }

    @Test(
        "A currency the receipt does not print is dropped",
        arguments: [
            ("USD", ["TOTAL 60.000", "CASH 100.000"]),
            ("MYR", ["NORMAL 12.50", "FIRM 3"]),
            ("MYR", ["Rm", "FORM 12.50"]),
            ("ZAR", ["R", "TOTAL 12.50"]),
            ("IDR", ["GRAB 12.000"]),
            ("KRW", ["합계 12,000", "직원 김", "회원 할인"]),
            ("EUR", ["TOTAL $8.90"]),
            ("US", ["TOTAL US 8.90"]),
            ("", ["TOTAL 8.90"]),
        ]
    )
    func dropsUnprintedCurrency(code: String, lines: [String]) {
        #expect(!ReceiptCurrencyVerifier.isPrinted(code, ocrLines: lines))
    }

    @Test(
        "A symbol several currencies use is shared evidence",
        arguments: [
            ("USD", ["TOTAL $8.90"]),
            ("SGD", ["TOTAL $8.90"]),
            ("HKD", ["TOTAL $120.00"]),
            ("SGD", ["TOTAL US$8.90"]),
            ("SEK", ["ATT BETALA 125 kr"]),
            ("NOK", ["ATT BETALA 125 kr"]),
            ("INR", ["TOTAL Rs.250"]),
        ]
    )
    func sharedSymbolIsNotDecisive(code: String, lines: [String]) {
        #expect(ReceiptCurrencyVerifier.evidence(for: code, ocrLines: lines) == .sharedSymbol)
    }

    @Test(
        "A code or a symbol of one currency is unambiguous evidence",
        arguments: [
            ("USD", ["TOTAL US$8.90"]),
            ("USD", ["TOTAL $8.90", "Amount in USD"]),
            ("SGD", ["GST 9%", "TOTAL SGD 8.90"]),
            ("HKD", ["TOTAL HK$120.00"]),
            ("MYR", ["TOTAL RM 12.50"]),
            ("IDR", ["TOTAL Rp 60.000"]),
            ("EUR", ["SUMME 12,50 €"]),
            ("KRW", ["합계 12,000원"]),
        ]
    )
    func ownCodeOrSymbolIsDecisive(code: String, lines: [String]) {
        #expect(ReceiptCurrencyVerifier.evidence(for: code, ocrLines: lines) == .unambiguous)
    }

    @Test("A currency the receipt does not print has no evidence")
    func unprintedCurrencyHasNoEvidence() {
        #expect(
            ReceiptCurrencyVerifier.evidence(for: "EUR", ocrLines: ["TOTAL $8.90"]) == .notPrinted
        )
    }
}
