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

    @Test("Confirming closes in on the paper")
    func squeeze() {
        let attached = bounds(gap: 6)
        let closed = bounds(gap: 6, squeeze: 1)
        #expect(attached.contains(closed))
        #expect(attached.width - closed.width > 5)
    }

    @Test("Each bracket is open, with its arms on the edges of tilted paper")
    func tiltedPaper() throws {
        let tilted = ReceiptQuadrilateral(
            topLeft: CGPoint(x: 0.3, y: 0.9),
            topRight: CGPoint(x: 0.9, y: 0.7),
            bottomRight: CGPoint(x: 0.7, y: 0.1),
            bottomLeft: CGPoint(x: 0.1, y: 0.3)
        )
        let brackets = lines(of: ReceiptBracketShape(corners: tilted, gap: 0))
        #expect(brackets.count == 4)
        let corners = tilted.points(in: view)
        for (index, bracket) in brackets.enumerated() {
            try #require(bracket.count == 3)
            let corner = corners[index]
            #expect(distance(bracket[1], corner) < 0.001)
            let neighbors = [corners[(index + 3) % 4], corners[(index + 1) % 4]]
            for (end, neighbor) in zip([bracket[0], bracket[2]], neighbors) {
                // A point on the edge adds nothing to the distance between its ends.
                let detour = distance(corner, end) + distance(end, neighbor)
                #expect(abs(detour - distance(corner, neighbor)) < 0.001)
                #expect(distance(corner, end) > 10)
            }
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

    private func distance(_ first: CGPoint, _ second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func bounds(gap: CGFloat, squeeze: CGFloat = 0) -> CGRect {
        ReceiptBracketShape(corners: level, gap: gap, squeeze: squeeze)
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
