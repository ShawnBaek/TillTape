import AVFoundation
import CoreGraphics

/// One upright picture from a camera or a video, and when it was taken.
public struct ReceiptFrame: Sendable {
    public let image: CGImage
    /// Seconds on the clock of the camera or video. ``ReceiptFrameStability`` compares these times.
    public let time: TimeInterval

    public init(image: CGImage, time: TimeInterval) {
        self.image = image
        self.time = time
    }
}

/// The frames of a video file, delivered the way a camera delivers them.
///
/// The Simulator has no camera. Give these frames to the code that reads camera frames to try a
/// live scan there, or to repeat the same scan in a test:
///
/// ```swift
/// for try await frame in ReceiptVideoFrames(url: video) {
///     let lines = try await reader.lines(in: frame.image)
///     if stability.observe(lines, at: frame.time) { break }
/// }
/// ```
///
/// Frames are upright: the rotation stored in the video is applied.
public struct ReceiptVideoFrames: AsyncSequence, Sendable {
    /// How the frames follow one another.
    public enum Pace: Sendable {
        /// At the speed of the video. Frames that pass while the previous one is being read are
        /// dropped, as a camera drops them.
        case realTime
        /// A frame at every interval, in order and without waiting, so a test reads the same
        /// frames on any machine.
        case everyFrame
    }

    private let url: URL
    private let interval: TimeInterval
    private let pace: Pace

    /// - Parameters:
    ///   - url: A video file.
    ///   - interval: The shortest time between two frames, in seconds of the video.
    ///   - pace: Whether to play the video at its own speed.
    public init(url: URL, interval: TimeInterval = 0.1, pace: Pace = .realTime) {
        precondition(interval > 0, "The time between two frames must be positive.")
        self.url = url
        self.interval = interval
        self.pace = pace
    }

    public func makeAsyncIterator() -> Iterator {
        Iterator(url: url, interval: interval, pace: pace)
    }

    public struct Iterator: AsyncIteratorProtocol {
        private let asset: AVURLAsset
        private let interval: TimeInterval
        private let pace: Pace
        private var duration: TimeInterval?
        private var start: ContinuousClock.Instant?
        private var nextTime: TimeInterval = 0

        fileprivate init(url: URL, interval: TimeInterval, pace: Pace) {
            asset = AVURLAsset(url: url)
            self.interval = interval
            self.pace = pace
        }

        /// The next frame, or nil at the end of the video. Throws when the file has no readable
        /// video or the task is cancelled.
        public mutating func next() async throws -> ReceiptFrame? {
            try Task.checkCancellation()
            if duration == nil { duration = try await asset.load(.duration).seconds }
            guard let duration else { return nil }

            var time = nextTime
            if pace == .realTime {
                let start = start ?? .now
                self.start = start
                try await Task.sleep(until: start + .seconds(time), clock: .continuous)
                time = Swift.max(time, (ContinuousClock.now - start) / .seconds(1))
            }
            guard time < duration else { return nil }
            nextTime = time + interval

            // A generator cannot be shared between tasks, so each frame has its own.
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let requestedTime = CMTime(seconds: time, preferredTimescale: 600)
            let image = try await generator.image(at: requestedTime).image
            return ReceiptFrame(image: image, time: time)
        }
    }
}
