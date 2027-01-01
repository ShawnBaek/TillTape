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
/// Other rows can name the total too, such as a card slip's promise to pay the total shown. The
/// total is the last of those rows that prints a number, whatever the others say. A row without
/// one below it may also be a final total too faint to read, so the scanner then waits 1.2 seconds
/// to give that row the chance to read.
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
    /// The digits of the amounts above that total, such as the total before rounding.
    private var earlierDigits: Set<String> = []
    /// Whether a frame showed a row below the total that names the total too, but not its amount.
    private var mayMissFinalTotal = false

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
        if frame.cutsOffFinalAmount {
            if let totalDigits, frame.amounts.contains(totalDigits) { reset() }
            return false
        }
        if let previous, frame.hasMoved(since: previous) { reset() }
        if let digits = frame.amounts.last, !earlierDigits.contains(digits) {
            if let totalDigits, totalDigits != digits { reset() }
            totalDigits = digits
            totalFrameTime = time
            earlierDigits.formUnion(frame.amounts.filter { $0 != digits })
            if frame.unreadRowCount > 0 { mayMissFinalTotal = true }
        }
        else if frame.amounts.isEmpty, frame.unreadRowCount > 1 {
            mayMissFinalTotal = true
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
        let dwellTime = mayMissFinalTotal ? 1.2 : 0.55
        return frameCount >= 2 && previous.time - firstTime >= dwellTime
    }

    private mutating func reset() {
        previous = nil
        frameCount = 0
        firstTime = nil
        totalDigits = nil
        earlierDigits = []
        mayMissFinalTotal = false
        totalFrameTime = nil
    }

    private struct Frame: Sendable {
        /// The digits of the amounts on the rows that name the total, from top to bottom.
        let amounts: [String]
        /// How many rows name the total but show no amount after the last row that does.
        let unreadRowCount: Int
        /// Whether the last amount runs past the frame, so none above it is the final total.
        let cutsOffFinalAmount: Bool
        /// The center of each text that the frame shows only once.
        private let textCenters: [String: CGPoint]
        let time: TimeInterval

        /// Reads the rows that name the total, or fails when the frame shows none it can judge.
        ///
        /// Only the total row has to be whole: a long receipt always runs past the frame.
        init?(lines: [ReceiptOCRTextLine], time: TimeInterval) {
            let score = ReceiptOCRQualityScorer.score(lines)
            guard score.lineCount >= 4, score.averageConfidence >= 0.55 else { return nil }
            guard lines.allSatisfy({ $0.boundingBox != nil }) else { return nil }
            let pieces = lines.enumerated()
                .compactMap { index, line in
                    ReceiptSelectableLine(id: index, line: line)
                }
            guard pieces.count == lines.count else { return nil }
            var amounts: [String] = []
            var unreadRowCount = 0
            var cutsOffFinalAmount = false
            var showsWholeRow = false
            for row in ReceiptSelectableLine.rows(from: pieces) where Self.namesTotal(row.text) {
                let isClipped = row.textLineIDs.compactMap { lines[$0].boundingBox }
                    .contains(where: Self.isClipped)
                if isClipped {
                    if row.text.contains(where: \.isNumber) { cutsOffFinalAmount = true }
                }
                else {
                    showsWholeRow = true
                }
                if !isClipped, let digits = Self.trailingAmountDigits(in: row.text) {
                    amounts.append(digits)
                    unreadRowCount = 0
                    cutsOffFinalAmount = false
                }
                else {
                    unreadRowCount += 1
                }
            }
            guard showsWholeRow else { return nil }
            self.amounts = amounts
            self.unreadRowCount = unreadRowCount
            self.cutsOffFinalAmount = cutsOffFinalAmount
            textCenters = Dictionary(grouping: lines, by: \.text)
                .compactMapValues { lines in
                    guard lines.count == 1, let box = lines[0].boundingBox else { return nil }
                    return CGPoint(x: box.midX, y: box.midY)
                }
            self.time = time
        }

        /// Whether the receipt moved further since `earlier` than a hand-held camera shakes, or
        /// the frames share no text.
        ///
        /// Compares the text that both frames read. The rows that name the total can't tell: on a
        /// long receipt they are closer together than a camera shakes.
        func hasMoved(since earlier: Self) -> Bool {
            let shifts = textCenters.compactMap { text, center in
                earlier.textCenters[text].map { (x: center.x - $0.x, y: center.y - $0.y) }
            }
            guard !shifts.isEmpty else { return true }
            let middle = shifts.count / 2
            return abs(shifts.map(\.x).sorted()[middle]) > 0.045
                || abs(shifts.map(\.y).sorted()[middle]) > 0.045
        }

        /// The digits of the last number in `row`, or `nil` when it prints none or a broken one.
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

        private static func namesTotal(_ row: String) -> Bool {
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
