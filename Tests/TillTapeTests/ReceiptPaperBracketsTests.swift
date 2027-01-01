import SwiftUI
import Testing
import TillTape

@testable import TillTapeUI

/// Checks where the corner brackets are drawn around the paper.
@Suite("Receipt paper brackets")
struct ReceiptPaperBracketsTests {
    private let view = CGRect(x: 0, y: 0, width: 300, height: 400)
    private let level = ReceiptQuadrilateral(
        box: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
    )

    @Test("The brackets surround the paper, and start farther out")
    func gap() {
        let paper = CGRect(x: 60, y: 80, width: 180, height: 240)
        let attached = bounds(gap: 6)
        #expect(attached.contains(paper))
        #expect(bounds(gap: 40).contains(attached))
    }

    @Test("Confirming closes in on the paper and ends where it began")
    func confirmation() {
        let attached = bounds(gap: 6)
        let halfway = bounds(gap: 6, confirmation: 0.5)
        #expect(attached.contains(halfway))
        #expect(attached.width - halfway.width > 5)
        #expect(abs(bounds(gap: 6, confirmation: 1).width - attached.width) < 0.001)
    }

    @Test("Each bracket is open, with its arms on the edges of tilted paper")
    func tiltedPaper() {
        let tilted = ReceiptQuadrilateral(
            topLeft: CGPoint(x: 0.3, y: 0.9),
            topRight: CGPoint(x: 0.9, y: 0.7),
            bottomRight: CGPoint(x: 0.7, y: 0.1),
            bottomLeft: CGPoint(x: 0.1, y: 0.3)
        )
        let brackets = lines(of: ReceiptBracketShape(corners: tilted, gap: 0))
        #expect(brackets.count == 4)
        for (bracket, corner) in zip(brackets, tilted.points(in: view)) {
            #expect(bracket.count == 3)
            #expect(hypot(bracket[1].x - corner.x, bracket[1].y - corner.y) < 0.001)
        }
    }

    @Test("The arms of small paper leave the edges open")
    func smallPaper() {
        let small = ReceiptQuadrilateral(
            box: CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1)
        )
        let brackets = lines(of: ReceiptBracketShape(corners: small, gap: 0))
        #expect(brackets[0][2].x < brackets[1][0].x)
    }

    @Test("Paper without an area draws nothing invalid")
    func collapsedPaper() {
        let point = ReceiptQuadrilateral(box: CGRect(x: 0.5, y: 0.5, width: 0, height: 0))
        let points = lines(of: ReceiptBracketShape(corners: point, gap: 6)).flatMap { $0 }
        #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    private func bounds(gap: CGFloat, confirmation: CGFloat = 0) -> CGRect {
        ReceiptBracketShape(corners: level, gap: gap, confirmation: confirmation)
            .path(in: view)
            .boundingRect
    }

    /// The points of each separate line in the shape.
    private func lines(of shape: ReceiptBracketShape) -> [[CGPoint]] {
        var lines: [[CGPoint]] = []
        shape.path(in: view)
            .forEach { element in
                switch element {
                case .move(let point): lines.append([point])
                case .line(let point): lines[lines.count - 1].append(point)
                default: Issue.record("Brackets are made of straight, open lines")
                }
            }
        return lines
    }
}
