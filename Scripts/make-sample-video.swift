// swift-format-ignore-file: NeverForceUnwrap
// Draws the example app's made-up receipt and films it: the paper slides into view at an angle,
// settles and is held still. Run it with the folder to write SampleReceipt.mov and .jpg to:
//
//     swift Scripts/make-sample-video.swift Examples/TillTapeExample/TillTapeExample

import AVFoundation
import CoreText
import ImageIO
import UniformTypeIdentifiers

let folder = URL(filePath: CommandLine.arguments[1])
let size = CGSize(width: 1080, height: 1920)
let paper = CGSize(width: 720, height: 1180)
let rows: [(String, String)] = [
    ("HARBOUR CAFE", ""), ("12 Example Street", ""), ("2026-10-26 12:41", ""), ("", ""),
    ("2 Flat White", "11.00"), ("1 Banana Bread", "6.50"), ("1 Avocado Toast", "14.50"), ("", ""),
    ("SUBTOTAL", "32.00"), ("GST 10% INCL", "2.91"), ("TOTAL AUD", "32.00"), ("", ""),
    ("CARD", "32.00"), ("THANK YOU", ""),
]

func makeContext(data: UnsafeMutableRawPointer? = nil, bytesPerRow: Int = 0) -> CGContext {
    CGContext(
        data: data,
        width: Int(size.width),
        height: Int(size.height),
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
    )!
}

func draw(at progress: Double, in context: CGContext) {
    let remaining = pow(1 - min(1, progress), 3)
    context.setFillColor(CGColor(srgbRed: 0.36, green: 0.27, blue: 0.2, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    context.saveGState()
    context.translateBy(x: size.width / 2 + remaining * 900, y: size.height / 2 - remaining * 500)
    context.rotate(by: (4 - remaining * 22) * .pi / 180)
    context.setShadow(
        offset: CGSize(width: 0, height: -10),
        blur: 30,
        color: CGColor(gray: 0, alpha: 0.5)
    )
    context.setFillColor(CGColor(gray: 0.97, alpha: 1))
    context.fill(
        CGRect(x: -paper.width / 2, y: -paper.height / 2, width: paper.width, height: paper.height)
    )
    context.setShadow(offset: .zero, blur: 0, color: nil)
    let font = CTFontCreateWithName("Menlo" as CFString, 34, nil)
    for (index, row) in rows.enumerated() {
        for (text, isAmount) in [(row.0, false), (row.1, true)] where !text.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                    CGColor(gray: 0.1, alpha: 1),
            ]
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: text, attributes: attributes)
            )
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            context.textPosition = CGPoint(
                x: isAmount ? paper.width / 2 - 60 - width : -paper.width / 2 + 60,
                y: paper.height / 2 - 100 - CGFloat(index) * 76
            )
            CTLineDraw(line, context)
        }
    }
    context.restoreGState()
}

let still = makeContext()
draw(at: 1, in: still)
let photo = CGImageDestinationCreateWithURL(
    folder.appending(path: "SampleReceipt.jpg") as CFURL,
    UTType.jpeg.identifier as CFString,
    1,
    nil
)!
CGImageDestinationAddImage(photo, still.makeImage()!, nil)
CGImageDestinationFinalize(photo)

let video = folder.appending(path: "SampleReceipt.mov")
try? FileManager.default.removeItem(at: video)
let writer = try AVAssetWriter(outputURL: video, fileType: .mov)
let input = AVAssetWriterInput(
    mediaType: .video,
    outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(size.width),
        AVVideoHeightKey: Int(size.height),
    ]
)
let receiver = writer.inputPixelBufferReceiver(
    for: input,
    pixelBufferAttributes: CVPixelBufferCreationAttributes(
        pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
        size: CVImageSize(width: Int(size.width), height: Int(size.height))
    )
)
try writer.start()
writer.startSession(atSourceTime: .zero)
for index in 0..<180 {
    let buffer = try receiver.pixelBufferPool!.makeMutablePixelBuffer()
    buffer.withUnsafeBuffer { pixels in
        CVPixelBufferLockBaseAddress(pixels, [])
        draw(
            at: max(0, (Double(index) / 30 - 0.5) / 1.5),
            in: makeContext(
                data: CVPixelBufferGetBaseAddress(pixels),
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixels)
            )
        )
        CVPixelBufferUnlockBaseAddress(pixels, [])
    }
    try await receiver.append(
        CVReadOnlyPixelBuffer(buffer),
        with: CMTime(value: CMTimeValue(index), timescale: 30)
    )
}
receiver.finish()
await writer.finishWriting()
if let error = writer.error { throw error }
