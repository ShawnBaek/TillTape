import CoreImage
import Dispatch
import Vision

/// Reads live camera frames for ``ReceiptFrameStability``.
///
/// Keep one for a camera session: it reuses its language setup, reads one frame at a time and
/// shrinks each frame first. ``ReceiptPaperDetector`` finds the paper in the same frames. Read the
/// photo itself with ``ReceiptOCRReader``.
public actor ReceiptPreviewReader {
    private let queue = DispatchSerialQueue(label: "TillTape.Preview", qos: .userInitiated)
    private let request: VNRecognizeTextRequest
    private let context = CIContext(options: [.cacheIntermediates: false])

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    public init() {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        ReceiptOCRReader.configureLanguages(of: request)
        self.request = request
    }

    public func lines(in image: CGImage) throws -> [ReceiptOCRTextLine] {
        let scale = min(1, 1280 / CGFloat(max(image.width, image.height)))
        let preview = CIImage(cgImage: image)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let reduced = context.createCGImage(preview, from: preview.extent.integral) else {
            throw ReceiptOCRReaderError.invalidImage
        }
        try VNImageRequestHandler(cgImage: reduced, options: [:]).perform([request])
        return (request.results ?? [])
            .compactMap { observation in
                observation.topCandidates(1).first.map { ReceiptOCRTextLine($0, in: observation) }
            }
    }
}
