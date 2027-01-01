import CoreGraphics
import Testing

@testable import TillTape

@Suite("Receipt OCR rows")
struct ReceiptOCRRowBuilderTests {
    /// A line at a row and column of a receipt, in Vision's normalized lower-left coordinates.
    private func line(_ text: String, x: CGFloat, y: CGFloat, height: CGFloat = 0.02)
        -> ReceiptOCRTextLine
    {
        ReceiptOCRTextLine(
            text: text,
            confidence: 1,
            boundingBox: CGRect(x: x, y: y, width: 0.2, height: height)
        )
    }

    @Test("A label column and an amount column become label-amount rows, top to bottom")
    func joinsColumns() {
        let rows = ReceiptOCRRowBuilder.rows(from: [
            line("Subtotal", x: 0.1, y: 0.50),
            line("Total", x: 0.1, y: 0.46),
            line("Cash", x: 0.1, y: 0.42),
            line("100,909", x: 0.7, y: 0.501),
            line("111,000", x: 0.7, y: 0.459),
            line("120,000", x: 0.7, y: 0.42),
        ])
        #expect(rows == ["Subtotal 100,909", "Total 111,000", "Cash 120,000"])
    }

    @Test("Lines most of a line height apart stay on separate rows")
    func keepsNeighbouringRowsApart() {
        let rows = ReceiptOCRRowBuilder.rows(from: [
            line("Total", x: 0.1, y: 0.50),
            line("9,000", x: 0.7, y: 0.485),
        ])
        #expect(rows == ["Total", "9,000"])
    }

    /// A line whose text climbs to the right, in Vision's normalized lower-left coordinates.
    private func tilted(_ text: String, center: CGPoint, width: CGFloat, slope: CGFloat)
        -> ReceiptOCRTextLine
    {
        let rise = slope * width / 2
        let left = center.x - width / 2
        let right = center.x + width / 2
        let corners = ReceiptQuadrilateral(
            topLeft: CGPoint(x: left, y: center.y - rise + 0.017),
            topRight: CGPoint(x: right, y: center.y + rise + 0.017),
            bottomRight: CGPoint(x: right, y: center.y + rise - 0.017),
            bottomLeft: CGPoint(x: left, y: center.y - rise - 0.017)
        )
        return ReceiptOCRTextLine(
            text: text,
            confidence: 1,
            boundingBox: CGRect(
                x: left,
                y: center.y - abs(rise) - 0.017,
                width: width,
                height: 2 * abs(rise) + 0.034
            ),
            corners: corners
        )
    }

    @Test("On a tilted receipt an amount joins its own label, not the row it is level with")
    func joinsTiltedRows() {
        let rows = ReceiptOCRRowBuilder.rows(from: [
            tilted("REF 1234", center: CGPoint(x: 0.21, y: 0.639), width: 0.30, slope: 0.06),
            tilted("Card", center: CGPoint(x: 0.49, y: 0.669), width: 0.09, slope: 0.14),
            tilted("$ 12.50", center: CGPoint(x: 0.90, y: 0.632), width: 0.19, slope: 0.17),
            tilted("Net Amount", center: CGPoint(x: 0.47, y: 0.559), width: 0.29, slope: 0.12),
            tilted("APPROVED", center: CGPoint(x: 0.47, y: 0.452), width: 0.37, slope: 0.17),
        ])
        #expect(rows == ["REF 1234 Card", "Net Amount $ 12.50", "APPROVED"])
    }

    @Test("Level text in a photo taken at an angle joins each label with its own amount")
    func joinsOffsetColumns() {
        let rows = ReceiptOCRRowBuilder.rows(from: [
            line("Subtotal", x: 0.1, y: 0.500),
            line("Tax", x: 0.1, y: 0.468),
            line("Total", x: 0.1, y: 0.400),
            line("Cash", x: 0.1, y: 0.340),
            line("100,909", x: 0.7, y: 0.484),
            line("10,091", x: 0.7, y: 0.452),
            line("111,000", x: 0.7, y: 0.384),
            line("120,000", x: 0.7, y: 0.324),
        ])
        #expect(rows == ["Subtotal 100,909", "Tax 10,091", "Total 111,000", "Cash 120,000"])
    }

    @Test("Without bounding boxes the lines are returned as they are")
    func keepsLinesWithoutBoxes() {
        let rows = ReceiptOCRRowBuilder.rows(from: [
            ReceiptOCRTextLine(text: "Total", confidence: 1),
            line("9,000", x: 0.7, y: 0.5),
        ])
        #expect(rows == ["Total", "9,000"])
    }
}
