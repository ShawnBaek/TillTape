import SwiftUI
import Testing
import TillTape

@testable import TillTapeUI

/// Checks that what is drawn on a photo stays in place in right-to-left languages.
///
/// SwiftUI mirrors shapes there by default, but never the image below them.
@Suite("Layout direction")
@MainActor
struct LayoutDirectionTests {
    private let left = ReceiptQuadrilateral(box: CGRect(x: 0.1, y: 0.3, width: 0.2, height: 0.4))

    @Test("Paper brackets are not mirrored")
    func brackets() throws {
        try expectSameDrawing(
            ReceiptBracketShape(corners: left, gap: 0).stroke(.white, lineWidth: 4)
        )
    }

    @Test("Receipt line highlights are not mirrored")
    func lineHighlights() throws {
        let corners = left.points(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let line = ReceiptSelectableLine(
            id: 0,
            text: "TOTAL",
            topLeft: corners[0],
            topRight: corners[1],
            bottomRight: corners[2],
            bottomLeft: corners[3]
        )
        let photo = Image(size: CGSize(width: 100, height: 100)) { context in
            context.fill(Path(CGRect(x: 0, y: 0, width: 100, height: 100)), with: .color(.gray))
        }
        try expectSameDrawing(
            ReceiptLineSelector(
                photo: photo,
                lines: [line],
                selection: .constant(ReceiptLineSelection())
            )
        )
    }

    private func expectSameDrawing(_ view: some View) throws {
        let empty = try pixels(of: Color.clear, in: .leftToRight)
        let leftToRight = try pixels(of: view, in: .leftToRight)
        #expect(leftToRight != empty)
        #expect(try pixels(of: view, in: .rightToLeft) == leftToRight)
    }

    private func pixels(of view: some View, in direction: LayoutDirection) throws -> Data {
        let renderer = ImageRenderer(
            content: ZStack {
                Color.black
                view
            }
            .frame(width: 100, height: 100)
            .environment(\.layoutDirection, direction)
        )
        return try #require(renderer.cgImage?.dataProvider?.data as Data?)
    }
}
