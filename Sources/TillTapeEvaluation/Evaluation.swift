import Foundation
import TillTape

/// The right answer for one sample receipt, stored next to its image as `expected.json`.
///
/// Only `total` and `currency` are required. A field that is left out has no label, so it is not
/// graded. An empty string means the receipt does not print it, so reading one is wrong.
public struct ExpectedReceipt: Codable, Equatable, Sendable {
    /// One purchased line. `price` is the line price as printed.
    public struct Item: Codable, Equatable, Sendable {
        public let name: String
        public let price: Double?
        public let quantity: Int?

        public init(name: String, price: Double? = nil, quantity: Int? = nil) {
            self.name = name
            self.price = price
            self.quantity = quantity
        }
    }

    /// Whether a sample may be used to tune the prompt and rules, or is kept out to check them.
    public enum Split: String, Codable, Sendable {
        case tuning, holdout
    }

    public let total: Double
    public let currency: String
    /// `yyyy-MM-dd`.
    public let date: String?
    public let merchant: String?
    /// The merchant's address as printed, with its lines joined by spaces.
    public let address: String?
    /// Items that must be found. The receipt may print others.
    public let items: [Item]?
    /// Defaults to ``Split/tuning`` when left out.
    public let split: Split?
    /// The dataset in the samples' `ATTRIBUTION.md` the photo comes from, if any.
    public let source: String?

    public init(
        total: Double,
        currency: String,
        date: String? = nil,
        merchant: String? = nil,
        address: String? = nil,
        items: [Item]? = nil,
        split: Split? = nil,
        source: String? = nil
    ) {
        self.total = total
        self.currency = currency
        self.date = date
        self.merchant = merchant
        self.address = address
        self.items = items
        self.split = split
        self.source = source
    }
}

public enum ReceiptField: String, CaseIterable, Codable, Sendable {
    case total, currency, date, merchant, address, items
    /// OCR text contains the total. Without it the model cannot read the total either.
    case ocrTotal
    /// A row of the OCR text has both a total label and the total.
    case ocrTotalRow
    /// OCR text contains the whole address, letter for letter.
    case ocrAddress

    /// What the whole pipeline is graded on. Needs the on-device model.
    public static let recognition: [ReceiptField] = [
        .total, .currency, .date, .merchant, .address, .items,
    ]
    /// What OCR alone is graded on. Runs on any Mac.
    public static let ocr: [ReceiptField] = [.ocrTotal, .ocrTotalRow, .ocrAddress]

    /// Share of labelled samples that must be right before a country's change can merge, or nil
    /// when the field is only measured and must not get worse.
    public var minimumAccuracy: Double? {
        switch self {
        case .total, .currency, .date: 0.95
        case .merchant: 0.90
        case .address, .items, .ocrTotal, .ocrTotalRow, .ocrAddress: nil
        }
    }
}

/// Accuracy for one country.
public struct CountryScore: Codable, Equatable, Sendable {
    public let country: String
    public private(set) var sampleCount = 0
    /// Samples with a label for each field.
    public private(set) var graded: [String: Int] = [:]
    public private(set) var correct: [String: Int] = [:]

    public init(country: String) {
        self.country = country
    }

    public func gradedCount(_ field: ReceiptField) -> Int {
        graded[field.rawValue] ?? 0
    }

    /// The share of labelled samples that were right, or nil when none has a label.
    public func accuracy(_ field: ReceiptField) -> Double? {
        let count = gradedCount(field)
        return count == 0 ? nil : Double(correct[field.rawValue] ?? 0) / Double(count)
    }

    /// Pass nil when nothing was recognized; every labelled field then counts as wrong.
    public mutating func add(_ receipt: ReceiptModel?, expected: ExpectedReceipt) {
        sampleCount += 1
        grade(.total, receipt.map { Self.isSameAmount($0.totalPrice, expected.total) })
        grade(
            .currency,
            receipt.map { $0.currencyCode?.uppercased() == expected.currency.uppercased() }
        )
        if let date = expected.date {
            grade(.date, receipt.map { String(($0.createdAt ?? "").prefix(10)) == date })
        }
        if let merchant = expected.merchant {
            grade(.merchant, receipt.map { Self.letters($0.title) == Self.letters(merchant) })
        }
        if let address = expected.address {
            grade(
                .address,
                receipt.map { Self.letters($0.formattedAddress ?? "") == Self.letters(address) }
            )
        }
        if let items = expected.items, !items.isEmpty {
            let found = receipt?.subItems ?? []
            grade(.items, items.allSatisfy { item in found.contains { Self.matches($0, item) } })
        }
    }

    /// Grades what OCR read, before any model.
    public mutating func add(_ ocr: ReceiptOCRResult?, expected: ExpectedReceipt) {
        sampleCount += 1
        let rows = ocr?.selectableLines.map(\.text) ?? []
        let key = ReceiptTotalVerifier.key(expected.total)
        func printsTotal(_ line: String) -> Bool {
            ReceiptTotalVerifier.amounts(in: [line])[key] != nil
        }
        grade(.ocrTotal, rows.contains(where: printsTotal))
        grade(
            .ocrTotalRow,
            rows.contains { ReceiptRules.shared.printsTotalLabel($0) && printsTotal($0) }
        )
        if let address = expected.address, !address.isEmpty {
            grade(.ocrAddress, Self.letters(rows.joined()).contains(Self.letters(address)))
        }
    }

