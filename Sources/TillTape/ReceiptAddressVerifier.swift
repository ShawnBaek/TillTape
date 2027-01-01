import Foundation

/// Removes what the model added to an address although it is printed for something else: phone
/// numbers, web addresses, the time of sale, priced lines, item codes and the company's name.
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
        let codes = itemCodes(in: ocrLines)
        var removed = false
        let lines = address.split(separator: "\n")
            .compactMap { line -> String? in
                let parts = line.split(separator: ", ")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                let kept = parts.filter { !codes.contains($0) }.map(removingForeignText)
                    .filter { !$0.isEmpty }
                removed = removed || kept != parts
                return kept.isEmpty ? nil : kept.joined(separator: ", ")
            }
        let text = removed ? lines.joined(separator: "\n") : address
        let corrected = removingCompanyName(from: text)
        return corrected.isEmpty || isBranchName(corrected) ? nil : corrected
    }

    /// The part without web addresses, phone numbers, and a date with time and what follows it.
    /// Nothing is left of a priced line.
    private static func removingForeignText(_ part: String) -> String {
        if part.contains(/\p{Sc}\s?\d+[.,]\d{2}(?!\d)/)
            || part.contains(/^(?:www[\s.]|https?:)/.ignoresCase())
            || part.wholeMatch(of: /[^\s.]{4,}\.[a-z]{2,3}/.ignoresCase()) != nil
        {
            return ""
        }
        let saleTime = /\d{1,4}[\/.\-]\d{1,2}[\/.\-]\d{2,4}\s+\d{1,2}:\d{2}.*$/
        let webAddress = /\s(?:www\.|https?:)\S+/.ignoresCase()
        let text = part.replacing(saleTime, with: "").replacing(webAddress, with: "")
        return removingPhoneNumber(from: text).trimmingCharacters(in: .whitespaces)
    }

    /// The address without a company's registered name in front of it
    /// ("Muster GmbH & Co. KG, Hauptstraße 5, 10115 Berlin").
    ///
    /// The name ends with its legal form and has no digit, and a digit must follow in the rest, as
    /// in a house number or postal code.
    private static func removingCompanyName(from address: String) -> String {
        let companyName =
            /[^\d,\n]*\s(?:GmbH|KG|AG|Ltd|Limited|Sdn\.? Bhd|S\.?p\.?A|S\.?r\.?l|SARL|S\.L|Inc|LLC)\.?\s*[,\n]\s*/
            .ignoresCase()
        guard let match = address.prefixMatch(of: companyName) else { return address }
        let rest = address[match.range.upperBound...]
        return rest.contains(where: \.isNumber) ? String(rest) : address
    }

    /// The part without a phone or fax label and the number of at least six digits behind it,
    /// nor a second label without a number at its end.
    ///
    /// A word of Latin letters behind the number may belong to a postal code that stands right
    /// after it ("Tel: 01 42 60 12 34 75001 Paris"), so such a part stays as it is.
    private static func removingPhoneNumber(from part: String) -> String {
        let phoneNumber =
            /(?:\b(?:tel|tlf|t[ée]l[ée]phone|tel[ée]fono|phone|fax)|電話|电话|전화)[\s.:]*\(?\+?\d(?:[\s\-\/().]*\d){5,}(?:\s+(?:tel|phone|fax)[\s.:]*$)?/
            .ignoresCase()
        guard let match = part.firstMatch(of: phoneNumber),
            part[match.range.upperBound...].prefixMatch(of: /\s*[A-Za-zÀ-ÿ]/) == nil
        else { return part }
        return part.replacingCharacters(in: match.range, with: "")
    }

    /// The codes of six digits or more that the receipt prints before item names.
    ///
    /// At least two lines must start with a code of the same length, because a postal code can
    /// also stand before a name ("768794 SINGAPORE").
    private static func itemCodes(in ocrLines: [String]) -> Set<String> {
        let codes = ocrLines.compactMap { $0.prefixMatch(of: /\s*(\d{6,})\s+\p{L}/) }
            .map { String($0.1) }
        return Set(Dictionary(grouping: codes, by: \.count).values.filter { $0.count > 1 }.joined())
    }

    /// Whether the text is only the name of a branch, as Chinese and Japanese receipts print it
    /// ("金山店"): it ends with the character for shop and names no number, street or district.
    private static func isBranchName(_ text: String) -> Bool {
        text.hasSuffix("店") && !text.contains(/\d/)
            && !text.contains { "路街道巷弄町村市区區县縣県府省".contains($0) }
    }
}
