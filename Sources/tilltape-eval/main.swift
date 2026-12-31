import Foundation
import ImageIO
import TillTape
import TillTapeEvaluation

/// The options of `tilltape-eval`, which runs from the package's folder.
///
/// ```
/// tilltape-eval [samples directory] [--ocr] [--country CC] [--split tuning|holdout]
///               [--verbose] [--baseline file] [--write-baseline]
/// ```
///
/// The samples are a repository of their own, expected at `../TillTapeSamples`.
/// `--ocr` grades OCR alone, which needs no Apple Intelligence.
/// `--baseline` compares with, or writes, another file than the one in `Baselines`.
/// The tool exits with 1 when a country misses its minimum or drops below its baseline, or when
/// reading is slower than a baseline from the same Mac model and system.
var arguments = Array(CommandLine.arguments.dropFirst())

@MainActor func flag(_ name: String) -> Bool {
    defer { arguments.removeAll { $0 == name } }
    return arguments.contains(name)
}

@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name) else { return nil }
    guard index + 1 < arguments.count else { fail("\(name) needs a value") }
    defer { arguments.removeSubrange(index...index + 1) }
    return arguments[index + 1]
}

let writesBaseline = flag("--write-baseline")
let gradesOCR = flag("--ocr")
let isVerbose = flag("--verbose")
let country = option("--country")
let splitName = option("--split")
let baselinePath = option("--baseline")
let split = splitName.flatMap(ExpectedReceipt.Split.init)
if let splitName, split == nil { fail("Unknown split \(splitName)") }
if let unknown = arguments.first(where: { $0.hasPrefix("--") }) {
    fail("Unknown option \(unknown)")
}
let isPartial = country != nil || split != nil
if isPartial, writesBaseline { fail("A baseline needs every sample") }
let directory = URL(filePath: arguments.first ?? "../TillTapeSamples", directoryHint: .isDirectory)
let baselineURL = URL(
    filePath: baselinePath ?? (gradesOCR ? "Baselines/ocr.json" : "Baselines/recognition.json")
)
let fields = gradesOCR ? ReceiptField.ocr : ReceiptField.recognition

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// The Mac model, such as `Mac16,1`.
func deviceModel() -> String {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var bytes = [UInt8](repeating: 0, count: size)
    sysctlbyname("hw.model", &bytes, &size, nil, 0)
    return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
}

func readOCR(_ url: URL) async throws -> ReceiptOCRResult {
    let (image, orientation) = try loadImage(url)
    return try await ReceiptOCRReader().requestBestOCR(image, orientation: orientation)
}

func loadImage(_ url: URL) throws -> (CGImage, CGImagePropertyOrientation) {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        throw ReceiptOCRReaderError.invalidImage
    }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let orientation =
        (properties?[kCGImagePropertyOrientation] as? UInt32)
        .flatMap(CGImagePropertyOrientation.init) ?? .up
    return (image, orientation)
}

func recognize(_ url: URL) async throws -> ReceiptModel? {
    let (image, orientation) = try loadImage(url)
    var receipt: ReceiptModel?
    for try await update in ReceiptAnalyzer().streamReceipt(from: image, orientation: orientation) {
        receipt = update.receiptModel
    }
    return receipt
}

guard FileManager.default.fileExists(atPath: directory.path) else {
    fail("No samples at \(directory.path). Put TillTapeSamples beside TillTape, or pass its path.")
}
let samples: [ReceiptSample]
do {
    samples = try ReceiptSample.load(from: directory)
        .filter {
            (country == nil || $0.country == country)
                && (split == nil || ($0.expected.split ?? .tuning) == split)
        }
}
catch { fail("Cannot read samples: \(error)") }
guard !samples.isEmpty else { fail("No samples in \(directory.path)") }

if !gradesOCR {
    let availability = ReceiptRecognitionAvailability.current
    guard availability == .available else {
        fail("The on-device model is not usable: \(availability). --ocr works without it.")
    }
}

// The first reading loads the system's models, which says nothing about the code.
if let first = samples.first {
    if gradesOCR {
        _ = try? await readOCR(first.image)
    }
    else {
        _ = try? await recognize(first.image)
    }
}

let clock = ContinuousClock()
var seconds: [Double] = []
var scores: [String: CountryScore] = [:]
for sample in samples {
    var one = CountryScore(country: sample.country)
    var total = scores[sample.country] ?? one
    var rows: [String] = []
    let name = sample.image.deletingLastPathComponent().lastPathComponent
    let start = clock.now
    if gradesOCR {
        var ocr: ReceiptOCRResult?
        do { ocr = try await readOCR(sample.image) }
        catch { print("\(sample.country)/\(name): \(error)") }
        seconds.append((clock.now - start) / .seconds(1))
        rows = ocr?.recognizedRows ?? []
        if let ocr {
            let confidence = ocr.score.averageConfidence.formatted(
                .number.precision(.fractionLength(2))
            )
            rows.insert("(turned \(ocr.rotationDegrees)°, confidence \(confidence))", at: 0)
        }
        one.add(ocr, expected: sample.expected)
        total.add(ocr, expected: sample.expected)
    }
    else {
        var receipt: ReceiptModel?
        do { receipt = try await recognize(sample.image) }
        catch { print("\(sample.country)/\(name): \(error)") }
        seconds.append((clock.now - start) / .seconds(1))
        one.add(receipt, expected: sample.expected)
        total.add(receipt, expected: sample.expected)
    }
    scores[sample.country] = total
    let wrong = fields.filter { one.accuracy($0) == 0 }
    if isVerbose, !wrong.isEmpty {
        print("\(sample.country)/\(name): wrong \(wrong.map(\.rawValue).joined(separator: ", "))")
        print("    expected total \(sample.expected.total)")
        for row in rows { print("    \(row)") }
    }
}

let sorted = scores.values.sorted { $0.country < $1.country }
let report = EvaluationReport(
    device: deviceModel(),
    system: ProcessInfo.processInfo.operatingSystemVersionString,
    scores: sorted,
    speed: ReceiptSpeed(seconds: seconds)
)
print("\(report.device), macOS \(report.system)")
if let speed = report.speed {
    print(
        "speed median \(EvaluationGate.seconds(speed.median)), "
            + "slow \(EvaluationGate.seconds(speed.slow))"
    )
}
for score in sorted {
    let results =
        fields.compactMap { field in
            score.accuracy(field)
                .map {
                    "\(field.rawValue) \(EvaluationGate.percent($0)) of \(score.gradedCount(field))"
                }
        }
        .joined(separator: ", ")
    print("\(score.country) \(results)")
}

if writesBaseline {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do { try encoder.encode(report).write(to: baselineURL) }
    catch { fail("Cannot write the baseline: \(error)") }
}
else {
    var baseline: EvaluationReport?
    if !isPartial, FileManager.default.fileExists(atPath: baselineURL.path) {
        do {
            baseline = try JSONDecoder()
                .decode(EvaluationReport.self, from: Data(contentsOf: baselineURL))
        }
        catch { fail("Cannot read the baseline: \(error)") }
    }
    let failures = EvaluationGate.failures(report: report, baseline: baseline)
    if !failures.isEmpty { fail(failures.joined(separator: "\n")) }
}
