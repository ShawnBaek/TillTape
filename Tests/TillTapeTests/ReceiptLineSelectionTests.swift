import CoreGraphics
import Testing

@testable import TillTape

@Suite("Receipt Line Selection Tests")
struct ReceiptLineSelectionTests {
    /// Three straight lines stacked down a square image.
    private let lines: [ReceiptSelectableLine] = (0..<3)
        .map { index in
            let top = 0.1 + CGFloat(index) * 0.2
            return ReceiptSelectableLine(
                id: index,
                text: "Line \(index)",
                topLeft: CGPoint(x: 0.1, y: top),
                topRight: CGPoint(x: 0.9, y: top),
                bottomRight: CGPoint(x: 0.9, y: top + 0.1),
                bottomLeft: CGPoint(x: 0.1, y: top + 0.1)
            )
        }
    private let rect = CGRect(x: 0, y: 0, width: 100, height: 100)

    // MARK: - Selection

    @Test("Tap toggles a line on and off")
    func toggle() {
        var selection = ReceiptLineSelection()
        selection.toggle(1)
        #expect(selection.isSelected(1))
        selection.toggle(1)
        #expect(selection.isEmpty)
    }

    @Test("A swipe highlights every line it crosses when it lifts")
    func swipeHighlights() {
        var selection = ReceiptLineSelection()
        selection.beginStroke(on: 0, progress: 0.2)
        selection.moveStroke(to: 1, progress: 0.5)
        #expect(selection.isSelected(0))
        #expect(!selection.isSelected(1))
        selection.endStroke()
        #expect(selection.orderedLineIDs(in: lines) == [0, 1])
        #expect(selection.activeStroke == nil)
    }

    @Test("A swipe that starts on a highlighted line erases")
    func swipeErases() {
        var selection = ReceiptLineSelection()
        selection.toggle(0)
        selection.toggle(1)
        selection.beginStroke(on: 0, progress: 0)
        #expect(selection.activeStroke?.isErasing == true)
        selection.moveStroke(to: 1, progress: 1)
        selection.endStroke()
        #expect(selection.isEmpty)
    }

    @Test("A cancelled swipe changes nothing")
    func cancelledSwipe() {
        var selection = ReceiptLineSelection()
        selection.beginStroke(on: 2, progress: 0.5)
        selection.cancelStroke()
        #expect(selection.isEmpty)
    }

    @Test("A Pencil box highlights the lines whose centers it covers")
    func pencilBox() {
        var selection = ReceiptLineSelection()
        selection.select(
            linesIn: CGRect(x: 0.95, y: 0.95, width: -0.9, height: -0.7),
            from: lines
        )
        #expect(selection.orderedLineIDs(in: lines) == [1, 2])
    }

    @Test("Selected lines come back in reading order")
    func readingOrder() {
        var selection = ReceiptLineSelection()
        selection.toggle(2)
        selection.toggle(0)
        #expect(selection.orderedLineIDs(in: lines) == [0, 2])
    }

    @Test("A name and its price on one printed row become one line")
    func groupsRows() {
        func piece(_ id: Int, _ text: String, x: CGFloat, width: CGFloat, top: CGFloat)
            -> ReceiptSelectableLine
        {
            ReceiptSelectableLine(
                id: id,
                text: text,
                topLeft: CGPoint(x: x, y: top),
                topRight: CGPoint(x: x + width, y: top),
                bottomRight: CGPoint(x: x + width, y: top + 0.04),
                bottomLeft: CGPoint(x: x, y: top + 0.04)
            )
        }
        let rows = ReceiptSelectableLine.rows(from: [
            piece(0, "$11.00", x: 0.7, width: 0.2, top: 0.302),
            piece(1, "Flat White x2", x: 0.1, width: 0.4, top: 0.3),
            piece(2, "TOTAL", x: 0.1, width: 0.2, top: 0.5),
        ])

        #expect(rows.map(\.text) == ["Flat White x2 $11.00", "TOTAL"])
        #expect(rows.map(\.id) == [0, 1])
        #expect(rows[0].textLineIDs == [1, 0])
        #expect(rows[0].topLeft == CGPoint(x: 0.1, y: 0.3))
        #expect(abs(rows[0].topRight.x - 0.9) < 0.0001)
        #expect(rows[0].topRight.y == 0.302)

        var selection = ReceiptLineSelection()
        selection.toggle(0)
        #expect(selection.textLineIDs(in: rows) == [1, 0])
    }

