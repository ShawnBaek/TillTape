import Foundation
import Testing

@testable import TillTape

@Suite("Receipt Extraction Tests")
struct ReceiptExtractionTests {
    @Test("Receipt draft builds a partial receipt from streamed events")
    func receiptDraftBuildsPartialReceiptFromStreamedEvents() throws {
        let events: [ReceiptExtractionEvent] = [
            .init(kind: .total, currencyCode: "THB", totalPrice: 18.9),
            .init(kind: .merchant, title: "Cafe Dee", formattedAddress: "Bangkok"),
            .init(kind: .category, category: "restaurant"),
            .init(kind: .item, itemName: "Iced Coffee", itemPrice: 7.5, itemQuantity: 1),
            .init(kind: .notes, notes: "Cafe Dee receipt"),
            .init(kind: .complete, hasReliableTotal: true),
        ]
        var draft = ReceiptExtractionDraft()
        events.forEach { draft.apply($0) }

        let receipt = try #require(draft.receiptModel())
        #expect(receipt.title == "Cafe Dee")
        #expect(receipt.formattedAddress == "Bangkok")
        #expect(receipt.category == "restaurant")
        #expect(receipt.currencyCode == "THB")
        #expect(receipt.totalPrice == 18.9)
        #expect(receipt.subItems?.first?.name == "Iced Coffee")
        #expect(receipt.notes == "Cafe Dee receipt")
    }

    @Test("Receipt draft rejects a completed stream without a positive total")
    func receiptDraftRejectsCompletedStreamWithoutPositiveTotal() {
        let events: [ReceiptExtractionEvent] = [
            .init(kind: .merchant, title: "Cafe Dee"),
            .init(kind: .complete, hasReliableTotal: false),
        ]
        var draft = ReceiptExtractionDraft()
        events.forEach { draft.apply($0) }

        #expect(draft.hasReliableTotal == false)
        #expect(draft.hasPositiveTotal == false)
        #expect(draft.receiptModel() == nil)
    }

    @Test("Receipt OCR line item extractor pairs separated item columns")
    func receiptOCRLineItemExtractorPairsSeparatedItemColumns() {
        let ocrLines = [
            "Shangri-La Rasa Sentosa, Singapore",
            "Trapizza",
            "101 Siloso Road, Sentosa",
            "Singapore 098970",
            "Date: 2026-03-31",
            "Staff: Service",
            "Account",
            "Check: 08095935",
            "2",
            "HEINEKEN DRAFT 600ML",
            "1",
            "PIZZA QUATTRO STAG",
            "CALAMARI",
            "COKE",
            "Sub-total:",
            "10% Service Charge:",
            "9% GST:",
            "Rounding:",
            "[PAYMENT] : MASTERCARD",
            "Amount :",
            "110.31ł",
            "Total Paid:",
            "Time: 16:06:45",
            "Cover: 3",
            "Table: 76",
            "38.00",
            "28.00",
            "20.00",
            "6.00",
            "92.00",
            "9.20",
            "9.11",
            "110.31",
        ]

        let items = ReceiptOCRLineItemExtractor.extractItems(
            from: ocrLines,
            currencyCode: "SGD"
        )

        #expect(items.count == 4)
        #expect(items[0].name == "HEINEKEN DRAFT 600ML")
        #expect(items[0].quantity == 2)
        #expect(items[0].price == 38.00)
        #expect(items[0].currencyCode == "SGD")
        #expect(items[1].name == "PIZZA QUATTRO STAG")
        #expect(items[1].quantity == 1)
        #expect(items[1].price == 28.00)
        #expect(items[1].currencyCode == "SGD")
        #expect(items[2].name == "CALAMARI")
        #expect(items[2].price == 20.00)
        #expect(items[2].currencyCode == "SGD")
        #expect(items[3].name == "COKE")
        #expect(items[3].price == 6.00)
        #expect(items[3].currencyCode == "SGD")
    }

