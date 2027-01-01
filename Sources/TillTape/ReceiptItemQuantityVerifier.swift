import Foundation

/// Checks an item's quantity against the arithmetic its receipt row prints.
///
/// The model reads the unit price, quantity and line price columns of a row, and on the Korean
/// evaluation receipts it took a digit of the unit price for the quantity (1 read as 2). A row
/// that prints all three proves its own quantity: unit price times quantity is the line price.
/// When exactly one quantity fits the numbers on the item's row, that quantity is used.
public enum ReceiptItemQuantityVerifier {
    /// The quantity the item's row proves, or `nil` when the rows prove none or more than one.
    ///
    /// The item's row is a row that contains the item name and prints the item's `price`. Only
    /// when no row with the name prints the price, the numbers are taken from the row after the
    /// name, as some receipts print the name on one row and the numbers on the next. The three
    /// numbers always come from one row, so a neighbouring item's quantity is never used:
    /// "1 Pizza 20.00" above "2 Coke 10.00" proves nothing for the pizza.
    ///
    /// A quantity fits when the row prints it as a whole number from 1 to 999 without a leading
    /// zero, next to a unit price and a line price whose product matches, and one of the two
    /// prices is the item's `price`. A row that prints the item's price twice proves a quantity
    /// of one without printing it, as OCR often drops a lone "1" between the two prices; this
    /// holds only when the row prints no quantity above one and no multiple of the price.
    ///
    /// Every row used must prove the same quantity. A row that proves nothing, or another one,
    /// leaves the model's quantity alone: the name may be part of a longer name ("COKE" in
    /// "DIET COKE"), or the item may be on the receipt twice.
    ///
    /// Time is O(r + k^3) for r characters of OCR text and k numbers on the item's rows; a row
    /// prints a handful of numbers.
    ///
    /// - Parameters:
    ///   - name: The item name the model read.
    ///   - price: The item price the model read.
    ///   - rows: The receipt's printed rows, from ``ReceiptOCRRowBuilder``.
    public static func printedQuantity(name: String, price: Double, rows: [String]) -> Int? {
        let label = normalized(name)
        guard label.count >= 3, price > 0, price <= ReceiptTotalVerifier.largestAmount else {
            return nil
        }
        let priceKey = ReceiptTotalVerifier.key(price)
        let nameRowIndexes = rows.indices.filter { normalized(rows[$0]).contains(label) }
        let priceRows = nameRowIndexes.map { numbers(in: rows[$0]) }
            .filter { numbers in numbers.contains { $0.key == priceKey } }
        let numberRows =
            priceRows.isEmpty
            ? nameRowIndexes.filter { $0 + 1 < rows.count }.map { numbers(in: rows[$0 + 1]) }
            : priceRows
        let proved = Set(numberRows.map { quantities(in: $0, priceKey: priceKey) })
        guard proved.count == 1, let quantities = proved.first, quantities.count == 1 else {
            return nil
        }
        return quantities.first
    }

    /// The quantity column the model copied into item names ("4 AMBUSH DBL CHS" with quantity
    /// one), as a name without the number and the number as the quantity.
    ///
    /// A leading whole number from 1 to 99, without a leading zero and followed by a space and a
    /// letter, is a quantity only when at least two names start with one, so a name such as
    /// "7 Up" on its own is left alone. At least one of the numbers must be from 1 to 9: a
    /// quantity column almost always has a small number, while menu codes ("11 Latte",
    /// "21 Es Teh") do not, and three digits ("101 Nasi") never count.
    ///
    /// - Parameter names: The item names in printed order.
    /// - Returns: One entry per name: the name and quantity, or `nil` to keep the name as read.
    public static func leadingQuantities(in names: [String]) -> [(name: String, quantity: Int)?] {
        let split = names.map { name -> (name: String, quantity: Int)? in
            guard let match = name.wholeMatch(of: /([1-9]\d?)\s+(\p{L}.*)/),
                let quantity = Int(match.output.1)
            else { return nil }
            return (String(match.output.2), quantity)
        }
        let numbers = split.compactMap { $0?.quantity }
        let hasSmallNumber = numbers.contains { $0 <= 9 }
        return numbers.count >= 2 && hasSmallNumber ? split : names.map { _ in nil }
    }

