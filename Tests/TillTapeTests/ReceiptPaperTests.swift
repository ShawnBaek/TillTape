import CoreGraphics
import CoreImage
import Testing

@testable import TillTape

/// Checks finding and flattening paper photographed at an angle.
@Suite("Receipt paper")
struct ReceiptPaperTests {
    private let slanted = ReceiptPaper(
        corners: ReceiptQuadrilateral(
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

        let amount = try #require(result.photoLines.last { $0.text.contains("32.08") })
        #expect(abs(amount.center.y - expected.y) < 0.03)
        let paper = CGMutablePath()
        paper.addLines(
            between: slanted.corners.points(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        )
        paper.closeSubpath()
        #expect(result.photoLines.allSatisfy { paper.contains($0.center) })
    }

    @Test("The live detector finds the corners of slanted paper")
    func liveDetection() async throws {
        let frame = try await slantedPhoto(of: ReceiptDrawingQueue.shared.draw(longReceipt))
        let paper = try #require(try await ReceiptPaperDetector().paper(in: frame))
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let pairs = zip(paper.corners.points(in: unit), slanted.corners.points(in: unit))
        for (found, expected) in pairs {
            #expect(abs(found.x - expected.x) < 0.03)
            #expect(abs(found.y - expected.y) < 0.03)
        }
    }

    @Test("The live detector finds nothing on an empty table")
    func emptyFrame() async throws {
        let table = CIImage(color: CIColor(red: 0.35, green: 0.3, blue: 0.25))
            .cropped(to: CGRect(x: 0, y: 0, width: 1500, height: 2000))
        let frame = try #require(CIContext().createCGImage(table, from: table.extent))
        #expect(try await ReceiptPaperDetector().paper(in: frame) == nil)
    }

    @Test("Corners are drawn clockwise from the top left, inside a letterboxed image")
    func pointsInView() {
        let corners = ReceiptQuadrilateral(
            topLeft: CGPoint(x: 0.25, y: 0.75),
            topRight: CGPoint(x: 0.75, y: 1),
            bottomRight: CGPoint(x: 1, y: 0.25),
            bottomLeft: CGPoint(x: 0, y: 0)
        )
        let imageFrame = CGRect(x: 10, y: 100, width: 200, height: 400)
        #expect(
            corners.points(in: imageFrame) == [
                CGPoint(x: 60, y: 200), CGPoint(x: 160, y: 100),
                CGPoint(x: 210, y: 400), CGPoint(x: 10, y: 500),
            ]
        )
    }

    @Test("Each text line is marked on a turned photo by itself", arguments: [0, 90, 180, 270])
    func photoLines(degrees: Int) throws {
        let taken = ReceiptQuadrilateral(box: CGRect(x: 0.1, y: 0.7, width: 0.2, height: 0.05))
        let amount = ReceiptQuadrilateral(box: CGRect(x: 0.7, y: 0.7, width: 0.2, height: 0.05))
        let lines = [("TOTAL", taken), ("32.08", amount)]
            .map { text, corners in
                ReceiptOCRTextLine(
                    text: text,
                    confidence: 1,
                    boundingBox: corners.turned(by: degrees).boundingBox,
                    corners: corners.turned(by: degrees)
                )
            }
        let result = ReceiptOCRResult(
            image: try #require(
                CIContext()
                    .createCGImage(.black, from: CGRect(x: 0, y: 0, width: 4, height: 4))
            ),
            textLines: lines,
            score: ReceiptOCRQualityScorer.score(lines),
            rotationDegrees: degrees,
            paper: nil
        )
        #expect(result.photoLines.map(\.text) == ["TOTAL", "32.08"])
        let first = try #require(result.photoLines.first)
        #expect(abs(first.topLeft.x - 0.1) < 0.0001)
        #expect(abs(first.topLeft.y - 0.25) < 0.0001)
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
