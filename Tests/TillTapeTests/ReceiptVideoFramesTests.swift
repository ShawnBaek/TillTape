import AVFoundation
import CoreGraphics
import Foundation
import Testing

@testable import TillTape

struct ReceiptVideoFramesTests {
    @Test("A receipt in a video is read and confirmed through the same steps as camera frames")
    func confirmsReceiptInVideo() async throws {
        let receipt = await ReceiptDrawingQueue.shared.draw([
            ["TRAVEL CAFE"], ["10/26/2026 12:41 PM"], ["Flat White x2   $11.00"],
            ["TOTAL   $32.08"], ["VISA ****1234"],
        ])
        let video = try await VideoFile(showing: receipt, seconds: 2)
        defer { video.remove() }

        let reader = ReceiptPreviewReader()
        var stability = ReceiptFrameStability()
        var confirmedAt: TimeInterval?
        for try await frame in ReceiptVideoFrames(url: video.url, interval: 0.3, pace: .everyFrame)
        {
            let lines = try await reader.lines(in: frame.image)
            if stability.observe(lines, at: frame.time) {
                confirmedAt = frame.time
                break
            }
        }

        #expect(try #require(confirmedAt) >= 0.55)
        #expect(stability.totalFrameTime != nil)
    }

    @Test("Every frame comes in order and the sequence ends with the video")
    func deliversEveryFrame() async throws {
        let video = try await VideoFile(showing: blankImage(width: 320, height: 240), seconds: 1)
        defer { video.remove() }

        var times: [TimeInterval] = []
        for try await frame in ReceiptVideoFrames(
            url: video.url,
            interval: 0.25,
            pace: .everyFrame
        ) {
            times.append(frame.time)
        }

        #expect(times == [0, 0.25, 0.5, 0.75])
    }

    @Test("Frames that pass while one is being read are dropped")
    func dropsLateFrames() async throws {
        let video = try await VideoFile(showing: blankImage(width: 320, height: 240), seconds: 1)
        defer { video.remove() }

        var times: [TimeInterval] = []
        for try await frame in ReceiptVideoFrames(url: video.url, interval: 0.1) {
            times.append(frame.time)
            try await Task.sleep(for: .milliseconds(400))
        }

        #expect(times.count <= 3)
        #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 >= 0.4 })
    }

    @Test("A video recorded on its side gives upright frames")
    func appliesRotation() async throws {
        let video = try await VideoFile(
            showing: blankImage(width: 320, height: 240),
            seconds: 0.5,
            transform: CGAffineTransform(rotationAngle: .pi / 2)
        )
        defer { video.remove() }

        var frames = ReceiptVideoFrames(url: video.url, pace: .everyFrame).makeAsyncIterator()
        let image = try #require(try await frames.next()).image

        #expect(image.width == 240)
        #expect(image.height == 320)
    }

    @Test("A file without video throws")
    func rejectsOtherFiles() async throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        try Data("not a video".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        var frames = ReceiptVideoFrames(url: url, pace: .everyFrame).makeAsyncIterator()
        await #expect(throws: (any Error).self) { try await frames.next() }
    }

    private func blankImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }
}

/// A video in a temporary file that shows one picture at ten frames a second.
private struct VideoFile {
    let url: URL

    init(showing image: CGImage, seconds: Double, transform: CGAffineTransform = .identity)
        async throws
    {
        url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        let width = image.width / 2 * 2
        let height = image.height / 2 * 2
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
            ]
        )
        input.transform = transform
        let receiver = writer.inputPixelBufferReceiver(
            for: input,
            pixelBufferAttributes: CVPixelBufferCreationAttributes(
                pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
                size: CVImageSize(width: width, height: height)
            )
        )
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        let pool = try #require(receiver.pixelBufferPool)
        for index in 0..<Int(seconds * 10) {
            let buffer = try pool.makeMutablePixelBuffer()
            buffer.withUnsafeBuffer { pixels in
                CVPixelBufferLockBaseAddress(pixels, [])
                CGContext(
                    data: CVPixelBufferGetBaseAddress(pixels),
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(pixels),
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue
                )?
                .draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                CVPixelBufferUnlockBaseAddress(pixels, [])
            }
            try await receiver.append(
                CVReadOnlyPixelBuffer(buffer),
                with: CMTime(value: CMTimeValue(index), timescale: 10)
            )
        }
        receiver.finish()
        writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
