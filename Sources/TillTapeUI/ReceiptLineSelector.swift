import SwiftUI
import TillTape

/// What a custom highlight needs to draw one receipt line.
public struct ReceiptLineHighlight {
    public let line: ReceiptSelectableLine
    /// The line's outline in the photo's on-screen coordinates. Follows the finger mid-swipe.
    public let path: Path
    public let isSelected: Bool
    /// True while a swipe is removing this line's highlight.
    public let isErasing: Bool
}

/// A receipt photo whose lines can be tapped or swiped to highlight them.
///
/// It has no buttons, titles or strings, so the app supplies its own around it. Pass `highlight`
/// to replace how lines are drawn. To replace the whole view, build on `ReceiptLineSelection` and
/// `ReceiptOCRResult.selectableLines` from TillTape, which is all this view uses.
public struct ReceiptLineSelector<Highlight: View>: View {
    private let photo: Image
    private let lines: [ReceiptSelectableLine]
    @Binding private var selection: ReceiptLineSelection
    private let highlight: (ReceiptLineHighlight) -> Highlight

    /// - Parameter photo: The upright photo as taken, which is what `lines` are positioned on.
    public init(
        photo: Image,
        lines: [ReceiptSelectableLine],
        selection: Binding<ReceiptLineSelection>,
        @ViewBuilder highlight: @escaping (ReceiptLineHighlight) -> Highlight
    ) {
        self.photo = photo
        self.lines = lines
        _selection = selection
        self.highlight = highlight
    }

    public var body: some View {
        photo
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
            .overlay {
                GeometryReader { geometry in
                    let rect = CGRect(origin: .zero, size: geometry.size)
                    ZStack {
                        ForEach(lines) { line in
                            highlight(state(of: line, in: rect))
                                .accessibilityElement()
                                .accessibilityLabel(Text(verbatim: line.text))
                                .accessibilityAddTraits(
                                    selection.isSelected(line.id)
                                        ? [.isButton, .isSelected] : .isButton
                                )
                                .accessibilityAction { selection.toggle(line.id) }
                        }
                    }
                    .frame(width: rect.width, height: rect.height)
                    .contentShape(Rectangle())
                    .gesture(swipe(in: rect))
                }
                // The photo is never mirrored, so the lines on it must not be either.
                .environment(\.layoutDirection, .leftToRight)
            }
    }

    private func state(of line: ReceiptSelectableLine, in rect: CGRect) -> ReceiptLineHighlight {
        let stroke = selection.activeStroke.flatMap { $0.lineID == line.id ? $0 : nil }
        let isErasing = stroke?.isErasing == true
        let progress = isErasing ? 1 : stroke?.progress ?? 1
        return ReceiptLineHighlight(
            line: line,
            path: Path(line.path(in: rect, progress: progress)),
            isSelected: selection.isSelected(line.id) || (stroke != nil && !isErasing),
            isErasing: isErasing
        )
    }

    /// Lifting on the line where the touch began highlights or erases it, so a tap toggles.
    private func swipe(in rect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard let line = lines.first(where: { $0.contains(value.location, in: rect) })
                else { return }
                selection.moveStroke(
                    to: line.id,
                    progress: line.progress(of: value.location, in: rect)
                )
            }
            .onEnded { _ in selection.endStroke() }
    }
}

/// The highlighter-pen look used when no custom highlight is given. Follows the view's tint.
public struct DefaultReceiptHighlight: View {
    let state: ReceiptLineHighlight

    public var body: some View {
        state.path
            .fill(.tint.opacity(state.isErasing ? 0.15 : state.isSelected ? 0.4 : 0))
            .stroke(.tint.opacity(state.isSelected ? 0 : 0.35), lineWidth: 1)
    }
}

extension ReceiptLineSelector where Highlight == DefaultReceiptHighlight {
    public init(
        photo: Image,
        lines: [ReceiptSelectableLine],
        selection: Binding<ReceiptLineSelection>
    ) {
        self.init(photo: photo, lines: lines, selection: selection) {
            DefaultReceiptHighlight(state: $0)
        }
    }
}