    private mutating func grade(_ field: ReceiptField, _ isCorrect: Bool?) {
        graded[field.rawValue, default: 0] += 1
        if isCorrect == true { correct[field.rawValue, default: 0] += 1 }
    }

    private static func isSameAmount(_ first: Double, _ second: Double) -> Bool {
        abs(first - second) < 0.005
    }

    /// Letters and digits only, so spacing and punctuation read by OCR do not count.
    private static func letters(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The names contain one another, and the price matches as a line price or a unit price. An
    /// item read without a quantity counts as one.
    private static func matches(
        _ item: ReceiptModel.ReceiptItemModel,
        _ expected: ExpectedReceipt.Item
    ) -> Bool {
        let name = letters(item.name ?? "")
        let expectedName = letters(expected.name)
        guard !name.isEmpty, name.contains(expectedName) || expectedName.contains(name) else {
            return false
        }
        let quantity = item.quantity ?? 1
        if let expectedQuantity = expected.quantity, quantity != expectedQuantity { return false }
        guard let expectedPrice = expected.price else { return true }
        guard let price = item.price else { return false }
        return isSameAmount(price, expectedPrice)
            || isSameAmount(price * Double(quantity), expectedPrice)
    }
}

public enum EvaluationGate {
    /// Below this many labelled samples a field is experimental: measured, but not held to its
    /// minimum.
    public static let samplesForStable = 20

    /// How much slower than its baseline a run may be. Smaller differences are noise.
    public static let allowedSlowdown = 1.25

    /// Reasons a change must not merge; empty when it may.
    ///
    /// Speed counts only against a baseline from the same Mac model and system.
    public static func failures(
        report: EvaluationReport,
        baseline: EvaluationReport?
    ) -> [String] {
        var failures = failures(scores: report.scores, baseline: baseline?.scores ?? [])
        guard let baseline, report.isSameMachine(as: baseline), let old = baseline.speed,
            let new = report.speed
        else { return failures }
        for (name, before, after) in [
            ("median", old.median, new.median), ("slow", old.slow, new.slow),
        ] where after > before * allowedSlowdown {
            failures.append("speed \(name): rose from \(seconds(before)) to \(seconds(after))")
        }
        return failures
    }

    public static func seconds(_ value: Double) -> String {
        String(format: "%.2f s", value)
    }

    static func failures(
        scores: [CountryScore],
        baseline: [CountryScore]
    ) -> [String] {
        var failures: [String] = []
        for score in scores {
            for field in ReceiptField.allCases where score.gradedCount(field) >= samplesForStable {
                guard let accuracy = score.accuracy(field), let minimum = field.minimumAccuracy,
                    accuracy < minimum
                else { continue }
                failures.append(
                    "\(score.country) \(field.rawValue): \(percent(accuracy)) is below \(percent(minimum))"
                )
            }
        }
        for old in baseline {
            guard let new = scores.first(where: { $0.country == old.country }) else {
                failures.append("\(old.country): samples are missing")
                continue
            }
            for field in ReceiptField.allCases {
                guard let before = old.accuracy(field) else { continue }
                let after = new.accuracy(field) ?? 0
                guard after < before - 0.0001 else { continue }
                failures.append(
                    "\(old.country) \(field.rawValue): dropped from \(percent(before)) to \(percent(after))"
                )
            }
        }
        return failures
    }

    public static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value * 100)
    }
}

public struct ReceiptSample: Sendable {
    public let country: String
    public let image: URL
    public let expected: ExpectedReceipt

    /// Reads `<directory>/<country>/<sample>/expected.json` with one image beside each.
    public static func load(from directory: URL) throws -> [ReceiptSample] {
        func children(_ url: URL) throws -> [URL] {
            try FileManager.default
                .contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: nil,
                    options: .skipsHiddenFiles
                )
                .sorted { $0.path < $1.path }
        }
        return try children(directory).filter(\.hasDirectoryPath)
            .flatMap { country in
                try children(country).filter(\.hasDirectoryPath)
                    .map { sample in
                        let imageTypes = ["jpg", "jpeg", "png", "heic"]
                        guard
                            let image = try children(sample)
                                .first(where: {
                                    imageTypes.contains($0.pathExtension.lowercased())
                                })
                        else {
                            throw CocoaError(
                                .fileNoSuchFile,
                                userInfo: [NSFilePathErrorKey: sample.path]
                            )
                        }
                        let expected = try JSONDecoder()
                            .decode(
                                ExpectedReceipt.self,
                                from: Data(contentsOf: sample.appending(path: "expected.json"))
                            )
                        return ReceiptSample(
                            country: country.lastPathComponent,
                            image: image,
                            expected: expected
                        )
                    }
            }
    }
}
