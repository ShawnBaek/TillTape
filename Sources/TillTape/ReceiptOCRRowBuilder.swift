import CoreGraphics
import Foundation

/// Joins OCR lines that sit on the same printed row, so a label and its amount reach the model
/// as one line ("Total 111,000") instead of as two separate columns.
///
/// Vision returns a receipt's label column and amount column as separate observations, often all
/// labels first and all amounts after. The model then has to guess which amount belongs to
/// "Total", and in the CORD evaluation it picked a subtotal or the change for a third of the
/// receipts.
public enum ReceiptOCRRowBuilder {
    /// The printed rows, top to bottom, each read left to right.
    ///
    /// Rows follow the tilt of the text, as on the line selection screen; see
    /// ``ReceiptSelectableLine/rows(from:)``. Lines are returned unchanged, one per row, when
    /// the place of any of them is unknown.
    ///
    /// Time is O(n² log n) and space is O(n²) for n lines.
    ///
    /// - Parameter lines: OCR lines with their corners.
    /// - Returns: One string per row, its lines joined by a space.
    public static func rows(from lines: [ReceiptOCRTextLine]) -> [String] {
        let pieces = lines.enumerated()
            .compactMap { index, line in
                ReceiptSelectableLine(id: index, line: line)
            }
        guard pieces.count == lines.count else {
            return lines.map(\.text)
        }
        return ReceiptSelectableLine.rows(from: pieces).map(\.text)
    }
}
