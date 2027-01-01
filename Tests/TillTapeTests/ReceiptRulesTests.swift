import Foundation
import ImageIO
import SwiftUI
import Testing

@testable import TillTape
@testable import TillTapeUI

@Suite("Receipt Rules Tests")
struct ReceiptRulesTests {
    @Test("Every bundled rule is complete and refers to known data")
    func bundledRules() throws {
        let rules = ReceiptRules.shared
        let languages = Set(rules.languages.map(\.language))
        #expect(languages.count == rules.languages.count)
        for language in rules.languages {
            #expect(!language.totalLabels.isEmpty, "\(language.language)")
            #expect(language.currency.map(Locale.commonISOCurrencyCodes.contains) ?? true)
        }
        #expect(Set(rules.countries.map(\.country)).count == rules.countries.count)
        for country in rules.countries {
            #expect(Locale.Region.isoRegions.contains(Locale.Region(country.country)))
            #expect(Locale.commonISOCurrencyCodes.contains(country.currency))
            #expect(languages.isSuperset(of: country.languages), "\(country.country)")
            for clue in country.addressClues ?? [] {
                #expect(throws: Never.self, "\(country.country)") {
                    try NSRegularExpression(pattern: clue)
                }
            }
        }
    }

    @Test("The model is told the total labels of the languages the receipt prints")
    func guidanceForPrintedLanguages() {
        let guidance = ReceiptRules.shared.totalGuidance(for: ["아메리카노 4,500", "합 계 4,500"])
        #expect(guidance.contains("- Korean: 합계, 총액, 결제금액, 승인금액, 최종금액"))
        #expect(guidance.contains("소계"))
        #expect(!guidance.contains("- Thai: "))
    }

    @Test("A receipt without a known label gets the labels of every language")
    func guidanceWithoutPrintedLabel() {
        let guidance = ReceiptRules.shared.totalGuidance(for: ["COFFEE 4.50"])
        for language in ReceiptRules.shared.languages {
            #expect(guidance.contains("- \(language.name): "))
        }
    }

    @Test("A language without subtotal labels still gets examples of them")
    func guidanceWithoutSubtotalLabels() {
        let guidance = ReceiptRules.shared.totalGuidance(for: ["Totalt 45,00"])
        #expect(!guidance.contains("- English: "))
        #expect(guidance.contains("sub-total"))
    }

    @Test(
        "An amount payable is a total",
        arguments: ["Amount Payable 6.35", "TOTAL PAYABLE: 6.35", "Total Amt Payable : 6.35"]
    )
    func payableLabel(row: String) {
        #expect(ReceiptRules.shared.printsTotalLabel(row))
        #expect(ReceiptRules.shared.totalGuidance(for: [row]).contains("amount payable"))
        #expect(
            !ReceiptOCRLineItemExtractor.isLikelyItem(.init(name: row, price: 6.35, quantity: 1))
        )
    }

    @Test("An answer may be long enough for a receipt with many items")
    func responseLimit() {
        #expect(ReceiptPrompts.maximumResponseTokens(rowCount: 0) == 1000)
        #expect(ReceiptPrompts.maximumResponseTokens(rowCount: 20) == 1400)
    }

    @Test(
        "Food names that contain a summary word stay items",
        arguments: [
            "VEGETABLE SOUP", "CASHEW CHICKEN", "Flagstaff IPA",
        ]
    )
    func keepsItems(name: String) {
        #expect(ReceiptOCRLineItemExtractor.isLikelyItem(.init(name: name, price: 9, quantity: 1)))
    }

    @Test(
        "Summary rows are rejected in every language",
        arguments: [
            "합 계", "부가세", "小計", "Zwischensumme", "GRANDTOTAL (SGD)", "Tổng cộng",
            "Table: 76", "Sub-total:", "9% GST", "CASH", "Taxes", "Cashier: Anna", "CASHIER 03",
            "TOTALE COMPLESSIVO", "SUBTOTALE", "SUBTOTAAL", "TOTALT", "Totalbetrag", "TotalAmount",
            "NETTOTAL", "TableNo 12", "VISACARD", "Cashback", "Taxe", "Taxable",
        ]
    )
    func rejectsSummaries(name: String) {
        #expect(!ReceiptOCRLineItemExtractor.isLikelyItem(.init(name: name, price: 9, quantity: 1)))
    }

    @Test(
        "Amounts are recognized with and without decimals",
        arguments: [
            ("12,000", true), ("₩500", true), ("20000원", true), ("1.234,56", true), ("32.08", true),
            ("2026.03.31", false), ("02.123.4567", false), ("Table 12", false),
        ]
    )
    func amounts(text: String, expected: Bool) {
        #expect(ReceiptOCRQualityScorer.containsAmount(text) == expected)
    }

    @Test("A Korean receipt is read once, without trying rotations")
    func koreanNeedsNoRetry() async throws {
        let result = try await ReceiptOCRReader().requestBestOCR(ReceiptDrawing.korean())
        #expect(!result.score.shouldRetryWithRotations, "\(result.recognizedText)")
        #expect(result.rotationDegrees == 0)
    }

    @Test("A turned photo is made upright and keeps its lines apart", arguments: [90, 180, 270])
    func turnedPhoto(degrees: Int) async throws {
        // The turn that undoes `degrees` of clockwise correction.
        let turns: [Int: CGImagePropertyOrientation] = [90: .left, 180: .down, 270: .right]
        let turn = try #require(turns[degrees])
        let photo = try ReceiptOCRReader.redraw(ReceiptDrawing.english(), orientation: turn)
        let result = try await ReceiptOCRReader().requestBestOCR(photo)

        #expect(result.rotationDegrees == degrees)
        #expect(result.selectableLines.count == 5)
        let total = try #require(result.selectableLines.first { $0.text.contains("32.08") })
        #expect(!total.text.contains("CAFE"))
        // On the upright receipt the total is centered at about (0.29, 0.65).
        switch degrees {
        case 90: #expect(total.center.x > 0.5 && total.center.y > 0.5)
        case 180: #expect(total.center.x > 0.5 && total.center.y < 0.5)
        default: #expect(total.center.x < 0.5 && total.center.y < 0.5)
        }
    }

    @Test("An EXIF orientation is applied before reading")
    func exifOrientation() async throws {
        let sideways = try ReceiptOCRReader.redraw(ReceiptDrawing.english(), orientation: .left)
        let result = try await ReceiptOCRReader().requestBestOCR(sideways, orientation: .right)
        #expect(result.rotationDegrees == 0)
        #expect(result.recognizedText.contains { $0.contains("32.08") })
    }

    @Test("The line selector renders with the default and a custom highlight")
    @MainActor
    func selectorRenders() async throws {
        let image = ReceiptDrawing.english()
        let lines = try await ReceiptOCRReader().requestBestOCR(image).selectableLines
        var selection = ReceiptLineSelection()
        let photo = Image(decorative: image, scale: 1)
        func render(_ view: some View) -> Data? {
            ImageRenderer(content: view.frame(width: 400, height: 300)).cgImage?
                .dataProvider?
                .data as Data?
        }
        let plain = render(
            ReceiptLineSelector(photo: photo, lines: lines, selection: .constant(selection))
        )
        selection.toggle(0)
        let selected = render(
            ReceiptLineSelector(photo: photo, lines: lines, selection: .constant(selection))
        )
        let custom = render(
            ReceiptLineSelector(photo: photo, lines: lines, selection: .constant(selection)) {
                $0.path.fill($0.isSelected ? .red : .clear)
            }
        )
        #expect(plain != nil)
        #expect(plain != selected)
        #expect(selected != custom)
    }
}

@Suite("On-device model", .enabled(if: ReceiptRecognitionAvailability.current == .available))
struct ReceiptAnalyzerTests {
    @Test("Reads the total of a made-up receipt", arguments: ["en", "ko"])
    func readsTotal(language: String) async throws {
        let isKorean = language == "ko"
        let image = isKorean ? ReceiptDrawing.korean() : ReceiptDrawing.english()
        var receipt: ReceiptModel?
        for try await update in ReceiptAnalyzer().streamReceipt(from: image) {
            receipt = update.receiptModel
        }
        #expect(receipt?.totalPrice == (isKorean ? 12000 : 32.08))
    }
}
