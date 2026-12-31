import CoreGraphics
import CoreImage
import Dispatch
import ImageIO
import Vision

public enum ReceiptOCRReaderError: Error {
    case invalidImage
}

/// The corners of a piece of text, which follow its tilt where a bounding box cannot.
///
/// Points are normalized to the image with the origin at the lower-left corner, as Vision
/// reports them.
public struct ReceiptTextCorners: Equatable, Sendable {
    public let topLeft: CGPoint
    public let topRight: CGPoint
    public let bottomRight: CGPoint
    public let bottomLeft: CGPoint

    public init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    /// The corners of level text that fills `box`.
    public init(box: CGRect) {
        self.init(
            topLeft: CGPoint(x: box.minX, y: box.maxY),
            topRight: CGPoint(x: box.maxX, y: box.maxY),
            bottomRight: CGPoint(x: box.maxX, y: box.minY),
            bottomLeft: CGPoint(x: box.minX, y: box.minY)
        )
    }

    /// The corners after the image is turned clockwise by 0, 90, 180 or 270 degrees. Their names
    /// keep following the text.
    func turned(by degrees: Int) -> ReceiptTextCorners {
        func map(_ point: CGPoint) -> CGPoint {
            switch degrees {
            case 90: CGPoint(x: point.y, y: 1 - point.x)
            case 180: CGPoint(x: 1 - point.x, y: 1 - point.y)
            case 270: CGPoint(x: 1 - point.y, y: point.x)
            default: point
            }
        }
        return ReceiptTextCorners(
            topLeft: map(topLeft),
            topRight: map(topRight),
            bottomRight: map(bottomRight),
            bottomLeft: map(bottomLeft)
        )
    }

    /// The smallest level box around the corners.
    var boundingBox: CGRect {
        let xs = [topLeft.x, topRight.x, bottomRight.x, bottomLeft.x]
        let ys = [topLeft.y, topRight.y, bottomRight.y, bottomLeft.y]
        let origin = CGPoint(x: xs.min() ?? 0, y: ys.min() ?? 0)
        return CGRect(
            x: origin.x,
            y: origin.y,
            width: (xs.max() ?? 0) - origin.x,
            height: (ys.max() ?? 0) - origin.y
        )
    }
}

public struct ReceiptOCRTextLine: Equatable, Sendable {
    public let text: String
    public let confidence: Float
    /// Where Vision found the line: normalized to the image, origin at the lower-left corner.
    public let boundingBox: CGRect?
    /// ``ReceiptOCRRowBuilder`` uses the corners to join the lines of one printed row.
    public let corners: ReceiptTextCorners?

    /// Creates a line. Without `corners`, the text is taken to be level in `boundingBox`.
    public init(
        text: String,
        confidence: Float,
        boundingBox: CGRect? = nil,
        corners: ReceiptTextCorners? = nil
    ) {
        self.text = text
        self.confidence = confidence
        self.boundingBox = boundingBox
        self.corners = corners ?? boundingBox.map(ReceiptTextCorners.init(box:))
    }

    /// The same line with another reading of its text.
    func replacingText(_ text: String) -> ReceiptOCRTextLine {
        ReceiptOCRTextLine(
            text: text,
            confidence: confidence,
            boundingBox: boundingBox,
            corners: corners
        )
    }

    /// Creates a line from what Vision read and where it found it.
    init(_ candidate: VNRecognizedText, in observation: VNRecognizedTextObservation) {
        self.init(
            text: candidate.string,
            confidence: candidate.confidence,
            boundingBox: observation.boundingBox,
            corners: ReceiptTextCorners(
                topLeft: observation.topLeft,
                topRight: observation.topRight,
                bottomRight: observation.bottomRight,
                bottomLeft: observation.bottomLeft
            )
        )
    }
}

public struct ReceiptOCRResult: Sendable {
    /// The image the lines are placed on: the paper flattened when `paper` is set, upright, and
    /// turned clockwise by `rotationDegrees`.
    public let image: CGImage
    public let textLines: [ReceiptOCRTextLine]
    public let score: ReceiptOCRQualityScore
    public let rotationDegrees: Int
    /// The paper that was cut out of the photo and flattened, or nil when the photo was read as
    /// it is.
    let paper: ReceiptPaper?

