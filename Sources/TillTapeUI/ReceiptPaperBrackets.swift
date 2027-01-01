import SwiftUI
import TillTape

/// Four corner brackets that show the user which paper the camera has found.
///
/// The brackets snap onto the paper from outside, follow it while it moves and fade when it is
/// lost. When `isConfirmed` turns true they close in on the paper once and take the view's tint.
/// With Reduce Motion on they only fade in and out.
///
/// The view has no strings, sounds or haptics. Lay it over the camera preview or the photo with the
/// same frame as the image itself, without any letterbox:
///
/// ```swift
/// ReceiptPaperBrackets(corners: paper?.corners, isConfirmed: isConfirmed)
///     .aspectRatio(frameSize, contentMode: .fit)
///     .tint(.blue)
/// ```
public struct ReceiptPaperBrackets: View {
    private let corners: ReceiptQuadrilateral?
    private let isConfirmed: Bool
    private let color: Color

    /// - Parameters:
    ///   - corners: The paper in the latest frame, from `ReceiptPaperDetector`, or nil when no
    ///     paper is in view.
    ///   - isConfirmed: True once the receipt is accepted.
    ///   - color: The color until then.
    public init(corners: ReceiptQuadrilateral?, isConfirmed: Bool = false, color: Color = .white) {
        self.corners = corners
        self.isConfirmed = isConfirmed
        self.color = color
    }

    public var body: some View {
        ZStack {
            if let corners {
                AttachedBrackets(corners: corners, isConfirmed: isConfirmed, color: color)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.25), value: corners == nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Brackets on one sighting of the paper. Each sighting is a new view, so it snaps on again.
private struct AttachedBrackets: View {
    let corners: ReceiptQuadrilateral
    let isConfirmed: Bool
    let color: Color
    @State private var isAttached = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let brackets = ReceiptBracketShape(
            corners: corners,
            gap: isAttached || reduceMotion ? 6 : 40,
            confirmation: isConfirmed && !reduceMotion ? 1 : 0
        )
        ZStack {
            // Keeps the brackets visible on a white table.
            brackets.stroke(.black.opacity(0.3), style: Self.line(width: 6.5))
            brackets.stroke(color, style: Self.line(width: 4))
                .opacity(isConfirmed ? 0 : 1)
            brackets.stroke(.tint, style: Self.line(width: 4))
                .opacity(isConfirmed ? 1 : 0)
        }
        .animation(reduceMotion ? nil : .interactiveSpring, value: corners)
        .animation(.easeInOut(duration: 0.35), value: isConfirmed)
        .onAppear {
            withAnimation(.spring(duration: 0.45, bounce: 0.3)) { isAttached = true }
        }
    }

    private static func line(width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}

/// An open bracket at each corner of the paper, its arms along the paper's edges.
@Animatable
struct ReceiptBracketShape: Shape {
    private var topLeft: CGPoint
    private var topRight: CGPoint
    private var bottomRight: CGPoint
    private var bottomLeft: CGPoint
    /// The distance from the paper to the brackets.
    private var gap: CGFloat
    /// Runs from 0 to 1 while the receipt is being confirmed. The brackets close in up to halfway
    /// and are back in place at the end.
    private var confirmation: CGFloat

    init(corners: ReceiptQuadrilateral, gap: CGFloat, confirmation: CGFloat = 0) {
        topLeft = corners.topLeft
        topRight = corners.topRight
        bottomRight = corners.bottomRight
        bottomLeft = corners.bottomLeft
        self.gap = gap
        self.confirmation = confirmation
    }

    func path(in rect: CGRect) -> Path {
        let squeeze = sin(.pi * min(max(confirmation, 0), 1))
        let paper = ReceiptQuadrilateral(
            topLeft: topLeft,
            topRight: topRight,
            bottomRight: bottomRight,
            bottomLeft: bottomLeft
        )
        .points(in: rect)
        let center = CGPoint(
            x: paper.map(\.x).reduce(0, +) / 4,
            y: paper.map(\.y).reduce(0, +) / 4
        )
        let corners = paper.map { $0.moved(by: 9 * squeeze - gap, toward: center) }
        return Path { path in
            for (index, corner) in corners.enumerated() {
                let neighbors = [corners[(index + 3) % 4], corners[(index + 1) % 4]]
                let ends = neighbors.map { neighbor in
                    // On paper far away, arms of full length would meet and hide the corners.
                    let length = min(24 + 10 * squeeze, corner.distance(to: neighbor) / 3)
                    return corner.moved(by: length, toward: neighbor)
                }
                path.addLines([ends[0], corner, ends[1]])
            }
        }
    }
}

extension CGPoint {
    fileprivate func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }

    /// The point `length` closer to `other`, or farther from it when `length` is negative.
    fileprivate func moved(by length: CGFloat, toward other: CGPoint) -> CGPoint {
        let distance = distance(to: other)
        guard distance > 0 else { return self }
        return CGPoint(
            x: x + (other.x - x) / distance * length,
            y: y + (other.y - y) / distance * length
        )
    }
}

#Preview("Paper brackets") {
    @Previewable @State var isVisible = true
    @Previewable @State var isConfirmed = false
    let corners = ReceiptQuadrilateral(
        topLeft: CGPoint(x: 0.28, y: 0.84),
        topRight: CGPoint(x: 0.72, y: 0.8),
        bottomRight: CGPoint(x: 0.8, y: 0.2),
        bottomLeft: CGPoint(x: 0.2, y: 0.16)
    )
    VStack {
        ZStack {
            Color.brown
            GeometryReader { geometry in
                Path {
                    $0.addLines(corners.points(in: CGRect(origin: .zero, size: geometry.size)))
                }
                .fill(.white)
            }
            ReceiptPaperBrackets(corners: isVisible ? corners : nil, isConfirmed: isConfirmed)
        }
        .frame(width: 300, height: 400)
        Toggle("Visible", isOn: $isVisible)
        Toggle("Confirmed", isOn: $isConfirmed)
    }
    .padding()
}
