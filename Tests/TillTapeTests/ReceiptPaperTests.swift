import CoreGraphics
import CoreImage
import Testing

@testable import TillTape

/// Checks flattening of paper photographed at an angle.
@Suite("Receipt paper")
struct ReceiptPaperTests {
    private let slanted = ReceiptPaper(
        corners: ReceiptTextCorners(
            topLeft: CGPoint(x: 0.3, y: 0.9),
            topRight: CGPoint(x: 0.75, y: 0.85),
            bottomRight: CGPoint(x: 0.9, y: 0.1),
            bottomLeft: CGPoint(x: 0.1, y: 0.15)
        )
    )

    @Test("The corners of the flat paper land on the corners in the photo")
    func cornerMapping() {
        let pairs: [(CGPoint, CGPoint)] = [
            (CGPoint(x: 0, y: 0), slanted.corners.topLeft),
            (CGPoint(x: 1, y: 0), slanted.corners.topRight),
            (CGPoint(x: 1, y: 1), slanted.corners.bottomRight),
            (CGPoint(x: 0, y: 1), slanted.corners.bottomLeft),
        ]
        for (flat, corner) in pairs {
            let point = slanted.photoPoint(for: flat)
            #expect(abs(point.x - corner.x) < 0.0001)
            #expect(abs(point.y - (1 - corner.y)) < 0.0001)
        }
    }

    @Test("A crossed, inside-out or tiny outline is not paper")
    func plausibility() {
        let corners = slanted.corners
        #expect(slanted.isPlausible)
        #expect(
            !ReceiptPaper(
                corners: .init(
                    topLeft: corners.topRight,
                    topRight: corners.topLeft,
                    bottomRight: corners.bottomRight,
                    bottomLeft: corners.bottomLeft
                )
            )
            .isPlausible
        )
        #expect(!slanted.expanded(by: -0.8).isPlausible)
    }

    @Test("Lines read from slanted paper land on the photo")
    func slantedPhoto() async throws {
        let photo = try await slantedPhoto(of: ReceiptDrawingQueue.shared.draw(longReceipt))
        let result = try await ReceiptOCRReader().requestBestOCR(photo)
        #expect(result.paper != nil)
        let total = try #require(result.selectableLines.first { $0.text.contains("32.08") })
        #expect(total.text.contains("TOTAL"))

        let row = CGFloat(longReceipt.count - 2)
        let height = CGFloat(100 + longReceipt.count * 80)
        let expected = slanted.photoPoint(for: CGPoint(x: 0.5, y: (90 + row * 80 - 13) / height))
        #expect(abs(total.center.x - expected.x) < 0.03)
        #expect(abs(total.center.y - expected.y) < 0.02)
    }

    private let longReceipt = [
        ["TRAVEL CAFE"], ["10/26/2026 12:41 PM"], ["Flat White x2", "$11.00"],
        ["Bagel", "$6.00"], ["Granola", "$9.00"], ["Orange Juice", "$3.50"],
        ["Subtotal", "$29.50"], ["Tax", "$2.58"], ["TOTAL", "$32.08"], ["VISA ****1234"],
    ]

    /// Places `receipt` on a gray table with its corners at ``slanted``.
    private func slantedPhoto(of receipt: CGImage) throws -> CGImage {
        let size = CGSize(width: 1500, height: 2000)
        func vector(_ point: CGPoint) -> CIVector {
            CIVector(x: point.x * size.width, y: point.y * size.height)
        }
        let paper = CIImage(cgImage: receipt)
            .applyingFilter(
                "CIPerspectiveTransform",
                parameters: [
                    "inputTopLeft": vector(slanted.corners.topLeft),
                    "inputTopRight": vector(slanted.corners.topRight),
                    "inputBottomRight": vector(slanted.corners.bottomRight),
                    "inputBottomLeft": vector(slanted.corners.bottomLeft),
                ]
            )
        let table = CIImage(color: CIColor(red: 0.35, green: 0.3, blue: 0.25))
            .cropped(to: CGRect(origin: .zero, size: size))
        return try #require(
            CIContext().createCGImage(paper.composited(over: table), from: table.extent)
        )
    }
}
