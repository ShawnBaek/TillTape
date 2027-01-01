@preconcurrency import AVFoundation
import CoreImage
import TillTape

/// The frames of the back camera, in the form a video delivers them.
///
/// Not isolated to the main actor, because the camera delivers its frames on a queue of its own.
nonisolated final class CameraFrames: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
    Sendable
{
    enum Failure: Error { case notAllowed, unavailable }

    private let session = AVCaptureSession()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let continuation: AsyncThrowingStream<ReceiptFrame, any Error>.Continuation

    private init(continuation: AsyncThrowingStream<ReceiptFrame, any Error>.Continuation) {
        self.continuation = continuation
    }

    /// Asks for permission and starts the camera, which stops when the stream is released or the
    /// task that reads it is cancelled.
    static func start() async throws -> AsyncThrowingStream<ReceiptFrame, any Error> {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.notAllowed }
        let (stream, continuation) = AsyncThrowingStream.makeStream(
            of: ReceiptFrame.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let camera = CameraFrames(continuation: continuation)
        try camera.configure()
        let session = camera.session
        continuation.onTermination = { _ in
            // The closure keeps the delegate alive for as long as the stream is read.
            _ = camera
            Task.detached { session.stopRunning() }
        }
        await Task.detached { session.startRunning() }.value
        return stream
    }

    private func configure() throws {
        guard
            let device = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: .back
            )
        else { throw Failure.unavailable }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "TillTapeExample.Camera"))
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1920x1080
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw Failure.unavailable
        }
        session.addInput(input)
        session.addOutput(output)
        // Applied once, before the session starts: a change later rebuilds the capture pipeline.
        let angle = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
            .videoRotationAngleForHorizonLevelCapture
        if let connection = output.connection(with: .video),
            connection.isVideoRotationAngleSupported(angle)
        {
            connection.videoRotationAngle = angle
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixels = sampleBuffer.imageBuffer else { return }
        let picture = CIImage(cvPixelBuffer: pixels)
        guard let image = context.createCGImage(picture, from: picture.extent) else { return }
        continuation.yield(
            ReceiptFrame(image: image, time: sampleBuffer.presentationTimeStamp.seconds)
        )
    }
}
