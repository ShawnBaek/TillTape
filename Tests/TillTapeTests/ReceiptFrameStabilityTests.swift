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

    /// The receipt with another row that names the total below it.
    private func receipt(
        total: String? = "12.50",
        offset: CGFloat = 0,
        followedBy text: String,
        amount: String? = nil
    ) -> [ReceiptOCRTextLine] {
        var lines = receipt(total: total ?? "", offset: offset)
        if total == nil { lines.removeLast() }
        lines.append(line(text, x: 0.12 + offset, y: 0.33))
        if let amount { lines.append(line(amount, x: 0.68 + offset, y: 0.33)) }
        return lines
    }

    /// Observes one frame every 0.3 seconds and returns the index of the one that completes.
    private func completingFrame(
        _ frames: [[ReceiptOCRTextLine]],
        stability: inout ReceiptFrameStability
    ) -> Int? {
        for (index, frame) in frames.enumerated()
        where stability.observe(frame, at: Double(index) * 0.3) {
            return index
        }
        return nil
    }

    @Test(
        "A sentence that names the total is not the total row",
        arguments: [
            "CARDHOLDER WILL PAY THE TOTAL AS SHOWN", "Total shown is correct", "SIGN FOR TOTAL",
            "Please check your total before leaving", "위 합계 금액을 확인하였습니다",
            "上記合計金額を支払います",
        ]
    )
    func completesAboveStatement(statement: String) {
        let read = receipt(followedBy: statement)
        let faint = receipt(total: nil, followedBy: statement)
        var stability = ReceiptFrameStability()
        #expect(completingFrame(Array(repeating: read, count: 6), stability: &stability) == 4)
        #expect(stability.totalFrameTime == 1.2)

        stability = ReceiptFrameStability()
        let frames = [faint, read, faint, faint, faint]
        #expect(completingFrame(frames, stability: &stability) == 4)
        #expect(stability.totalFrameTime == 0.3)

        stability = ReceiptFrameStability()
        let unread = Array(repeating: faint, count: 8)
        #expect(completingFrame(unread, stability: &stability) == nil)
    }

    @Test("A frame that reads only the sentence keeps the frames before it")
    func keepsCountWhenOnlyStatementReads() {
        let statement = "CARDHOLDER WILL PAY THE TOTAL AS SHOWN"
        let read = receipt(followedBy: statement)
        var sentenceOnly = receipt(total: nil, followedBy: statement)
        sentenceOnly[3] = line("T0t", x: 0.12, y: 0.45)
        var stability = ReceiptFrameStability()
        let frames = [read] + Array(repeating: sentenceOnly, count: 4)
        #expect(completingFrame(frames, stability: &stability) == 4)
        #expect(stability.totalFrameTime == 0)
    }

    @Test("A faint final total below another total reads in one frame out of four")
    func prefersFaintFinalTotal() {
        let faint = receipt(total: "12.52", followedBy: "Total due")
        let read = receipt(total: "12.52", followedBy: "Total due", amount: "12.50")
        var stability = ReceiptFrameStability()
        let frames = [faint, faint, faint, read, faint, faint]
        #expect(completingFrame(frames, stability: &stability) == 5)
        #expect(stability.totalFrameTime == 3 * 0.3)
    }

    /// A receipt whose rows are closer together than a hand-held camera moves.
    private func denseReceipt(total: String?, offset: CGFloat = 0) -> [ReceiptOCRTextLine] {
        var lines = [
            line("Coffee Shop", x: 0.12, y: 0.555 + offset),
            line("Latte", x: 0.12, y: 0.52 + offset),
            line("7.50", x: 0.68, y: 0.52 + offset),
            line("Total", x: 0.12, y: 0.45 + offset),
            line("SIGN FOR TOTAL", x: 0.12, y: 0.415 + offset),
        ]
        if let total { lines.append(line(total, x: 0.68, y: 0.45 + offset)) }
        return lines
    }

    @Test("A changed total starts again when close rows move", arguments: [0.02, 0.03, -0.03])
    func restartsOnChangedTotalOfDenseReceipt(shift: CGFloat) {
        let misread = denseReceipt(total: "12.60")
        let moved = denseReceipt(total: "12.50", offset: shift)
        var stability = ReceiptFrameStability()
        let frames = [misread] + Array(repeating: moved, count: 6)
        #expect(completingFrame(frames, stability: &stability) == 5)
        #expect(stability.totalFrameTime == 5 * 0.3)
    }

    @Test(
        "A changed total starts again when the camera moves closer or away",
        arguments: [0.94, 0.97, 1.03],
        [nil, "SIGN FOR TOTAL"]
    )
    func restartsOnChangedTotalWhenDistanceChanges(scale: CGFloat, statement: String?) {
        func receipt(total: String, scale: CGFloat) -> [ReceiptOCRTextLine] {
            var texts: [(String, CGFloat, CGFloat)] = [
                ("Coffee Shop", 0.12, 0.85), ("Main Street", 0.12, 0.8), ("Latte", 0.12, 0.7),
                ("7.50", 0.68, 0.7), ("Total", 0.12, 0.2), (total, 0.68, 0.2),
            ]
            if let statement { texts.append((statement, 0.12, 0.165)) }
            return texts.map { text, x, y in
                line(text, x: 0.5 + (x - 0.5) * scale, y: 0.5 + (y - 0.5) * scale)
            }
        }
        let frames =
            [receipt(total: "12.60", scale: 1)]
            + Array(repeating: receipt(total: "12.50", scale: scale), count: 6)
        var stability = ReceiptFrameStability()
        let completing = completingFrame(frames, stability: &stability)
        #expect(completing == (statement == nil ? 3 : 5))
        #expect(stability.totalFrameTime == completing.map { Double($0) * 0.3 })
    }

    @Test("Close rows that keep moving start again", arguments: [0.05, 0.06, 0.07])
    func restartsWhenDenseReceiptMoves(shift: CGFloat) {
        let moving = (0..<7).map { denseReceipt(total: "12.50", offset: CGFloat($0) * shift - 0.2) }
        let shaking = (0..<8)
            .map { denseReceipt(total: "12.50", offset: $0.isMultiple(of: 2) ? 0 : shift) }
        for frames in [moving, shaking] {
            var stability = ReceiptFrameStability()
            #expect(completingFrame(frames, stability: &stability) == nil)
        }
    }

    @Test("A receipt that drifts slowly completes though its total rarely reads")
    func followsDriftingReceipt() {
        let frames = (0..<8)
            .map {
                denseReceipt(
                    total: $0.isMultiple(of: 3) ? "12.50" : nil,
                    offset: CGFloat($0) * 0.016
                )
            }
        var stability = ReceiptFrameStability()
        #expect(completingFrame(frames, stability: &stability) == 4)
    }

    @Test("An amount cut off by the frame makes the one above it no final total")
    func rejectsTotalAboveClippedAmount() {
        let unread = receipt(total: "12.52", followedBy: "Total due")
        for amount in ["12.5", "12.50"] {
            let cut = unread + [line(amount, x: 0.8, y: 0.33)]
            for frames in [
                Array(repeating: cut, count: 8),
                [unread, cut, cut, cut, cut, unread, cut, cut],
            ] {
                var stability = ReceiptFrameStability()
                #expect(completingFrame(frames, stability: &stability) == nil)
            }
        }
    }

    @Test("Waits longer for a final total whose label is cut off or missing in some frames")
    func waitsForFinalTotalSeenOnce() {
        let upper = receipt(total: "12.52")
        let clipped = upper + [line("Total due", x: 0.12, y: 0.01)]
        var stability = ReceiptFrameStability()
        #expect(completingFrame(Array(repeating: clipped, count: 6), stability: &stability) == 4)

        let seen = receipt(total: "12.52", followedBy: "Total due")
        stability = ReceiptFrameStability()
        #expect(completingFrame([seen, seen, upper, upper, upper], stability: &stability) == 4)
    }

    @Test("Waits longer for a final total seen before any amount was read")
    func waitsForFinalTotalSeenBeforeAmounts() {
        let unread = receipt(total: nil, followedBy: "Total due")
        let upper = receipt(total: "12.52")
        let read = receipt(total: "12.52", followedBy: "Total due", amount: "12.50")
        var stability = ReceiptFrameStability()
        let frames = [unread, unread, upper, read, read, read]
        #expect(completingFrame(frames, stability: &stability) == 5)
        #expect(stability.totalFrameTime == 5 * 0.3)
    }

    @Test("A final total that was read stays the total when its row is missed")
    func keepsFinalTotalWhenRowIsMissed() {
        let read = receipt(total: "12.52", followedBy: "Total due", amount: "12.50")
        let missed = receipt(total: "12.52")
        var stability = ReceiptFrameStability()
        #expect(completingFrame([read, missed, missed], stability: &stability) == 2)
        #expect(stability.totalFrameTime == 0)
    }

    @Test("A receipt that moves starts again, also above a sentence")
    func restartsWhenStatementMoves() {
        let statement = "CARDHOLDER WILL PAY THE TOTAL AS SHOWN"
        let frames = (0..<8)
            .map { receipt(offset: $0.isMultiple(of: 2) ? 0 : 0.07, followedBy: statement) }
        var stability = ReceiptFrameStability()
        #expect(completingFrame(frames, stability: &stability) == nil)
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
