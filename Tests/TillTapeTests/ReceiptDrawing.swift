import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import TillTape

/// A made-up receipt from `Resources/DrawnReceipts.json`: a label and an amount per row, and
/// what recognition should find.
struct DrawnReceipt: Decodable, CustomTestStringConvertible, Sendable {
    struct Expected: Decodable {
        struct Item: Decodable {
            let name: String
            let price: Double
            let quantity: Int
        }

        let total: Double
        let currency: String
        let date: String
        let merchant: String
        let items: [Item]
    }

    let country: String
    let rows: [[String]]
    let expected: Expected

    var testDescription: String { country }

    static let all: [DrawnReceipt] = {
        guard
            let url = Bundle.module.url(forResource: "DrawnReceipts", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let receipts = try? JSONDecoder().decode([DrawnReceipt].self, from: data)
        else { return [] }
        return receipts
    }()
}

/// Draws one receipt at a time on its own queue. Looking up a font blocks its thread, and tests
/// run at once would block every thread that Swift concurrency has.
actor ReceiptDrawingQueue {
    static let shared = ReceiptDrawingQueue()

    private let queue = DispatchSerialQueue(label: "TillTapeTests.Drawing")

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    func draw(_ rows: [[String]], tiltDegrees: Double = 0) -> CGImage {
        ReceiptDrawing.draw(rows, tiltDegrees: tiltDegrees)
    }
}

/// Draws made-up receipts, so tests need no real ones.
enum ReceiptDrawing {
    static func english() -> CGImage {
        draw([
            ["TRAVEL CAFE"], ["10/26/2026 12:41 PM"], ["Flat White x2   $11.00"],
            ["TOTAL   $32.08"], ["VISA ****1234"],
        ])
    }

    static func korean() -> CGImage {
        draw([
            ["여행 카페"], ["2026-10-26 12:41"], ["아메리카노   9,000"], ["부가세   1,091"],
            ["합 계   12,000"],
        ])
    }

    /// Draws one line per row: the first text on the left, the second on the right.
    ///
    /// - Parameter tiltDegrees: How far the paper is turned counterclockwise in the photo.
    static func draw(_ rows: [[String]], tiltDegrees: Double = 0) -> CGImage {
        let paper = CGSize(width: 800, height: 100 + rows.count * 80)
        let margin: CGFloat = tiltDegrees == 0 ? 0 : 120
        let size = CGSize(width: paper.width + margin * 2, height: paper.height + margin * 2)
        let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: tiltDegrees == 0 ? 1 : 0.6, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.translateBy(x: size.width / 2, y: size.height / 2)
        context.rotate(by: tiltDegrees * .pi / 180)
        context.translateBy(x: -paper.width / 2, y: -paper.height / 2)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: paper))

        let font = CTFontCreateWithName("Menlo" as CFString, 36, nil)
        for (index, row) in rows.enumerated() {
            for (column, text) in row.enumerated() {
                let line = CTLineCreateWithAttributedString(
                    NSAttributedString(
                        string: text,
                        attributes: [
                            NSAttributedString.Key(kCTFontAttributeName as String): font,
                            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                                CGColor(gray: 0, alpha: 1),
                        ]
                    )
                )
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                context.textPosition = CGPoint(
                    x: column == 0 ? 60 : paper.width - 60 - width,
                    y: paper.height - 90 - CGFloat(index) * 80
                )
                CTLineDraw(line, context)
            }
        }
        return context.makeImage()!
    }
}
