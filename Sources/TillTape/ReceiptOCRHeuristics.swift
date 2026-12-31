import Foundation

public enum ReceiptOCRDateTimeExtractor {
    public static func extractCreatedAt(from textLines: [String]) -> String? {
        let cleanedLines = textLines.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let closedTimestamp =
            cleanedLines
            .compactMap(fullTimestamp)
            .last
        {
            return closedTimestamp
        }

        guard let date = cleanedLines.compactMap(receiptDate).first else {
            return nil
        }

        let time = cleanedLines.compactMap(receiptTime).first
        let createdAt = [date, time]
            .compactMap { $0 }
            .joined(separator: "T")
        return createdAt
    }

    private static func fullTimestamp(_ line: String) -> String? {
        guard
            let range = line.range(
                of: #"\b\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}\b"#,
                options: .regularExpression
            )
        else {
            return nil
        }
        return String(line[range]).replacing(" ", with: "T")
    }

    private static func receiptDate(_ line: String) -> String? {
        let lowercasedLine = line.lowercased()
        guard lowercasedLine.hasPrefix("date:") else { return nil }
        guard
            let range = line.range(
                of: #"\b\d{4}-\d{2}-\d{2}\b"#,
                options: .regularExpression
            )
        else {
            return nil
        }
        return String(line[range])
    }

    private static func receiptTime(_ line: String) -> String? {
        let lowercasedLine = line.lowercased()
        guard lowercasedLine.hasPrefix("time:") else { return nil }
        guard
            let range = line.range(
                of: #"\b\d{2}:\d{2}:\d{2}\b"#,
                options: .regularExpression
            )
        else {
            return nil
        }
        return String(line[range])
    }
}

public enum ReceiptOCRLineItemExtractor {
    public static func extractItems(
        from textLines: [String],
        currencyCode: String? = nil
    ) -> [ReceiptModel.ReceiptItemModel] {
        let cleanedLines = textLines.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let itemNames = extractItemNames(from: cleanedLines)
        guard !itemNames.isEmpty else { return [] }

        let quantities = extractQuantities(from: cleanedLines, itemCount: itemNames.count)
        let prices = extractPrices(from: cleanedLines, itemCount: itemNames.count)
        let pricedItemNames =
            prices.count < itemNames.count
            ? Array(itemNames.prefix(prices.count))
            : itemNames
        let resolvedQuantities = resolveQuantities(
            quantities,
            prices: prices,
            subtotal: extractSubtotal(from: cleanedLines)
        )

        return pricedItemNames.enumerated()
            .map { index, name in
                ReceiptModel.ReceiptItemModel(
                    name: name,
                    price: prices[safe: index],
                    quantity: resolvedQuantities[safe: index] ?? 1,
                    currencyCode: currencyCode
                )
            }
    }

    /// Summary, tax and payment words that mark a row as something other than an item. Whole words
    /// only, so "VEGETABLE SOUP" is not mistaken for a "table" row. Receipts and OCR also join
    /// words, which whole-word matching needs spelled out.
    private static let nonItemLabels: [ReceiptLabel] = {
        let printedTerms = [
            "subtotal",
            "subtotals",
            "sub-total",
            "total",
            "totals",
            "total amount",
            "net total",
            "paid",
            "payment",
            "payments",
            "mastercard",
            "visa",
            "visa card",
            "cash",
            "cashier",
            "cashback",
            "gst",
            "tax",
            "taxes",
            "taxable",
            "service charge",
            "rounding",
            "cover",
            "covers",
            "table",
            "table no",
            "check",
            "account",
            "staff",
        ]
        let rules = ReceiptRules.shared
        return printedTerms.map(ReceiptLabel.init)
            + rules.totalLabels + rules.subtotalLabels + rules.taxLabels
    }()

    public static func isLikelyItem(_ item: ReceiptModel.ReceiptItemModel) -> Bool {
        guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines),
            !name.isEmpty
        else {
            return false
        }

