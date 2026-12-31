import Foundation

/// A merchant address in the shape of the `Address` object of
/// [RFC 9553](https://www.rfc-editor.org/rfc/rfc9553.html#section-2.5.1) (JSContact).
///
/// ``full`` is always the address as printed. Receipts often print only part of an address, so
/// ``components`` holds just the parts that the country's rules find in it, in no given order.
/// Nothing is added that the receipt does not print.
public struct ReceiptAddress: Codable, Equatable, Sendable {
    /// The kinds of RFC 9553 section 2.5.1.2 that receipts are split into.
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case postcode
        /// The state, province or prefecture.
        case region
        /// The city or town.
        case locality
        case district
    }

    public struct Component: Codable, Equatable, Sendable {
        public let kind: Kind
        /// As printed, such as `충북` rather than `충청북도`.
        public let value: String

        public init(kind: Kind, value: String) {
            self.kind = kind
            self.value = value
        }
    }

    public let full: String
    public let components: [Component]
    /// ISO 3166-1 alpha-2, or nil when the country is unknown or has no rules yet.
    public let countryCode: String?

    /// - Parameters:
    ///   - full: The address as printed.
    ///   - country: An ISO 3166-1 alpha-2 or alpha-3 code.
    public init(full: String, country: String?, rules: ReceiptRules = .shared) {
        self.full = full
        let code = country?.uppercased()
        let rule = rules.countries.first { $0.country == code || $0.alpha3 == code }
        countryCode = rule?.country
        components = Kind.allCases.compactMap { kind in
            rule?.addressPatterns?[kind.rawValue]
                .flatMap { Self.firstGroup($0, in: full) }
                .map { Component(kind: kind, value: $0) }
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        full = try container.decode(String.self, forKey: .full)
        components = try container.decodeIfPresent([Component].self, forKey: .components) ?? []
        countryCode = try container.decodeIfPresent(String.self, forKey: .countryCode)
    }

    /// Leaves out empty `components`, which RFC 9553 does not allow.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(full, forKey: .full)
        if !components.isEmpty { try container.encode(components, forKey: .components) }
        try container.encodeIfPresent(countryCode, forKey: .countryCode)
    }

    public subscript(kind: Kind) -> String? {
        components.first { $0.kind == kind }?.value
    }

    private enum CodingKeys: String, CodingKey {
        case full, components, countryCode
    }

    private static func firstGroup(_ pattern: String, in text: String) -> String? {
        guard
            let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let match = expression.firstMatch(
                in: text,
                range: NSRange(text.startIndex..., in: text)
            ),
            match.numberOfRanges > 1,
            let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return text[range].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension ReceiptModel {
    /// ``formattedAddress`` split into standard components, or nil when none was read.
    public var address: ReceiptAddress? {
        guard let formattedAddress, !formattedAddress.isEmpty else { return nil }
        return ReceiptAddress(full: formattedAddress, country: countryCode)
    }
}
