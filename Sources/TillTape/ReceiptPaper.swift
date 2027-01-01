import CoreGraphics
import CoreImage
import Vision

/// The outline of a receipt in a photo, for flattening paper photographed at an angle.
///
/// As with a marker in augmented reality, the four corners give the projection between the flat
/// paper and the photo. The photo is warped through it before reading, and the lines read from
/// the flat copy are placed back on the photo through the same projection.
///
/// ``ReceiptOCRReader`` finds and flattens the paper of a photo by itself. To show the outline in a
/// live camera preview, use ``ReceiptPaperDetector``.
public struct ReceiptPaper: Equatable, Sendable {
    /// Corners in the photo, normalized with the origin at the lower left.
    public let corners: ReceiptQuadrilateral

    public init(corners: ReceiptQuadrilateral) {
        self.corners = corners
    }

    /// Finds the paper, or returns nil when no believable outline is in the photo.
    ///
    /// Blocks its thread, so call it on ``ReceiptVisionQueue`` or ``ReceiptPaperDetector``.
    static func detect(in image: CGImage) throws -> ReceiptPaper? {
        #if targetEnvironment(simulator)
            // In the Simulator the document model gives corners that are not on the paper. Rectangle
            // detection finds them there.
            let request = VNDetectRectanglesRequest()
            request.minimumAspectRatio = 0.1
        #else
            let request = VNDetectDocumentSegmentationRequest()
        #endif
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        guard let found = request.results?.first, found.confidence >= 0.5 else { return nil }
        let paper = ReceiptPaper(
            corners: ReceiptQuadrilateral(
                topLeft: found.topLeft,
                topRight: found.topRight,
                bottomRight: found.bottomRight,
                bottomLeft: found.bottomLeft
            )
        )
        return paper.isPlausible ? paper : nil
    }

    /// Whether the outline is convex, in order, and covers at least a tenth of the photo.
    var isPlausible: Bool {
        let points = [corners.topLeft, corners.bottomLeft, corners.bottomRight, corners.topRight]
        var doubledArea: CGFloat = 0
        for index in points.indices {
            let first = points[index]
            let second = points[(index + 1) % 4]
            let third = points[(index + 2) % 4]
            let turn =
                (second.x - first.x) * (third.y - second.y)
                - (second.y - first.y) * (third.x - second.x)
            guard turn > 0 else { return false }
            doubledArea += first.x * second.y - second.x * first.y
        }
        return doubledArea / 2 >= 0.1
    }

    /// The outline moved outward from its center, so text at the edge of the paper is not cut.
    func expanded(by fraction: CGFloat) -> ReceiptPaper {
        let points = [corners.topLeft, corners.topRight, corners.bottomRight, corners.bottomLeft]
        let center = CGPoint(
            x: points.reduce(0) { $0 + $1.x } / 4,
            y: points.reduce(0) { $0 + $1.y } / 4
        )
        func move(_ point: CGPoint) -> CGPoint {
            CGPoint(
                x: point.x + (point.x - center.x) * fraction,
                y: point.y + (point.y - center.y) * fraction
            )
        }
        return ReceiptPaper(
            corners: ReceiptQuadrilateral(
                topLeft: move(corners.topLeft),
                topRight: move(corners.topRight),
                bottomRight: move(corners.bottomRight),
                bottomLeft: move(corners.bottomLeft)
            )
        )
    }

    /// The paper as if photographed straight from above.
    func flattened(_ image: CGImage) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        func vector(_ point: CGPoint) -> CIVector {
            CIVector(x: point.x * width, y: point.y * height)
        }
        let flat = CIImage(cgImage: image).clampedToExtent()
            .applyingFilter(
                "CIPerspectiveCorrection",
                parameters: [
                    "inputTopLeft": vector(corners.topLeft),
                    "inputTopRight": vector(corners.topRight),
                    "inputBottomRight": vector(corners.bottomRight),
                    "inputBottomLeft": vector(corners.bottomLeft),
                ]
            )
        guard !flat.extent.isInfinite, !flat.extent.isEmpty else { return nil }
        return CIContext().createCGImage(flat, from: flat.extent)
    }

    /// Where a point of the flat paper is in the photo. Both have their origin at the top left.
    ///
    /// This is the projection that takes the unit square to the four corners.
    func photoPoint(for point: CGPoint) -> CGPoint {
        func flipped(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: 1 - point.y) }
        let p0 = flipped(corners.topLeft)
        let p1 = flipped(corners.topRight)
        let p2 = flipped(corners.bottomRight)
        let p3 = flipped(corners.bottomLeft)
        let d1 = CGPoint(x: p1.x - p2.x, y: p1.y - p2.y)
        let d2 = CGPoint(x: p3.x - p2.x, y: p3.y - p2.y)
        let sum = CGPoint(x: p0.x - p1.x + p2.x - p3.x, y: p0.y - p1.y + p2.y - p3.y)
        let determinant = d1.x * d2.y - d2.x * d1.y
        guard determinant != 0 else { return point }
        let g = (sum.x * d2.y - d2.x * sum.y) / determinant
        let h = (d1.x * sum.y - sum.x * d1.y) / determinant
        let scale = g * point.x + h * point.y + 1
        return CGPoint(
            x: ((p1.x - p0.x + g * p1.x) * point.x + (p3.x - p0.x + h * p3.x) * point.y + p0.x)
                / scale,
            y: ((p1.y - p0.y + g * p1.y) * point.x + (p3.y - p0.y + h * p3.y) * point.y + p0.y)
                / scale
        )
    }
}