        return nonItemLabels.allSatisfy { !$0.matches(name) }
    }

    /// The names printed between the line that opens the item section and the one that ends it.
    ///
    /// Without an opening line the section's start is unknown, and everything above it, such as
    /// the shop's address, the receipt number and the date, would read as items. So there are
    /// none then, and the items the model read stand.
    private static func extractItemNames(from lines: [String]) -> [String] {
        guard let endIndex = lines.firstIndex(where: isItemSectionEndLine),
            let startLineIndex = lines[..<endIndex].lastIndex(where: isItemSectionStartLine)
        else {
            return []
        }
        return lines[lines.index(after: startLineIndex)..<endIndex]
            .filter(isItemNameLine)
    }

    private static func extractQuantities(
        from lines: [String],
        itemCount: Int
    ) -> [Int] {
        guard
            let endIndex = lines.firstIndex(where: isItemSectionEndLine),
            let startLineIndex = lines[..<endIndex]
                .lastIndex(where: isItemSectionStartLine)
        else {
            return Array(repeating: 1, count: itemCount)
        }

        let quantityCandidates = lines[lines.index(after: startLineIndex)..<endIndex]
            .compactMap { line -> Int? in
                quantityValue(from: line)
            }

        if quantityCandidates.count == itemCount {
            return quantityCandidates
        }

        if quantityCandidates.count < itemCount {
            return quantityCandidates
                + Array(repeating: 1, count: itemCount - quantityCandidates.count)
        }

        return Array(repeating: 1, count: itemCount)
    }

    private static func quantityValue(from line: String) -> Int? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: #"^\d{1,2}$"#, options: .regularExpression) != nil {
            return Int(trimmed)
        }

        // Vision commonly reads the receipt quantity "2" as "T" on this printer font.
        if trimmed.uppercased() == "T" {
            return 2
        }

        return nil
    }

    private static func extractPrices(
        from lines: [String],
        itemCount: Int
    ) -> [Double] {
        guard let itemEndIndex = lines.firstIndex(where: isItemSectionEndLine) else {
            return []
        }

        let priceLines = lines[lines.index(after: itemEndIndex)...]
            .compactMap(decimalAmount)

        let itemPrices = pricesBeforeSubtotal(in: priceLines)
        if !itemPrices.isEmpty {
            return Array(itemPrices.prefix(itemCount))
        }

        return Array(priceLines.prefix(itemCount))
    }

    private static func isItemSectionStartLine(_ line: String) -> Bool {
        let lowercasedLine = line.lowercased()
        return lowercasedLine.hasPrefix("check:")
            || lowercasedLine == "account"
    }

    private static func isItemSectionEndLine(_ line: String) -> Bool {
        let lowercasedLine = line.lowercased()
        return lowercasedLine.hasPrefix("time:")
            || lowercasedLine.hasPrefix("sub-total")
            || lowercasedLine.hasPrefix("subtotal")
    }

    private static func isItemNameLine(_ line: String) -> Bool {
        guard !line.isEmpty else { return false }
        guard line.count >= 3 else { return false }
        guard decimalAmount(line) == nil else { return false }
        guard line.range(of: #"^\d{1,2}$"#, options: .regularExpression) == nil else {
            return false
        }
        guard isLikelyItem(.init(name: line, price: nil, quantity: nil)) else {
            return false
        }
        return line.rangeOfCharacter(from: .letters) != nil
    }

    private static func pricesBeforeSubtotal(in prices: [Double]) -> [Double] {
        guard prices.count > 1 else { return [] }

        var runningTotal = 0.0
        for index in prices.indices.dropLast() {
            runningTotal += prices[index]
            let nextPrice = prices[prices.index(after: index)]
            if abs(runningTotal - nextPrice) < 0.01 {
                return Array(prices[...index])
            }
        }

        return []
    }

    private static func extractSubtotal(from lines: [String]) -> Double? {
        guard
            let subtotalLabelIndex = lines.firstIndex(where: { line in
                let lowercasedLine = line.lowercased()
                return lowercasedLine.hasPrefix("sub-total")
                    || lowercasedLine.hasPrefix("subtotal")
            })
        else {
            return nil
        }

        return lines[..<subtotalLabelIndex]
            .reversed()
            .compactMap(decimalAmount)
            .first
    }

    private static func resolveQuantities(
        _ quantities: [Int],
        prices: [Double],
        subtotal: Double?
    ) -> [Int] {
        var resolved = quantities
        guard let subtotal, !prices.isEmpty else {
            return resolved
        }

        let currentTotal = zip(resolved, prices)
            .reduce(0.0) { partialResult, pair in
                partialResult + Double(pair.0) * pair.1
            }
        guard currentTotal < subtotal else {
            return resolved
        }

        let missingTotal = subtotal - currentTotal
        guard let firstPrice = prices.first,
            abs(missingTotal - firstPrice) < 0.01,
            !resolved.isEmpty
        else {
            return resolved
        }

        resolved[0] += 1
        return resolved
    }

    private static func decimalAmount(_ line: String) -> Double? {
        guard line.range(of: #"^\d+\.\d{2}$"#, options: .regularExpression) != nil
        else {
            return nil
        }
        return Double(line)
    }
}

extension Array {
    fileprivate subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
