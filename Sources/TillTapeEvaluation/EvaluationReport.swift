import Foundation

/// How long receipts took to read.
public struct ReceiptSpeed: Codable, Equatable, Sendable {
    /// Seconds that half of the receipts stayed within.
    public let median: Double
    /// Seconds that nine out of ten receipts stayed within.
    public let slow: Double

    /// Returns nil when nothing was timed.
    public init?(seconds: [Double]) {
        guard !seconds.isEmpty else { return nil }
        let sorted = seconds.sorted()
        func value(at share: Double) -> Double {
            sorted[max(0, Int((Double(sorted.count) * share).rounded(.up)) - 1)]
        }
        median = value(at: 0.5)
        slow = value(at: 0.9)
    }
}

/// One evaluation run, stored as the baseline that later runs are compared with.
public struct EvaluationReport: Codable, Equatable, Sendable {
    /// The Mac model and system. Speeds are compared only when both match.
    public let device: String
    public let system: String
    public let scores: [CountryScore]
    public let speed: ReceiptSpeed?

    public init(device: String, system: String, scores: [CountryScore], speed: ReceiptSpeed?) {
        self.device = device
        self.system = system
        self.scores = scores
        self.speed = speed
    }

    public func isSameMachine(as other: EvaluationReport) -> Bool {
        device == other.device && system == other.system
    }
}
