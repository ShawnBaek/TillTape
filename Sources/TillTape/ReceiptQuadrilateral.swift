import CoreGraphics

/// The four corners of a piece of text or of the paper, which follow its tilt where a bounding box
/// cannot.
///
/// Points are normalized to the image with the origin at the lower-left corner, as Vision
/// reports them. ``points(in:)`` converts them for drawing.
public struct ReceiptQuadrilateral: Equatable, Sendable {
    public let topLeft: CGPoint
    public let topRight: CGPoint
    public let bottomRight: CGPoint
    public let bottomLeft: CGPoint

    public init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    /// The corners of level text that fills `box`.
    public init(box: CGRect) {
        self.init(
            topLeft: CGPoint(x: box.minX, y: box.maxY),
            topRight: CGPoint(x: box.maxX, y: box.maxY),
            bottomRight: CGPoint(x: box.maxX, y: box.minY),
            bottomLeft: CGPoint(x: box.minX, y: box.minY)
        )
    }

    /// The corners in the coordinates of a view that shows the whole image in `rect`, clockwise
    /// from the top left corner.
    ///
    /// The origin of `rect` is its upper-left corner, as in UIKit and SwiftUI. For an image that
    /// is letterboxed, pass the frame of the image, not of the view.
    public func points(in rect: CGRect) -> [CGPoint] {
        [topLeft, topRight, bottomRight, bottomLeft]
            .map { corner in
                CGPoint(
                    x: rect.minX + corner.x * rect.width,
                    y: rect.minY + (1 - corner.y) * rect.height
                )
            }
    }

    /// The corners after the image is turned clockwise by 0, 90, 180 or 270 degrees. Their names
    /// keep following the text.
    func turned(by degrees: Int) -> ReceiptQuadrilateral {
        func map(_ point: CGPoint) -> CGPoint {
            switch degrees {
            case 90: CGPoint(x: point.y, y: 1 - point.x)
            case 180: CGPoint(x: 1 - point.x, y: 1 - point.y)
            case 270: CGPoint(x: 1 - point.y, y: point.x)
            default: point
            }
        }
        return ReceiptQuadrilateral(
            topLeft: map(topLeft),
            topRight: map(topRight),
            bottomRight: map(bottomRight),
            bottomLeft: map(bottomLeft)
        )
    }

    /// The smallest level box around the corners.
    var boundingBox: CGRect {
        let xs = [topLeft.x, topRight.x, bottomRight.x, bottomLeft.x]
        let ys = [topLeft.y, topRight.y, bottomRight.y, bottomLeft.y]
        let origin = CGPoint(x: xs.min() ?? 0, y: ys.min() ?? 0)
        return CGRect(
            x: origin.x,
            y: origin.y,
            width: (xs.max() ?? 0) - origin.x,
            height: (ys.max() ?? 0) - origin.y
        )
    }
}
