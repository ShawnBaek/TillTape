import Foundation

/// Removes what the model added to an address although it is printed for something else: phone
/// numbers, web addresses, the time of sale, priced lines and item codes.
enum ReceiptAddressVerifier {
    /// The address without those parts, or `nil` when nothing of an address is left.
    ///
    /// An address without such a part is returned as it was read. Time is O(a + t) for a
    /// characters of the address and t characters of OCR text.
    ///
    /// - Parameters:
    ///   - address: The address as the model read it, in lines or separated by commas.
    ///   - ocrLines: The OCR lines of the receipt.
    static func correctedAddress(_ address: String, ocrLines: [String]) -> String? {
        let codeLengths = itemCodeLengths(in: ocrLines)
        var removed = false
        let lines = address.split(separator: "\n")
            .compactMap { line -> String? in
                let parts = line.split(separator: ", ")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                let kept =
                    parts.filter { !isForeign($0, codeLengths: codeLengths) }
                    .map {
                        $0.replacing(phoneNumber, with: "").trimmingCharacters(in: .whitespaces)
                    }
                    .filter { !$0.isEmpty }
                removed = removed || kept != parts
                return kept.isEmpty ? nil : kept.joined(separator: ", ")
            }
        let corrected = removed ? lines.joined(separator: "\n") : address
        return corrected.isEmpty || isBranchName(corrected) ? nil : corrected
    }

    /// A phone or fax label with at least six digits behind it, and everything after them.
    private static var phoneNumber: Regex<Substring> {
        /(?:\b(?:tel|tlf|t[ée]l[ée]phone|tel[ée]fono|phone|fax)|電話|电话|전화)[\s.:]*\(?\+?\d(?:[\s\-\/().]*\d){5,}.*$/
            .ignoresCase()
    }

    private static func isForeign(_ part: String, codeLengths: Set<Int>) -> Bool {
        if part.contains(/\bwww\b|https?:/.ignoresCase())
            || part.wholeMatch(of: /\s*\S{4,}\.[a-z]{2,3}\s*/) != nil
        {
            return true
        }
        if part.contains(/\d{1,4}[\/.\-]\d{1,2}[\/.\-]\d{2,4}/),
            part.contains(/(?:^|\s)\d{1,2}:\d{2}/)
        {
            return true
        }
        if part.contains(/\p{Sc}\s?\d+[.,]\d{2}(?!\d)/) { return true }
        return part.allSatisfy(\.isNumber) && codeLengths.contains(part.count)
    }

    /// The digit counts of the item codes the receipt prints before item names.
    ///
    /// Two lines must start with codes of the same length. Five digits or fewer are left alone,
    /// because a postal code also stands before a name ("38000 GRENOBLE").
    private static func itemCodeLengths(in ocrLines: [String]) -> Set<Int> {
        let counts = ocrLines.compactMap { $0.prefixMatch(of: /\s*(\d{6,})\s+\p{L}/)?.1.count }
            .reduce(into: [Int: Int]()) { $0[$1, default: 0] += 1 }
        return Set(counts.filter { $0.value >= 2 }.keys)
    }

    /// Whether the text is only the name of a branch, as Chinese and Japanese receipts print it
    /// ("金山店"): it ends with the character for shop and has neither a number nor a street.
    private static func isBranchName(_ text: String) -> Bool {
        text.hasSuffix("店") && !text.contains(where: \.isNumber)
            && !text.contains { "路街道巷弄町村".contains($0) }
    }
}
