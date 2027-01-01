import SwiftUI
import TillTape

/// Four corner brackets that show the user which paper the camera has found.
///
/// The brackets snap onto the paper from outside, follow it while it moves and fade when it is
/// lost. When `isConfirmed` turns true they close in on the paper once and change color. With Reduce
/// Motion on nothing is animated but the fades: the brackets appear in place, and on moving paper
/// they go straight to its new position.
///
/// The view has no strings, sounds or haptics. Lay it over the camera preview or the photo with the
/// same frame as the image itself, without any letterbox:
///
/// ```swift
/// ReceiptPaperBrackets(corners: paper?.corners, isConfirmed: isConfirmed, confirmedColor: .green)
///     .aspectRatio(frameSize, contentMode: .fit)
/// ```
public struct ReceiptPaperBrackets: View {
    private let corners: ReceiptQuadrilateral?
    private let isConfirmed: Bool
    private let color: Color
    private let confirmedColor: Color

    /// - Parameters:
    ///   - corners: The paper in the latest frame, from `ReceiptPaperDetector`, or nil when no
    ///     paper is in view.
    ///   - isConfirmed: True once the receipt is accepted.
    ///   - color: The color until then.
    ///   - confirmedColor: The color from then on.
    public init(
        corners: ReceiptQuadrilateral?,
        isConfirmed: Bool = false,
        color: Color = .white,
        confirmedColor: Color = .accentColor
    ) {
        self.corners = corners
        self.isConfirmed = isConfirmed
        self.color = color
        self.confirmedColor = confirmedColor
    }

    public var body: some View {
        ZStack {
            if let corners {
                AttachedBrackets(
                    corners: corners,
                    isConfirmed: isConfirmed,
                    color: color,
                    confirmedColor: confirmedColor
                )
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.25), value: corners == nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Brackets on one sighting of the paper, which snap on when they appear. Paper that returns before
/// the brackets have faded out is the same sighting, so they glide back to it.
///
/// The position, the snap, the confirmation and the color change at different times, often while
/// another one is still running. Each has its own animation, so none cuts another short.
private struct AttachedBrackets: View {
    let corners: ReceiptQuadrilateral
    let isConfirmed: Bool
    let color: Color
    let confirmedColor: Color
    @State private var isAttached = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        KeyframeAnimator(initialValue: CGFloat.zero, trigger: isConfirmed) { squeeze in
            AnimatedValue(BracketCorners(corners)) { corners in
                AnimatedValue(isAttached || reduceMotion ? 6 : 40) { (gap: CGFloat) in
                    strokes(
                        ReceiptBracketShape(
                            corners: corners.quadrilateral,
                            gap: gap,
                            squeeze: squeeze
                        )
                    )
                }
                .animation(.spring(duration: 0.45, bounce: 0.3), value: isAttached)
            }
            .animation(reduceMotion ? nil : .interactiveSpring, value: corners)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(isConfirmed && !reduceMotion ? 1 : 0, duration: 0.175)
                CubicKeyframe(0, duration: 0.175)
            }
        }
        .onAppear { isAttached = true }
    }

    private func strokes(_ brackets: ReceiptBracketShape) -> some View {
        ZStack {
            // Keeps the brackets visible on a white table.
            brackets.stroke(.black.opacity(0.3), style: Self.line(width: 6.5))
            brackets.stroke(color, style: Self.line(width: 4))
                .animation(Self.colorFade) { $0.opacity(isConfirmed ? 0 : 1) }
            brackets.stroke(confirmedColor, style: Self.line(width: 4))
                .animation(Self.colorFade) { $0.opacity(isConfirmed ? 1 : 0) }
        }
    }

    private static let colorFade = Animation.easeInOut(duration: 0.35)

    private static func line(width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}

/// Gives its content every step of one animated value.
private struct AnimatedValue<Value: Animatable & Sendable, Content: View>: View, Animatable {
    private nonisolated var value: Value
    private let content: (Value) -> Content

    init(_ value: Value, @ViewBuilder content: @escaping (Value) -> Content) {
        self.value = value
        self.content = content
    }

    nonisolated var animatableData: Value.AnimatableData {
        get { value.animatableData }
        set { value.animatableData = newValue }
    }

    var body: some View {
        content(value)
    }
}

/// The corners of the paper as a value SwiftUI can animate.
@Animatable
private struct BracketCorners {
    private var topLeft: CGPoint
    private var topRight: CGPoint
    private var bottomRight: CGPoint
    private var bottomLeft: CGPoint

    init(_ corners: ReceiptQuadrilateral) {
        topLeft = corners.topLeft
        topRight = corners.topRight
        bottomRight = corners.bottomRight
        bottomLeft = corners.bottomLeft
    }

    var quadrilateral: ReceiptQuadrilateral {
        ReceiptQuadrilateral(
            topLeft: topLeft,
            topRight: topRight,
            bottomRight: bottomRight,
            bottomLeft: bottomLeft
        )
    }
}

/// An open bracket at each corner of the paper, its arms along the paper's edges.
struct ReceiptBracketShape: Shape {
    let corners: ReceiptQuadrilateral
    /// How far each bracket is from its corner, away from the center of the paper.
    let gap: CGFloat
    /// How far the brackets have closed in on the paper, from 0 to 1.
    var squeeze: CGFloat = 0

    /// The camera image is never mirrored for right-to-left languages, so neither is its paper.
    nonisolated var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        let paper = corners.points(in: rect)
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
