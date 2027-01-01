import CoreGraphics
import Observation
import TillTape

/// Runs one scan: frames until the receipt is confirmed, then the analysis of the best frame.
@Observable
final class ScanModel {
    enum Phase: Equatable {
        case looking, confirmed, analyzing, finished
        case failed(String)
    }

    private(set) var phase = Phase.looking
    private(set) var picture: CGImage?
    private(set) var corners: ReceiptQuadrilateral?
    private(set) var receipt: ReceiptModel?

    private let reader = ReceiptPreviewReader()
    private let detector = ReceiptPaperDetector()
    private var stability = ReceiptFrameStability()
    /// The latest frame that read the total, which is the one to analyze.
    private var totalFrame: ReceiptFrame?
    private var isReading = false
    private var isDetecting = false

    func scan(_ source: ScanSource) async {
        do {
            switch source {
            case .photo(let url):
                let photo = try CGImage.upright(contentsOf: url)
                picture = photo
                corners = try await detector.paper(in: photo)?.corners
                try await analyze(photo)
            case .video(let url):
                try await scan(ReceiptVideoFrames(url: url, interval: 1 / 30))
            case .camera:
                try await scan(CameraFrames.start())
            }
        }
        catch is CancellationError {}
        catch {
            print("Scan failed: \(error)")
            phase = .failed(error.localizedDescription)
        }
    }

    /// Shows every frame, and reads the newest one whenever the previous reading is done.
    private func scan(_ frames: some AsyncSequence<ReceiptFrame, any Error>) async throws {
        try await withThrowingDiscardingTaskGroup { group in
            for try await frame in frames {
                guard phase == .looking else { break }
                picture = frame.image
                if !isDetecting {
                    isDetecting = true
                    group.addTask { await self.findPaper(in: frame) }
                }
                if !isReading {
                    isReading = true
                    group.addTask { await self.read(frame) }
                }
            }
        }
        guard phase == .confirmed, let totalFrame else {
            phase = .failed("No receipt was confirmed before the video ended.")
            return
        }
        try await Task.sleep(for: .milliseconds(600))
        try await analyze(totalFrame.image)
    }

    private func findPaper(in frame: ReceiptFrame) async {
        let paper = try? await detector.paper(in: frame.image)
        isDetecting = false
        if phase == .looking { corners = paper?.corners }
    }

    private func read(_ frame: ReceiptFrame) async {
        let lines = (try? await reader.lines(in: frame.image)) ?? []
        isReading = false
        guard phase == .looking else { return }
        let isComplete = stability.observe(lines, at: frame.time)
        if stability.totalFrameTime == frame.time { totalFrame = frame }
        guard isComplete, let totalFrame else { return }
        phase = .confirmed
        picture = totalFrame.image
        if let paper = try? await detector.paper(in: totalFrame.image) { corners = paper.corners }
    }

    private func analyze(_ image: CGImage) async throws {
        guard ReceiptRecognitionAvailability.current == .available else {
            phase = .failed("The on-device model is not available here.")
            return
        }
        phase = .analyzing
        for try await update in ReceiptAnalyzer().streamReceipt(from: image) {
            if let model = update.receiptModel { receipt = model }
        }
        phase = receipt == nil ? .failed("The receipt shows no total.") : .finished
    }
}
