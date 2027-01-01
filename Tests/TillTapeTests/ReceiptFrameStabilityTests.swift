import CoreGraphics
import Testing

@testable import TillTape

@Suite("Receipt frame stability")
struct ReceiptFrameStabilityTests {
    private func line(_ text: String, x: CGFloat, y: CGFloat) -> ReceiptOCRTextLine {
        ReceiptOCRTextLine(
            text: text,
            confidence: 0.9,
            boundingBox: CGRect(x: x, y: y, width: 0.2, height: 0.03)
        )
    }

    private func receipt(total: String = "12.50", offset: CGFloat = 0) -> [ReceiptOCRTextLine] {
        [
            line("Coffee Shop", x: 0.12 + offset, y: 0.75),
            line("Latte", x: 0.12 + offset, y: 0.60),
            line("7.50", x: 0.68 + offset, y: 0.60),
            line("Total", x: 0.12 + offset, y: 0.45),
            line(total, x: 0.68 + offset, y: 0.45),
        ]
    }

    /// The receipt with its total row reading as the label alone, as on a creased receipt.
    private func receiptWithoutAmount() -> [ReceiptOCRTextLine] {
        Array(receipt().dropLast())
    }

    @Test("Completes after matching frames over the dwell time")
    func completesStableReceipt() {
        var stability = ReceiptFrameStability()
        let isStable1 = stability.observe(receipt(), at: 0)
        #expect(!isStable1)
        let isStable2 = stability.observe(receipt(offset: 0.01), at: 0.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(receipt(offset: 0.02), at: 0.6)
        #expect(isStable3)
        #expect(stability.totalFrameTime == 0.6)
    }

    @Test("Completes when a creased receipt gives up its total in one frame only")
    func completesWhenTotalReadsOnce() {
        var stability = ReceiptFrameStability()
        let isStable1 = stability.observe(receiptWithoutAmount(), at: 0)
        #expect(!isStable1)
        let isStable2 = stability.observe(receipt(), at: 0.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(receiptWithoutAmount(), at: 0.6)
        #expect(isStable3)
        #expect(stability.totalFrameTime == 0.3)
    }

    @Test("Never completes while the total row reads as the label alone")
    func requiresTotalReading() {
        var stability = ReceiptFrameStability()
        for time in [0.0, 0.3, 0.6, 0.9] {
            let isStable = stability.observe(receiptWithoutAmount(), at: time)
            #expect(!isStable)
        }
        #expect(stability.totalFrameTime == nil)
    }

    @Test("A total that lost its decimal point is the same total")
    func matchesTotalWithoutDecimalPoint() {
        var stability = ReceiptFrameStability()
        let isStable1 = stability.observe(receipt(total: "$12 50"), at: 0)
        #expect(!isStable1)
        let isStable2 = stability.observe(receipt(total: "$12.50"), at: 0.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(receipt(total: "$12 50"), at: 0.6)
        #expect(isStable3)
    }

    @Test("Skips a frame that can't be judged and keeps the frames before it")
    func skipsUnreadableFrame() {
        var stability = ReceiptFrameStability()
        let isStable1 = stability.observe(receipt(), at: 0)
        #expect(!isStable1)
        let isStable2 = stability.observe([], at: 0.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(receipt(), at: 0.6)
        #expect(isStable3)
    }

    @Test("Completes a long receipt whose other rows run past the frame")
    func completesLongReceipt() {
        let long = receipt() + [line("Thank you", x: 0.12, y: 0.98)]
        var stability = ReceiptFrameStability()
        let isStable1 = stability.observe(long, at: 0)
        #expect(!isStable1)
        let isStable2 = stability.observe(long, at: 0.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(long, at: 0.6)
        #expect(isStable3)
    }

    @Test("Savings are not the total, however the label reads")
    func rejectsTotalSaving() {
        for label in ["Total Saving", "Total Savings", "Total Savig"] {
            var savings = receipt(total: "3.30")
            savings[3] = line(label, x: 0.12, y: 0.45)
            var stability = ReceiptFrameStability()
            for time in [0.0, 0.3, 0.6] {
                let isStable = stability.observe(savings, at: time)
                #expect(!isStable)
            }
        }
    }

    @Test("Completes on a receipt held at an angle")
    func completesTiltedReceipt() {
        func tilted(_ text: String, x: CGFloat, y: CGFloat) -> ReceiptOCRTextLine {
            let top = y + 0.12 * x
            let rise: CGFloat = 0.024
            return ReceiptOCRTextLine(
                text: text,
                confidence: 0.9,
                boundingBox: CGRect(x: x, y: top, width: 0.2, height: 0.03 + rise),
                corners: ReceiptQuadrilateral(
                    topLeft: CGPoint(x: x, y: top + 0.03),
                    topRight: CGPoint(x: x + 0.2, y: top + 0.03 + rise),
                    bottomRight: CGPoint(x: x + 0.2, y: top + rise),
                    bottomLeft: CGPoint(x: x, y: top)
                )
            )
        }
        let receipt = [
            tilted("Coffee Shop", x: 0.12, y: 0.70),
            tilted("Latte", x: 0.12, y: 0.55),
            tilted("7.50", x: 0.68, y: 0.55),
            tilted("Total", x: 0.12, y: 0.40),
            tilted("12.50", x: 0.68, y: 0.40),
        ]
        var stability = ReceiptFrameStability()
        let isStable1 = stability.observe(receipt, at: 0)
        #expect(!isStable1)
        let isStable2 = stability.observe(receipt, at: 0.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(receipt, at: 0.6)
        #expect(isStable3)
    }

    @Test("Rejects subtotal and resets when the total changes")
    func rejectsSubtotalAndChangedTotal() {
        var stability = ReceiptFrameStability()
        var partial = receipt()
        partial[3] = line("Subtotal", x: 0.12, y: 0.45)
        for time in [0.0, 0.3, 0.6] {
            let isStable1 = stability.observe(partial, at: time)
            #expect(!isStable1)
        }
        let isStable2 = stability.observe(receipt(), at: 0.1)
        #expect(!isStable2)
        let isStable3 = stability.observe(receipt(total: "13.50"), at: 0.4)
        #expect(!isStable3)
        let isStable4 = stability.observe(receipt(total: "13.50"), at: 0.7)
        #expect(!isStable4)
    }

    @Test("Recognizes a Korean final total and rejects clipped text")
    func supportsKoreanAndClipping() {
        var stability = ReceiptFrameStability()
        var korean = receipt(total: "12,500")
        korean[3] = line("합계", x: 0.12, y: 0.45)
        let isStable1 = stability.observe(korean, at: 0)
        #expect(!isStable1)
        let isStable2 = stability.observe(korean, at: 0.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(korean, at: 0.6)
        #expect(isStable3)

        var clipped = receipt()
        clipped[3] = korean[3]
        clipped[4] = line("12,500", x: 0.8, y: 0.45)
        let isStable4 = stability.observe(clipped, at: 0.9)
        #expect(!isStable4)
    }

    @Test("A long interruption or movement starts again")
    func requiresFreshMatchingEvidence() {
        var stability = ReceiptFrameStability()
        let isStable1 = stability.observe(receipt(), at: 35)
        #expect(!isStable1)
        let isStable2 = stability.observe(receipt(), at: 35.3)
        #expect(!isStable2)
        let isStable3 = stability.observe(receipt(), at: 40)
        #expect(!isStable3)
        let isStable4 = stability.observe(receipt(offset: 0.07), at: 40.3)
        #expect(!isStable4)
        let isStable5 = stability.observe(receipt(offset: 0.07), at: 40.6)
        #expect(!isStable5)
        let isStable6 = stability.observe(receipt(offset: 0.07), at: 40.9)
        #expect(isStable6)
    }
}