    @Test("A receipt that does not mark where its items start gives no items from its header")
    func receiptWithoutItemSectionStartGivesNoItems() {
        let ocrLines = [
            "www.example.com", "33 Example West Avenue", "The Example Mall #01-39/40/41",
            "Singapore 000000", "GST Reg No.:000000000X", "Receipt No.:00000000",
            "Table: TK11 Guest: 1", "Date & time: 30-12-26 19:42",
            "1 # (L)Pork Ribs Soup", "1 # (S)Dough Fritters", "1 # Prime Spare Ribs Soup",
            "1 # Plain Rice", "Sub-Total", "9% GST", "TOTAL",
            "11.80", "2.30", "13.30", "1.50", "28.90", "2.48", "29.98",
        ]

        #expect(ReceiptOCRLineItemExtractor.extractItems(from: ocrLines).isEmpty)
    }

    @Test("Receipt item filtering rejects summary rows")
    func receiptItemFilteringRejectsSummaryRows() {
        #expect(
            ReceiptOCRLineItemExtractor.isLikelyItem(
                .init(name: "HEINEKEN DRAFT 600ML", price: 38, quantity: 2)
            )
        )
        #expect(
            !ReceiptOCRLineItemExtractor.isLikelyItem(
                .init(name: "10% Service Charge", price: 9.20, quantity: 1)
            )
        )
        #expect(
            !ReceiptOCRLineItemExtractor.isLikelyItem(
                .init(name: "Table", price: 9.20, quantity: 1)
            )
        )
        #expect(
            !ReceiptOCRLineItemExtractor.isLikelyItem(
                .init(name: "Cover", price: 92.00, quantity: 1)
            )
        )
    }

    @Test("Receipt OCR date time extractor prefers full close timestamp")
    func receiptOCRDateTimeExtractorPrefersFullCloseTimestamp() {
        let ocrLines = [
            "Date: 2026-03-31",
            "Time: 16:06:45",
            "CHECK CLOSED",
            "2026-03-31 16:56:12",
        ]

        #expect(
            ReceiptOCRDateTimeExtractor.extractCreatedAt(from: ocrLines)
                == "2026-03-31T16:56:12"
        )
    }

    @Test("Receipt OCR date time extractor combines date and time")
    func receiptOCRDateTimeExtractorCombinesDateAndTime() {
        let ocrLines = [
            "Date: 2026-03-31",
            "Time: 16:06:45",
            "Total Paid:",
            "110.31",
        ]

        #expect(
            ReceiptOCRDateTimeExtractor.extractCreatedAt(from: ocrLines)
                == "2026-03-31T16:06:45"
        )
    }

    @Test("Receipt draft accepts any positive extracted total")
    func receiptDraftAcceptsAnyPositiveExtractedTotal() {
        var draft = ReceiptExtractionDraft()
        #expect(!draft.hasPositiveTotal)

        draft.totalPrice = 42
        #expect(draft.hasPositiveTotal)

        draft.hasReliableTotal = false
        #expect(draft.hasPositiveTotal)

        draft.totalPrice = 0
        #expect(!draft.hasPositiveTotal)
    }

    @Test("A total and a date that OCR disproves are corrected")
    func corrections() {
        var draft = ReceiptExtractionDraft()
        draft.totalPrice = 1_560_000
        draft.createdAt = "2026-03-31"
        let events = ReceiptAnalyzer.corrections(
            to: draft,
            textLines: ["TOTAL 156,000", "2026-03-31 16:56:12"]
        )
        #expect(events.map(\.kind) == [.total, .date])
        #expect(events.first?.totalPrice == 156_000)
        #expect(events.last?.createdAt == "2026-03-31T16:56:12")
    }

    @Test("Quantities are corrected from the names, the price and the printed row")
    func quantities() {
        var draft = ReceiptExtractionDraft()
        draft.subItems = [
            .init(name: "2 Latte", price: 9000, quantity: 1),
            .init(name: "3 Bagel", price: 6000, quantity: 1),
            .init(name: "SUL LUNG TANG", price: 75000, quantity: 75),
            .init(name: "Scone", price: 8000, quantity: 1),
        ]
        draft.correctQuantities(rows: [
            "2 Latte 9,000", "3 Bagel 6,000", "SUL LUNG TANG 75,000", "Scone 4,000 2 8,000",
        ])
        #expect(draft.subItems.map(\.quantity) == [2, 3, nil, 2])
        #expect(draft.subItems.map(\.name) == ["Latte", "Bagel", "SUL LUNG TANG", "Scone"])
    }

    @Test("OCR prioritizes preferred locale variants")
    func ocrPrioritizesPreferredLocaleVariants() {
        let prioritized =
            ReceiptRecognitionLanguagePrioritizer.prioritize(
                supportedLanguages: [
                    "en-US", "ko-KR", "ja-JP", "zh-Hans", "zh-Hant",
                ],
                preferredLanguages: ["ko-KR", "ja-JP"]
            )

        #expect(Array(prioritized.prefix(2)) == ["ko-KR", "ja-JP"])
    }

    @Test("OCR prioritizes the matching Chinese script")
    func ocrPrioritizesMatchingChineseScript() {
        let supported = ["en-US", "zh-Hans", "zh-Hant"]
        let traditional =
            ReceiptRecognitionLanguagePrioritizer.prioritize(
                supportedLanguages: supported,
                preferredLanguages: ["zh-HK"]
            )
        let simplified =
            ReceiptRecognitionLanguagePrioritizer.prioritize(
                supportedLanguages: supported,
                preferredLanguages: ["zh-CN"]
            )

        #expect(traditional.first == "zh-Hant")
        #expect(simplified.first == "zh-Hans")
    }

    @Test("OCR language prioritization preserves every supported language")
    func ocrLanguagePrioritizationPreservesSupportedLanguages() {
        let supported = [
            "en-US", "ko-KR", "ja-JP", "zh-Hans", "zh-Hant", "fr-FR",
        ]
        let prioritized =
            ReceiptRecognitionLanguagePrioritizer.prioritize(
                supportedLanguages: supported,
                preferredLanguages: ["ja-JP", "ko-KR"]
            )

        #expect(prioritized.count == supported.count)
        #expect(Set(prioritized) == Set(supported))
    }

    @Test("Receipt locale instruction uses the supported Apple phrase")
    func receiptLocaleInstructionUsesSupportedPhrase() {
        #expect(
            ReceiptLanguageDetector.localeInstruction(for: "ko-KR")
                == "The person's locale is ko-KR."
        )
    }

    @Test(
        "Receipt language detector recognizes supported Asian receipt labels",
        arguments: [
            ("합계 20000원", "ko"),
            ("合計 2000円", "ja"),
            ("总计 200元", "zh-Hans"),
            ("總計 200元", "zh-Hant"),
            ("Tổng cộng 200000", "vi"),
        ]
    )
    func receiptLanguageDetectorRecognizesSupportedLabels(
        text: String,
        expectedLanguage: String
    ) {
        #expect(
            ReceiptLanguageDetector.dominantLanguageIdentifier(
                from: [text]
            ) == expectedLanguage
        )
    }

    @Test("Receipt OCR quality scorer rewards receipt with final total")
    func receiptOCRQualityScorerRewardsReceiptWithFinalTotal() {
        let goodScore = ReceiptOCRQualityScorer.score(
            [
                .init(text: "Trapizza", confidence: 0.93),
                .init(text: "Subtotal 92.00", confidence: 0.91),
                .init(text: "GST 9.11", confidence: 0.88),
                .init(text: "Total Paid", confidence: 0.95),
                .init(text: "110.31", confidence: 0.96),
            ]
        )
        let poorScore = ReceiptOCRQualityScorer.score(
            [
                .init(text: "T", confidence: 0.2),
                .init(text: "xq", confidence: 0.15),
            ]
        )

        #expect(goodScore > poorScore)
        #expect(goodScore.hasFinalTotalCandidate)
        #expect(!goodScore.shouldRetryWithRotations)
        #expect(poorScore.shouldRetryWithRotations)
    }
}
