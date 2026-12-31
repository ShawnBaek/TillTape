import Foundation
import Testing
import TillTape

@testable import TillTapeEvaluation

@Suite("Evaluation Tests")
struct EvaluationTests {
    private let expected = ExpectedReceipt(
        total: 12000,
        currency: "KRW",
        date: "2026-10-26",
        merchant: "여행 카페"
    )

    private func score(_ country: String = "KR", right: Int, wrong: Int) -> CountryScore {
        var score = CountryScore(country: country)
        let receipt = ReceiptModel(
            title: "여행카페",
            createdAt: "2026-10-26T12:41:00",
            formattedAddress: nil,
            latitude: nil,
            longitude: nil,
            countryCode: "KOR",
            currencyCode: "KRW",
            category: nil,
            totalPrice: 12000,
            tip: nil,
            subItems: nil,
            notes: ""
        )
        for _ in 0..<right { score.add(receipt, expected: expected) }
        for _ in 0..<wrong { score.add(nil as ReceiptModel?, expected: expected) }
        return score
    }

    @Test("A country at its minimum passes and one below it fails")
    func minimums() {
        #expect(EvaluationGate.failures(scores: [score(right: 19, wrong: 1)], baseline: []).isEmpty)
        #expect(
            !EvaluationGate.failures(scores: [score(right: 18, wrong: 2)], baseline: []).isEmpty
        )
    }

    @Test("A country with few samples is measured but not blocked")
    func experimental() {
        #expect(EvaluationGate.failures(scores: [score(right: 1, wrong: 5)], baseline: []).isEmpty)
    }

    @Test("Making or removing another country's results worse is blocked")
    func regressions() {
        let baseline = [score(right: 10, wrong: 0)]
        #expect(
            EvaluationGate.failures(scores: [score(right: 9, wrong: 1)], baseline: baseline).count
                == 4
        )
        #expect(
            !EvaluationGate.failures(scores: [score("JP", right: 20, wrong: 0)], baseline: baseline)
                .isEmpty
        )
    }

    @Test("Speed is the median and the slowest tenth")
    func speed() {
        let speed = ReceiptSpeed(seconds: [5, 1, 2, 3, 4, 6, 7, 8, 9, 10])
        #expect(speed?.median == 5)
        #expect(speed?.slow == 9)
        #expect(ReceiptSpeed(seconds: []) == nil)
    }

    @Test(
        "A slower run is blocked, but only against the same machine",
        arguments: [
            ("Mac1,1", 1.2, true), ("Mac1,1", 1.3, false), ("Mac2,1", 1.3, true),
        ]
    )
    func slowdown(device: String, seconds: Double, passes: Bool) {
        func report(_ device: String, _ seconds: Double) -> EvaluationReport {
            .init(
                device: device,
                system: "27",
                scores: [],
                speed: ReceiptSpeed(seconds: [seconds])
            )
        }
        let failures = EvaluationGate.failures(
            report: report(device, seconds),
            baseline: report("Mac1,1", 1)
        )
        #expect(failures.isEmpty == passes)
    }

    private func receipt(
        total: Double = 12000,
        title: String = "",
        address: String? = nil,
        items: [ReceiptModel.ReceiptItemModel]? = nil
    ) -> ReceiptModel {
        ReceiptModel(
            title: title,
            createdAt: nil,
            formattedAddress: address,
            latitude: nil,
            longitude: nil,
            countryCode: nil,
            currencyCode: "KRW",
            category: nil,
            totalPrice: total,
            tip: nil,
            subItems: items,
            notes: ""
        )
    }

    @Test("A field without a label is not graded, and an empty label means not printed")
    func unlabelledFields() {
        var score = CountryScore(country: "KR")
        score.add(receipt(), expected: ExpectedReceipt(total: 12000, currency: "KRW"))
        #expect(score.accuracy(.date) == nil)
        #expect(score.accuracy(.merchant) == nil)
        #expect(score.accuracy(.total) == 1)

        score.add(receipt(), expected: .init(total: 12000, currency: "KRW", date: ""))
        #expect(score.accuracy(.date) == 1)
    }

    @Test(
        "An address is right when only spacing, case and punctuation differ",
        arguments: [
            ("충북 청주시 서원구 산남동 334-3", true), ("충북 청주시 서원구 산남동334-3.", true),
            ("충북 청주시 서원구", false), (nil, false),
        ]
    )
    func address(read: String?, isRight: Bool) {
        var score = CountryScore(country: "KR")
        score.add(
            receipt(address: read),
            expected: .init(
                total: 12000,
                currency: "KRW",
                address: "충북 청주시 서원구 산남동 334-3"
            )
        )
        #expect(score.accuracy(.address) == (isRight ? 1 : 0))
    }

    @Test("A total ten times too large is wrong")
    func tenfoldTotal() {
        var score = CountryScore(country: "KR")
        score.add(receipt(total: 120000), expected: .init(total: 12000, currency: "KRW"))
        #expect(score.accuracy(.total) == 0)
    }

    @Test(
        "An item needs its name, price and quantity",
        arguments: [
            ("Latte", 9000.0, 2, true), ("LATTE (ICE)", 4500.0, 2, true),
            ("Latte", 9000.0, 1, false),
            ("Latte", 900.0, 2, false), ("Mocha", 9000.0, 2, false),
        ]
    )
    func items(name: String, price: Double, quantity: Int, isRight: Bool) {
        var score = CountryScore(country: "KR")
        score.add(
            receipt(items: [.init(name: name, price: price, quantity: quantity)]),
            expected: .init(
                total: 12000,
                currency: "KRW",
                items: [.init(name: "Latte", price: 9000, quantity: 2)]
            )
        )
        #expect(score.accuracy(.items) == (isRight ? 1 : 0))
    }

    /// The samples repository beside this package. Not everyone who runs the tests has it.
    private static let samplesRoot = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "TillTapeSamples")

    @Test(
        "Every shared sample is labelled, credited and in a known country",
        .enabled(
            if: FileManager.default.fileExists(atPath: samplesRoot.path),
            "TillTapeSamples is not beside TillTape"
        )
    )
    func sharedSamples() throws {
        let root = Self.samplesRoot
        let samples = try ReceiptSample.load(from: root)
        let credits = try String(
            contentsOf: root.appending(path: "ATTRIBUTION.md"),
            encoding: .utf8
        )
        #expect(samples.count >= 60)
        for sample in samples {
            let path = sample.image.path
            let country = ReceiptRules.shared.countries.first { $0.country == sample.country }
            #expect(country?.currency == sample.expected.currency, "\(path)")
            #expect(sample.expected.total > 0, "\(path)")
            if let date = sample.expected.date, !date.isEmpty {
                #expect(
                    (try? Date(date, strategy: .iso8601.year().month().day())) != nil,
                    "\(path)"
                )
            }
            if let source = sample.expected.source {
                #expect(credits.contains("## \(source)"), "\(path)")
            }
        }
    }

    @Test("Samples load from country folders")
    func loading() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let sample = root.appending(path: "KR/cafe")
        try FileManager.default.createDirectory(at: sample, withIntermediateDirectories: true)
        try JSONEncoder().encode(expected).write(to: sample.appending(path: "expected.json"))
        try Data().write(to: sample.appending(path: "receipt.png"))
        let samples = try ReceiptSample.load(from: root)
        #expect(samples.map(\.country) == ["KR"])
        #expect(samples.first?.expected == expected)
    }
}