    @Test(
        "Lines read from a rotated copy land back on the photo as taken",
        arguments: [90, 180, 270]
    )
    func unrotatesOCRCoordinates(degrees: Int) {
        // A point drawn at (0.2, 0.1) on the photo, then rotated clockwise
        // by `degrees` the way ReceiptOCRReader rotates for its retries.
        let original = CGPoint(x: 0.2, y: 0.1)
        let rotated: CGPoint =
            switch degrees {
            case 90: CGPoint(x: 1 - original.y, y: original.x)
            case 180: CGPoint(x: 1 - original.x, y: 1 - original.y)
            default: CGPoint(x: original.y, y: 1 - original.x)
            }
        let line = ReceiptSelectableLine(
            id: 4,
            text: "TOTAL",
            topLeft: rotated,
            topRight: rotated,
            bottomRight: rotated,
            bottomLeft: rotated,
            textLineIDs: [7]
        )

        let mapped = line.unrotated(from: degrees)

        #expect(abs(mapped.topLeft.x - original.x) < 0.0001)
        #expect(abs(mapped.topLeft.y - original.y) < 0.0001)
        #expect(mapped.textLineIDs == [7])
        #expect(line.unrotated(from: 0) == line)
    }

    // MARK: - Geometry

    @Test("Hit testing allows some room above and below a line")
    func hitTesting() {
        let line = lines[0]
        #expect(line.contains(CGPoint(x: 50, y: 15), in: rect))
        #expect(line.contains(CGPoint(x: 50, y: 7), in: rect))
        #expect(!line.contains(CGPoint(x: 50, y: 40), in: rect))
        #expect(!line.contains(CGPoint(x: 95, y: 15), in: rect))
    }

    @Test("Progress runs from the leading to the trailing edge")
    func progress() {
        let line = lines[0]
        #expect(line.progress(of: CGPoint(x: 10, y: 15), in: rect) == 0)
        #expect(line.progress(of: CGPoint(x: 50, y: 15), in: rect) == 0.5)
        #expect(line.progress(of: CGPoint(x: 99, y: 15), in: rect) == 1)
    }

    @Test("A partial highlight keeps the leading part of the line")
    func partialPath() {
        let bounds = lines[0].path(in: rect, progress: 0.5).boundingBoxOfPath
        #expect(abs(bounds.minX - 10) < 0.001)
        #expect(abs(bounds.maxX - 50) < 0.001)
    }

    // MARK: - OCR

    @Test("Only the highlighted lines reach the analyzer")
    func keepsHighlightedLines() async throws {
        let result = try await ReceiptOCRReader()
            .requestBestOCR(
                ReceiptDrawing.english(),
                recognitionLevel: .accurate
            )
        let selectable = result.selectableLines
        let total = try #require(
            selectable.first { $0.text.uppercased().contains("TOTAL") }
        )
        #expect(total.text.contains("32.08"))
        let card = selectable.first { $0.text.contains("1234") }

        var selection = ReceiptLineSelection()
        selection.toggle(total.id)
        let kept = result.keepingLines(selection.textLineIDs(in: selectable))

        #expect(kept.textLines.count == total.textLineIDs.count)
        #expect(
            Set(kept.recognizedText)
                == Set(total.textLineIDs.map { result.recognizedText[$0] })
        )
        if let card {
            #expect(!kept.recognizedText.contains(card.text))
        }
    }

    @Test("With nothing highlighted the whole receipt is analyzed")
    func keepsEverythingWhenEmpty() async throws {
        let result = try await ReceiptOCRReader()
            .requestBestOCR(
                ReceiptDrawing.english(),
                recognitionLevel: .accurate
            )
        let kept = result.keepingLines([])
        #expect(kept.recognizedText == result.recognizedText)
    }
}
