import Foundation

/// Removes the lines the model listed as items although the printed rows show that nothing was
/// bought there: reductions, the heading of the item table, and a second copy of one line.
///
/// Every rule needs proof from the printed rows. An item whose name is on no row stays, because
/// then nothing is known about it.
enum ReceiptItemVerifier {
    /// The items without the lines the rows disprove, in the same order.
    ///
    /// Time is O(i · r) for i items and r characters of OCR text.
    ///
    /// - Parameters:
    ///   - items: The items as the model read them.
    ///   - total: The total of the receipt, or `nil` when it is unknown.
    ///   - rows: The receipt's printed rows, from ``ReceiptOCRRowBuilder``.
    ///   - rules: The words that head the columns of an item table.
    static func purchasedItems(
        _ items: [ReceiptModel.ReceiptItemModel],
        total: Double?,
        rows: [String],
        rules: ReceiptRules = .shared
    ) -> [ReceiptModel.ReceiptItemModel] {
        let printedRows = rows.map { row in
            PrintedRow(
                label: ReceiptItemQuantityVerifier.normalized(row),
                isReduction: printsReduction(row),
                isHeading: rules.printsColumnHeadings(row)
            )
        }
        let purchased = items.filter { item in
            let label = ReceiptItemQuantityVerifier.normalized(item.name ?? "")
            let itemRows = printedRows.filter { !label.isEmpty && $0.label.contains(label) }
            guard !itemRows.isEmpty else { return true }
            let isReduction = item.price == nil && itemRows.contains(where: \.isReduction)
            return !isReduction && !itemRows.allSatisfy(\.isHeading)
        }
        return removingCopies(in: purchased, total: total, labels: printedRows.map(\.label))
    }

    /// What one printed row says about the items on it.
    private struct PrintedRow {
        let label: String
        let isReduction: Bool
        let isHeading: Bool
    }

    /// Whether the row prints an amount below zero, such as "-0,12", "€-1.50" or "0.60-".
    ///
    /// A minus after the amount counts only behind two decimals: "1,500-" is a Japanese way to
    /// print 1,500. Ranges and codes such as "1-2" and "0773-0090" are not amounts.
    static func printsReduction(_ row: String) -> Bool {
        row.contains(/(?:^|[\s\p{Sc}])[-−–]\s?\p{Sc}?\s?\d+(?:[.,]\d+)+/)
            || row.contains(/\d[.,]\d{2}\s?[-−–](?![\d\p{L}])/)
    }

    /// The items without the copies of a line that is printed fewer times.
    ///
    /// OCR can misread one of two equal lines, so a copy goes only when the items also add up to
    /// more than the total.
    private static func removingCopies(
        in items: [ReceiptModel.ReceiptItemModel],
        total: Double?,
        labels: [String]
    ) -> [ReceiptModel.ReceiptItemModel] {
        guard let total, total > 0 else { return items }
        var sum = items.reduce(0) { $0 + ($1.price ?? 0) }
        var kept = [ReceiptModel.ReceiptItemModel]()
        for item in items {
            let label = ReceiptItemQuantityVerifier.normalized(item.name ?? "")
            let copies = kept.count { $0 == item }
            if copies > 0, let price = item.price, !label.isEmpty, sum - total > 0.005 {
                let printed = labels.reduce(0) { $0 + $1.ranges(of: label).count }
                if printed > 0, copies >= printed {
                    sum -= price
                    continue
                }
            }
            kept.append(item)
        }
        return kept
    }
}
