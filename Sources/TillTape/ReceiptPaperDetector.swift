import CoreGraphics
import Dispatch

/// Finds the outline of the receipt in live camera frames, to show the user that it is in view.
///
/// It only finds the paper. ``ReceiptPreviewReader`` reads the text, and ``ReceiptFrameStability``
/// decides from that text when the receipt is complete. The detector has a queue of its own, so
/// reading never waits for it, and a receipt whose outline is not found is still read.
///
/// Keep one for a camera session.
public actor ReceiptPaperDetector {
    private let queue = DispatchSerialQueue(label: "TillTape.PaperDetector", qos: .userInitiated)

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    public init() {}

    /// The paper in an upright frame, or nil when no believable outline is in it.
    public func paper(in image: CGImage) throws -> ReceiptPaper? {
        try ReceiptPaper.detect(in: image)
    }
}