    /// Whether a total label and an amount share a row. A reading without one is likely poor.
    var printsTotalRow: Bool {
        recognizedRows.contains {
            ReceiptRules.shared.printsTotalLabel($0)
                && !ReceiptTotalVerifier.amounts(in: [$0]).isEmpty
        }
    }

    public var recognizedText: [String] {
        textLines.map(\.text)
    }

    /// The text as printed rows, each label joined with its amount. See ``ReceiptOCRRowBuilder``.
    public var recognizedRows: [String] {
        ReceiptOCRRowBuilder.rows(from: textLines)
    }
}

/// Runs Vision on its own queue, one image at a time.
///
/// `VNImageRequestHandler.perform(_:)` blocks its thread until the photo is read, so it must not
/// hold one of the few threads that Swift concurrency shares with the rest of the app.
actor ReceiptVisionQueue {
    static let shared = ReceiptVisionQueue()

    private let queue = DispatchSerialQueue(label: "TillTape.Vision", qos: .userInitiated)

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    func run<Value>(_ work: @Sendable () throws -> sending Value) rethrows -> sending Value {
        try work()
    }
}

/// Reads receipt text on the device with Vision.
public struct ReceiptOCRReader: Sendable {
    public init() {}

    /// The turns to try, by clockwise degrees.
    private static let turns: [(degrees: Int, orientation: CGImagePropertyOrientation)] = [
        (90, .right), (180, .down), (270, .left),
    ]

    /// How much a photo is enlarged for a second reading, and the longest side that may result.
    private static let enlargement = (scale: 1.6, longestSide: 4096.0)

    /// Reads the photo and places its lines on an upright image.
    ///
    /// The paper is flattened first when its outline is found, which undoes the angle the photo
    /// was taken at. When no row then has a total, the photo is read enlarged, which helps small
    /// print, and then without flattening, in case the outline was wrong. Such a reading replaces
    /// the first only when it has a total row, so most photos are read once.
    public func requestBestOCR(
        _ image: CGImage,
        orientation: CGImagePropertyOrientation = .up,
        recognitionLevel: VNRequestTextRecognitionLevel = .accurate
    ) async throws -> ReceiptOCRResult {
        let photo = try Self.redraw(image, orientation: orientation)
        let paper = try await ReceiptVisionQueue.shared.run {
            try ReceiptPaper.detect(in: photo)?.expanded(by: 0.02)
        }
        let flat = paper.flatMap { paper in paper.flattened(photo).map { (paper, $0) } }
        let first = try await readTurned(flat?.1 ?? photo, paper: flat?.0, level: recognitionLevel)
        guard !first.printsTotalRow else { return first }

        try Task.checkCancellation()
        if let enlarged = Self.enlarged(flat?.1 ?? photo) {
            let second = try await readTurned(enlarged, paper: flat?.0, level: recognitionLevel)
            if second.printsTotalRow { return second }
        }
        if flat != nil {
            try Task.checkCancellation()
            let second = try await readTurned(photo, paper: nil, level: recognitionLevel)
            if second.printsTotalRow { return second }
        }
        return first
    }

    /// Reads one copy of the photo.
    ///
    /// A sideways photo is turned and read again. When the result still does not look like a
    /// receipt, the other rotations are read too: Vision often reads a line in a turned copy that
    /// it misses in the upright one. Every reading is placed upright, whichever copy it is from.
    private func readTurned(
        _ upright: CGImage,
        paper: ReceiptPaper?,
        level recognitionLevel: VNRequestTextRecognitionLevel
    ) async throws -> ReceiptOCRResult {
        var best = try await read(upright, level: recognitionLevel, turnedBy: 0, paper: paper)
        var tried = [0]
        if best.rotationDegrees != 0 {
            let degrees = best.rotationDegrees
            tried.append(degrees)
            let leveled = try await read(
                best.image,
                level: recognitionLevel,
                turnedBy: degrees,
                paper: paper
            )
            if !leveled.score.shouldRetryWithRotations || leveled.score > best.score {
                best = leveled
            }
        }
        guard best.score.shouldRetryWithRotations else { return best }

        for turn in Self.turns where !tried.contains(turn.degrees) {
            try Task.checkCancellation()
            let candidate = try await read(
                Self.redraw(upright, orientation: turn.orientation),
                level: recognitionLevel,
                turnedBy: turn.degrees,
                paper: paper
            )
            if candidate.score > best.score {
                best = candidate
            }
        }
        return best
    }

