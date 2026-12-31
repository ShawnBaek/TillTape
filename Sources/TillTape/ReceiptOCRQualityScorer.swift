import Foundation

public struct ReceiptOCRQualityScore: Comparable, Equatable, Sendable {
    public let value: Double
    public let lineCount: Int
    public let averageConfidence: Float
    public let receiptSignalCount: Int
    public let amountSignalCount: Int
    public let hasFinalTotalCandidate: Bool

    public var shouldRetryWithRotations: Bool {
        !hasFinalTotalCandidate || lineCount < 5 || averageConfidence < 0.45
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.value < rhs.value
    }
}

/// Judges how receipt-like some OCR text is, so a sideways photo can be told from an upright one.
public enum ReceiptOCRQualityScorer {
    public static func score(
        _ textLines: [ReceiptOCRTextLine],
        rules: ReceiptRules = .shared
    ) -> ReceiptOCRQualityScore {
        let texts = textLines.map(\.text)
        let lineCount =
            texts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        let averageConfidence =
            textLines.isEmpty
            ? 0 : textLines.map(\.confidence).reduce(0, +) / Float(textLines.count)
        let receiptSignals = texts.reduce(0) { count, line in
            count + rules.orientationLabels.count { $0.matches(line) }
        }
        let amountSignals = texts.count(where: containsAmount)
        let totalLabels = rules.totalLabels + rules.subtotalLabels + [ReceiptLabel("amount")]
        let hasTotal = texts.contains { line in totalLabels.contains { $0.matches(line) } }

        return ReceiptOCRQualityScore(
            value: Double(lineCount)
                + Double(averageConfidence) * 10
                + Double(receiptSignals) * 3
                + Double(amountSignals) * 1.5
                + (hasTotal ? 12 : 0),
            lineCount: lineCount,
            averageConfidence: averageConfidence,
            receiptSignalCount: receiptSignals,
            amountSignalCount: amountSignals,
            hasFinalTotalCandidate: hasTotal
        )
    }

    /// Accepts "12.34", "1.234,56" and amounts without decimals such as "12,000" or "₩500".
    static func containsAmount(_ line: String) -> Bool {
        line.range(
            of:
                #"(?<![\d.,])(\d{1,3}([,.]\d{3})+([.,]\d{2})?|\d+[.,]\d{2})(?![.,]?\d)|[$€£¥₩฿₫]\s*\d|\d\s*[원円元₫฿€]"#,
            options: .regularExpression
        ) != nil
    }
}
