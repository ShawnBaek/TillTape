import CoreGraphics
import Foundation

/// Decides when the live camera has read a receipt well enough to hand it to analysis.
///
/// The scanner moves on once the receipt's total row has stayed in one place for at least 0.55
/// seconds and its amount has been read, with no frame reading a different amount. It doesn't
/// wait for every row to read alike: a creased or faint receipt reads a little differently in
/// each frame, and often gives up its total in one frame out of four. The analysis that
/// follows reads the captured frame again and checks the total itself.
///
/// The dwell time avoids completing while the camera is still moving across a receipt. A
/// frame that can't be judged, such as a blurred one, is skipped and doesn't discard the
/// frames before it.
public struct ReceiptFrameStability: Sendable {
    private var previous: Frame?
    private var frameCount = 0
    private var firstTime: TimeInterval?
    /// The digits of the total the frames agree on.
    private var totalDigits: String?

    public init() {}

    /// Whether the total row is in view, so a coming frame can complete the receipt.
    public var isAboutToComplete: Bool { previous != nil }

    /// When the latest frame that read the total was recorded. That frame is the one to
    /// capture: the frame that completes the receipt may not show the total as clearly.
    public private(set) var totalFrameTime: TimeInterval?

    /// Records a camera frame and returns whether the receipt has been read alike for long
    /// enough to capture.
    ///
    /// A frame that moved, or that reads a different total, is a different reading: the count
    /// starts again from that frame.
    ///
    /// Row grouping takes O(n² log n) time and O(n²) space for n observations.
    public mutating func observe(
        _ lines: [ReceiptOCRTextLine],
        at time: TimeInterval
    ) -> Bool {
        if let previous, time <= previous.time || time - previous.time > Self.longestGap {
            reset()
        }
        guard let frame = Frame(lines: lines, time: time) else { return false }
        if let previous, !previous.isSteady(with: frame) {
            reset()
        }
        if let digits = frame.totalDigits {
            if let totalDigits, totalDigits != digits { reset() }
            totalDigits = digits
            totalFrameTime = time
        }
        frameCount += 1
        firstTime = firstTime ?? time
        previous = frame
        return isStable
    }

    /// The longest time between two frames that still count as one steady look at a receipt.
    private static let longestGap: TimeInterval = 2

    private var isStable: Bool {
        guard let previous, let firstTime, totalDigits != nil else { return false }
        return frameCount >= 2 && previous.time - firstTime >= 0.55
    }

    private mutating func reset() {
        previous = nil
        frameCount = 0
        firstTime = nil
        totalDigits = nil
        totalFrameTime = nil
    }

    private struct Frame: Sendable {
        /// The digits of the amount that ends the total row, or `nil` when the row has none.
        let totalDigits: String?
        let centerX: Double
        let centerY: Double
        let time: TimeInterval

        /// Reads the total row of a frame, or fails when the frame shows none it can judge.
        ///
        /// Only the total row has to be whole: a long receipt always runs past the frame. The
        /// label marks the row's place, because the row's own center would jump whenever the
        /// amount joins or leaves it.
        init?(lines: [ReceiptOCRTextLine], time: TimeInterval) {
            let score = ReceiptOCRQualityScorer.score(lines)
            guard score.lineCount >= 4, score.averageConfidence >= 0.55 else { return nil }
            guard lines.allSatisfy({ $0.boundingBox != nil }) else { return nil }
            let pieces = lines.enumerated()
                .compactMap { index, line in
                    ReceiptSelectableLine(id: index, line: line)
                }
            guard pieces.count == lines.count else { return nil }
            let rows = ReceiptSelectableLine.rows(from: pieces)
            guard let totalRow = rows.last(where: { Self.isFinalTotalRow($0.text) }) else {
                return nil
            }
            let boxes = totalRow.textLineIDs.compactMap { lines[$0].boundingBox }
            guard !boxes.isEmpty, !boxes.contains(where: Self.isClipped) else { return nil }
            let row = totalRow.text
            totalDigits = Self.trailingAmountDigits(in: row)
            let label =
                totalRow.textLineIDs.lazy
                .map { lines[$0] }
                .first { Self.isFinalTotalRow($0.text) }?
                .boundingBox ?? boxes[0]
            centerX = Double(label.midX)
            centerY = Double(label.midY)
            self.time = time
        }

        /// Whether the total row is in the same place as in `other`.
        func isSteady(with other: Self) -> Bool {
            abs(centerX - other.centerX) <= 0.045 && abs(centerY - other.centerY) <= 0.045
        }

        /// The digits of the amount that ends `row`, or `nil` when it doesn't end in one.
        ///
        /// Faint print often loses its decimal point, so "12 50" counts as the same amount as
        /// "12.50". The digits only tell two readings apart: nothing uses them as a number.
        ///
        /// A broken reading is no reading: "12.5" has lost a digit, and so has the "5" of
        /// "12 5".
        private static func trailingAmountDigits(in row: String) -> String? {
            let numbers = row.matches(of: /\d+(?:[.,]\d+)*/)
            guard let last = numbers.last else { return nil }
            let groups = last.output.split(whereSeparator: { $0 == "." || $0 == "," })
            if groups.count > 1, let fraction = groups.last, fraction.count < 2 { return nil }
            var digits = String(last.output).filter(\.isNumber)
            if groups.count == 1, digits.count <= 2, numbers.count >= 2 {
                let whole = numbers[numbers.count - 2]
                if row[whole.range.upperBound..<last.range.lowerBound] == " ",
                    whole.output.allSatisfy(\.isNumber)
                {
                    guard digits.count == 2 else { return nil }
                    digits = String(whole.output) + digits
                }
            }
            return digits.contains(where: { $0 != "0" }) ? digits : nil
        }

        private static func isFinalTotalRow(_ row: String) -> Bool {
            let value = normalized(row)
            let excludedLabels = [
                "totalqty", "totalquantity", "totaldiscount", "totalsav", "totalvat", "vattotal",
                "totalgst", "gsttotal", "소합계", "수량합계", "totalitems", "totaltax", "taxtotal",
            ]
            return ReceiptRules.shared.printsTotalLabel(row)
                && !excludedLabels.contains(where: value.contains)
        }

        private static func normalized(_ text: String) -> String {
            text.lowercased().filter { $0.isLetter || $0.isNumber }
        }

        private static func isClipped(_ box: CGRect) -> Bool {
            box.minX <= 0.015 || box.maxX >= 0.985 || box.minY <= 0.015 || box.maxY >= 0.985
        }
    }
}