    /// Whether a quantity is only the start of the item's price, such as 75 for a price of
    /// 75,000 that the rows never print as a separate number.
    ///
    /// The model read "SUL LUNG TANG 75,000" with a quantity of 75. A quantity above one whose
    /// price is that quantity times a power of ten of at least a thousand, and that no row with
    /// the item name, nor the row after it, prints on its own, came from the price. When no row
    /// has the item name, nothing is known and the quantity stands.
    ///
    /// - Parameters:
    ///   - quantity: The quantity the model read.
    ///   - name: The item name as the model read it.
    ///   - price: The item's price as the model read it.
    ///   - rows: The printed rows of the receipt.
    public static func isPriceFragment(
        quantity: Int,
        name: String,
        price: Double,
        rows: [String]
    ) -> Bool {
        guard quantity > 1, price > 0, price <= ReceiptTotalVerifier.largestAmount else {
            return false
        }
        var scale = 1000
        var isFragment = false
        while scale <= 1_000_000_000, !isFragment {
            isFragment = Double(quantity) * Double(scale) == price
            scale *= 10
        }
        guard isFragment else { return false }
        let label = normalized(name)
        let nameRowIndexes = rows.indices.filter { normalized(rows[$0]).contains(label) }
        guard label.count >= 3, !nameRowIndexes.isEmpty else { return false }
        let nearRows = Set(nameRowIndexes + nameRowIndexes.map { $0 + 1 })
            .filter { $0 < rows.count }
        return !nearRows.contains { index in
            numbers(in: rows[index]).contains { $0.quantity == quantity }
        }
    }

    /// Whether the rows prove that a quantity above one was read from something else.
    ///
    /// The model read tax rates, sizes, codes, prices and numbers of other lines as quantities.
    /// The quantity is dropped only when its digits are on the item's rows as nothing but those,
    /// or not at all. Any other print of it keeps it, in whatever form the receipt writes counts.
    /// Nothing is known when no row has the name, and as many rows with the name are a count too.
    /// A quantity above 999 is always a code or a part of the price.
    ///
    /// - Parameters:
    ///   - quantity: The quantity the model read.
    ///   - name: The item name as the model read it.
    ///   - price: The item's price as the model read it.
    ///   - rows: The printed rows of the receipt.
    static func isUnprinted(quantity: Int, name: String, price: Double?, rows: [String]) -> Bool {
        guard quantity > 1 else { return false }
        guard quantity <= 999 else { return true }
        let label = normalized(name)
        guard label.count >= 3, (0...ReceiptTotalVerifier.largestAmount).contains(price ?? 0)
        else { return false }
        let nameRows = rows.indices.filter { normalized(rows[$0]).contains(label) }
        guard !nameRows.isEmpty, nameRows.count < quantity, !isCount(quantity, in: name) else {
            return false
        }
        return !nameRows.contains { index in
            let beside = rowsBeside(index, in: rows)
                .filter { besideIndex in
                    guard let counted = CountedPrice(rows[besideIndex]) else { return true }
                    return counted.belongs(
                        toItemAt: index,
                        price: price,
                        owner: owner(ofRowAt: besideIndex, in: rows)
                    )
                }
            let nameRow = rows[index].replacingOccurrences(of: name, with: " ")
            return prints(quantity, in: [nameRow] + beside.map { rows[$0] }, besides: price)
        }
    }

    /// The rows that can hold the numbers of the item on a row: the one above, the one below, and
    /// the one after that when only a barcode is between them.
    private static func rowsBeside(_ index: Int, in rows: [String]) -> [Int] {
        var beside = [index - 1, index + 1]
        if index + 1 < rows.count, !rows[index + 1].contains(where: \.isLetter) {
            beside.append(index + 2)
        }
        return beside.filter(rows.indices.contains)
    }

