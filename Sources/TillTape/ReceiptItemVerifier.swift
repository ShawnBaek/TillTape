import Foundation

/// Removes the lines the model listed as items although the printed rows show that nothing was
/// bought there: reductions, the heading of the item table, the quantity row of another item, and a
/// second copy of one line.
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
        let labels = rows.map(ReceiptItemQuantityVerifier.normalized)
        var reductions = rows.compactMap(reductionName)
            .reduce(into: [String: Int]()) {
                $0[ReceiptItemQuantityVerifier.normalized($1), default: 0] += 1
            }
        let headings = Set(rows.indices.filter { rules.printsColumnHeadings(rows[$0]) })
        let names = items.compactMap(\.name)
        let purchased = items.filter { item in
            let label = ReceiptItemQuantityVerifier.normalized(item.name ?? "")
            guard !label.isEmpty else { return true }
            if ReceiptItemQuantityVerifier.isQuantityRow(
                item.name ?? "",
                ofAnotherItemIn: names,
                rows: rows
            ) {
                return false
            }
            if item.price == nil, let count = reductions[label], count > 0 {
                reductions[label] = count - 1
                return false
            }
            let itemRows = labels.indices.filter { labels[$0].contains(label) }
            return itemRows.isEmpty
                || !itemRows.allSatisfy { headings.contains($0) && prints(label, in: rows[$0]) }
        }
        return removingCopies(in: purchased, total: total, labels: labels)
    }

    /// The name on a row that prints nothing but a name and one amount below zero, such as
    /// "SHOPPER -0,12 A" or "PRICE OFF 0.60-"; `nil` for every other row.
    ///
    /// The amount needs two decimals or thousands, so the whole number in "割引 -100" is not
    /// recognized: a code such as "ITEM -100" looks the same. Sizes ("- 1.5L"), ranges
    /// ("11.30 - 14.30"), dates and rows with a second amount are not reductions. A minus after
    /// the amount counts only behind two decimals, because "1,500-" is a Japanese way to print
    /// 1,500.
    static func reductionName(_ row: String) -> String? {
        let leading =
            /^(.*\S)\s+\p{Sc}?[-−–]\p{Sc}?(\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})?|\d+[.,]\d{2})(?:\s\p{L})?\s*$/
        let spaced = /^(.*\S)\s+[-−–]\s\p{Sc}?\s?(\d+[.,]\d{2})\s*$/
        let trailing = /^(.*\S)\s+\p{Sc}?(\d+[.,]\d{2})\s?[-−–]\s*$/
        guard
            let match = row.wholeMatch(of: leading) ?? row.wholeMatch(of: spaced)
                ?? row.wholeMatch(of: trailing),
            match.2.contains(where: { ("1"..."9").contains($0) }),
            !match.1.contains(/\d[.,:]\d+$/)
        else { return nil }
        return String(match.1)
    }

    /// Whether whole words of the row, and not only a part of one, spell the normalized name.
    private static func prints(_ label: String, in row: String) -> Bool {
        let words = ReceiptRules.headingWords(row).map(ReceiptItemQuantityVerifier.normalized)
        return words.indices.contains { start in
            var text = ""
            return words[start...]
                .contains { word in
                    text += word
                    return text == label
                }
        }
    }

    /// The items without the copies of a line that is printed fewer times.
    ///
    /// OCR can misread one of two equal lines, so a copy goes only when the items add up to more
    /// than the total with it and still reach the total without it. A printed discount explains a
    /// smaller excess.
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
            if copies > 0, let price = item.price, !label.isEmpty, sum - total > 0.005,
                sum - price >= total - 0.005
            {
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