    /// - Parameter degrees: How far `image` is already turned from the photo.
    private func read(
        _ image: CGImage,
        level: VNRequestTextRecognitionLevel,
        turnedBy degrees: Int,
        paper: ReceiptPaper?
    ) async throws -> ReceiptOCRResult {
        try await ReceiptVisionQueue.shared.run {
            let lines = try Self.recognize(image, level: level)
            let levelingDegrees = Self.degreesToLevel(lines, in: image)
            let orientation = Self.turns.first { $0.degrees == levelingDegrees }?.orientation ?? .up
            let leveled = lines.map { line in
                let corners = line.corners?.turned(by: levelingDegrees)
                return ReceiptOCRTextLine(
                    text: line.text,
                    confidence: line.confidence,
                    boundingBox: corners?.boundingBox,
                    corners: corners
                )
            }
            return ReceiptOCRResult(
                image: try Self.redraw(image, orientation: orientation),
                textLines: leveled,
                score: ReceiptOCRQualityScorer.score(leveled),
                rotationDegrees: (degrees + levelingDegrees) % 360,
                paper: paper
            )
        }
    }

    /// A larger copy, or nil when it would be too large to be worth reading.
    private static func enlarged(_ image: CGImage) -> CGImage? {
        guard
            Double(max(image.width, image.height)) * enlargement.scale <= enlargement.longestSide
        else { return nil }
        let large = CIImage(cgImage: image)
            .applyingFilter(
                "CILanczosScaleTransform",
                parameters: ["inputScale": enlargement.scale]
            )
        return CIContext().createCGImage(large, from: large.extent.integral)
    }

    /// Clockwise turn that makes most lines read left to right: 0, 90, 180 or 270.
    private static func degreesToLevel(_ lines: [ReceiptOCRTextLine], in image: CGImage) -> Int {
        var votes: [Int: Int] = [:]
        for corners in lines.compactMap(\.corners) {
            let dx = (corners.topRight.x - corners.topLeft.x) * CGFloat(image.width)
            let dy = (corners.topRight.y - corners.topLeft.y) * CGFloat(image.height)
            let degrees = abs(dx) >= abs(dy) ? (dx >= 0 ? 0 : 180) : (dy > 0 ? 90 : 270)
            votes[degrees, default: 0] += 1
        }
        return votes.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? 0
    }

    private static func recognize(
        _ image: CGImage,
        level: VNRequestTextRecognitionLevel
    ) throws -> [ReceiptOCRTextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        configureLanguages(of: request)
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let corrector = ReceiptAddressCorrector.shared
        let lines = (request.results ?? [])
            .compactMap { observation -> ReceiptOCRTextLine? in
                guard let best = observation.topCandidates(1).first else { return nil }
                let line = ReceiptOCRTextLine(best, in: observation)
                guard corrector.isImpossible(line.text) else { return line }
                let others = observation.topCandidates(10).map(\.string)
                return line.replacingText(
                    corrector.possibleReading(of: line.text, alternatives: others)
                )
            }
        return zip(lines, corrector.corrected(lines.map(\.text)))
            .map { $0.replacingText($1) }
    }

    /// Lets Vision detect the language, trying the person's own languages first.
    static func configureLanguages(of request: VNRecognizeTextRequest) {
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        if let supported = try? request.supportedRecognitionLanguages() {
            request.recognitionLanguages = ReceiptRecognitionLanguagePrioritizer.prioritize(
                supportedLanguages: supported,
                preferredLanguages: Locale.preferredLanguages
            )
        }
    }

    /// Bakes an EXIF orientation into the pixels.
    static func redraw(
        _ image: CGImage,
        orientation: CGImagePropertyOrientation
    ) throws -> CGImage {
        guard orientation != .up else { return image }
        let turned = CIImage(cgImage: image).oriented(orientation)
        guard let result = CIContext().createCGImage(turned, from: turned.extent) else {
            throw ReceiptOCRReaderError.invalidImage
        }
        return result
    }
}