    /// Whether the name has the quantity as its first or second word or at its end, with or
    /// without a counter: "x2 Coke", "A 2 Double Mint", "Latte (2)", "라면x2", "Samosa 2pcs".
    private static func isCount(_ quantity: Int, in name: String) -> Bool {
        let start =
            /\s*\(?[xX×]?\s?(\d+)(?:[xX×]|[\p{Han}\p{Hangul}]{1,2}|pcs?|ea|stk)?\)?(?:\s.*)?/
            .ignoresCase()
        let secondWord = /\s*\S+\s+(\d+)[xX×]?(?:\s.*)?/
        let end =
            /(?:^|[^\d.,A-Za-z]|[xX×])(\d+)\s?(?:[\p{Han}\p{Hangul}]{1,2}|pcs?|ea|stk|[xX×])?\)?\s*$/
            .ignoresCase()
        let counts = [
            name.wholeMatch(of: start)?.1, name.wholeMatch(of: secondWord)?.1,
            name.firstMatch(of: end)?.1,
        ]
        return counts.contains { $0.flatMap { Int($0) } == quantity }
    }

    /// The quantity on a row of its own beside the item, such as "3 x 1.09" under
    /// "Broccoli 3.27", or `nil` when no such row belongs to the item.
    ///
    /// Receipts print that row above or below the item. It belongs to the one neighbouring row
    /// that prints quantity times unit price, so the amounts decide and not the order. That
    /// amount must be the item's price, so "YOGURT" takes nothing from "YOGURT STRAWB".
    static func quantityBeside(name: String, price: Double, rows: [String]) -> Int? {
        let label = normalized(name)
        guard label.count >= 3, price > 0, price <= ReceiptTotalVerifier.largestAmount else {
            return nil
        }
        let priceKey = ReceiptTotalVerifier.key(price)
        let quantities = rows.indices.compactMap { index -> Int? in
            guard let counted = CountedPrice(rows[index]), counted.lineKeys.contains(priceKey),
                let owner = owner(ofRowAt: index, in: rows),
                normalized(rows[owner]).contains(label)
            else { return nil }
            return counted.quantity
        }
        return Set(quantities).count == 1 ? quantities.first : nil
    }

    /// Whether the name is only a quantity row ("2 @ $1.99") that belongs to another of the items.
    static func isQuantityRow(_ name: String, ofAnotherItemIn names: [String], rows: [String])
        -> Bool
    {
        guard CountedPrice(name) != nil else { return false }
        let label = normalized(name)
        return rows.indices.contains { index in
            guard normalized(rows[index]) == label, let owner = owner(ofRowAt: index, in: rows)
            else { return false }
            let ownerLabel = normalized(rows[owner])
            return names.contains { other in
                CountedPrice(other) == nil && normalized(other).count >= 3
                    && ownerLabel.contains(normalized(other))
            }
        }
    }

    /// The name and the count that Chinese receipts print behind it ("烤肉 /1份"), or `nil`, also
    /// for a part of a portion ("0.5份", "1/2份").
    static func portionCount(in name: String) -> (name: String, quantity: Int)? {
        guard let match = name.wholeMatch(of: /(.*\p{L}.*?)\s*\/?\s*(\d{1,3})\s?份\s*/),
            let quantity = Int(match.2), quantity > 0,
            !name.contains(/\d\s?[.,\/]\s?\d+\s?份\s*$/)
        else { return nil }
        return (String(match.1), quantity)
    }

    /// A row that prints only a quantity and a unit price.
    private struct CountedPrice {
        let quantity: Int
        /// The unit price in hundredths. "2,190" is 2.19 or 2190, so there can be two readings.
        let unitKeys: [Int]
        var lineKeys: [Int] { unitKeys.map { $0 * quantity } }

        init?(_ row: String) {
            let pattern =
                /\s*(\d{1,3})(?:[.,]0{1,3})?\s*[xX×@]\s*\p{Sc}?\s*(\d+(?:[.,]\d{3})*(?:[.,]\d{1,3})?)\s*(?:\p{Sc}|[A-Z]{3})?\s*/
            guard let match = row.wholeMatch(of: pattern), let quantity = Int(match.1),
                quantity > 0
            else { return nil }
            let token = String(match.2)
            let amounts = [
                ReceiptTotalVerifier.amount(token),
                token.wholeMatch(of: /\d+[.,]\d{3}/) == nil
                    ? nil : Double(token.replacing(",", with: ".")),
            ]
            let keys = amounts.compactMap { $0 }
                .filter { $0 > 0 && $0 <= ReceiptTotalVerifier.largestAmount / 1000 }
                .map(ReceiptTotalVerifier.key)
            guard !keys.isEmpty else { return nil }
            self.quantity = quantity
            unitKeys = keys
        }

        /// Whether the row can count the item beside it: the unit price is the item's price, or
        /// the amount is and no other row prints that amount.
        func belongs(toItemAt index: Int, price: Double?, owner: Int?) -> Bool {
            guard let price else { return (owner ?? index) == index }
            let key = ReceiptTotalVerifier.key(price)
            return unitKeys.contains(key) || lineKeys.contains(key) && (owner ?? index) == index
        }
    }

    /// The one row beside a ``CountedPrice`` row that has a name and prints its quantity times its
    /// unit price.
    private static func owner(ofRowAt index: Int, in rows: [String]) -> Int? {
        guard let lineKeys = CountedPrice(rows[index])?.lineKeys else { return nil }
        let owners = [index - 1, index + 1].filter(rows.indices.contains)
            .filter { neighbor in
                CountedPrice(rows[neighbor]) == nil && rows[neighbor].contains(where: \.isLetter)
                    && numbers(in: rows[neighbor]).contains { lineKeys.contains($0.key) }
            }
        return owners.count == 1 ? owners.first : nil
    }

    /// Whether the rows of an item print the quantity as anything but a rate ("10%"), a size
    /// ("500ml"), a code ("T2"), a part of a longer number, or the price.
    ///
    /// Zeros around it do not count ("02", "2.000"). When the price has the same value, "2.00" is
    /// the price, and a plain "2" is the price only when nothing else prints it.
    private static func prints(_ quantity: Int, in rows: [String], besides price: Double?) -> Bool {
        let size =
            /\d+(?:[.,]\d+)?(?:\s?(?:g|gr|kg|ml|cl|oz|lb|cm|mm)|[lu])\b(?!&)/.ignoresCase()
        let code = /\b[A-WYZa-wyz]\d+/
        let number = /(?:^|[^\d.,])0*(\d{1,3})([.,]0{1,3})?(?!\d|[.,]\d|\s?%)/
        let prints = rows.flatMap { row in
            (row.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? row)
                .replacing(size, with: " ").replacing(code, with: " ").matches(of: number)
                .filter { Int($0.1) == quantity }
        }
        guard price == Double(quantity) else { return !prints.isEmpty }
        let prices = prints.count { $0.2?.count == 3 }
        return prints.count - prices > (prices == 0 ? 1 : 0)
    }

    /// One number printed on a row.
    private struct Number {
        /// The amount in hundredths.
        let key: Int
        /// The number as a quantity, when it is printed as one.
        let quantity: Int?
    }

    /// The numbers a row prints, without whole numbers that start with a zero, which are indexes
    /// and codes, and without percentages: a 10% rate beside its amount would read as ten of
    /// them. A thousands group that OCR set apart with a space ("2, 990") is
    /// read as one number.
    private static func numbers(in row: String) -> [Number] {
        let joined = ReceiptTotalVerifier.joiningThousands(row)
        return joined.matches(of: /\d+(?:[.,]\d+)*(?![.,]?\d|\s?%)/)
            .compactMap { match in
                let token = String(match.output)
                let isWhole = token.allSatisfy(\.isNumber)
                guard !(isWhole && token.count > 1 && token.hasPrefix("0")) else { return nil }
                guard let amount = ReceiptTotalVerifier.amount(token), amount > 0 else {
                    return nil
                }
                let isQuantity =
                    token.count <= 3 && !token.hasPrefix("0") && token.allSatisfy(\.isNumber)
                return Number(
                    key: ReceiptTotalVerifier.key(amount),
                    quantity: isQuantity ? Int(token) : nil
                )
            }
    }

    /// Every quantity on the row that has a unit price and a line price at other positions,
    /// where unit price × quantity = line price and one of the two is the item's price; and one
    /// when the item's price is on the row twice, printed as a price, with no quantity above
    /// one and no multiple of the price beside it.
    private static func quantities(in numbers: [Number], priceKey: Int) -> Set<Int> {
        var quantities = Set<Int>()
        let priceCopies = numbers.count { $0.key == priceKey && $0.quantity == nil }
        let hasLargerQuantity = numbers.contains { ($0.quantity ?? 1) > 1 }
        let hasMultipleOfPrice = numbers.contains {
            $0.key > priceKey && $0.key.isMultiple(of: priceKey)
        }
        if priceCopies >= 2, !hasLargerQuantity, !hasMultipleOfPrice {
            quantities.insert(1)
        }
        for (quantityIndex, number) in numbers.enumerated() {
            guard let quantity = number.quantity else { continue }
            for (unitIndex, unit) in numbers.enumerated() where unitIndex != quantityIndex {
                for (lineIndex, line) in numbers.enumerated()
                where lineIndex != quantityIndex && lineIndex != unitIndex {
                    if unit.key * quantity == line.key,
                        unit.key == priceKey || line.key == priceKey
                    {
                        quantities.insert(quantity)
                    }
                }
            }
        }
        return quantities
    }

    /// Upper-cased letters and digits only, so spacing and punctuation do not count.
    static func normalized(_ text: String) -> String {
        String(
            text.uppercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)
                .map(Character.init)
        )
    }
}
