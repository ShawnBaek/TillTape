import Foundation
import FoundationModels

/// The receipt fields the on-device model generates with guided generation, so the model fills
/// a Swift value instead of writing JSON text for the app to parse.
///
/// The model generates the properties in declaration order. ``ReceiptReadingEventEmitter``
/// relies on that order to tell when a streamed field is finished.
///
/// No property is optional. The on-device model leaves optional properties out of its answer:
/// in the receipt evaluation it skipped every optional field in 56 of 60 answers, the total
/// included, while it still filled `items` and `hasReliableTotal`. So a missing value is
/// generated as `0` or an empty string, and ``ReceiptReadingEventEmitter`` reads those as "not
/// on the receipt".
@Generable(
    description:
        "Fields read from one receipt. Use 0 for a missing amount and an empty string for missing text; never invent a value the receipt does not show."
)
struct ReceiptReading {
    /// Generated first, so the model commits to the line it read before it writes the amount (as
    /// in Apple's multimodal evaluation sample, where `reasoning` comes before `category`).
    @Guide(
        description:
            "The receipt line with the final paid total label and its amount, copied exactly as printed, such as TOTAL 60.000. Never a count of items or quantity, such as TOTAL ITEMS 1 or TOTAL QTY 3. Empty only when the receipt has no such line."
    )
    var totalLine: String

    @Guide(
        description:
            "The amount on totalLine as a plain number: after tax and discounts, not a subtotal, tax, cash received, change, balance or points. A dot or comma before three digits groups thousands, so 60.000 is 60000. 0 only when totalLine is empty."
    )
    var totalPrice: Double

    @Guide(
        description:
            "ISO 4217 currency code of the total, from the currency code, symbol or name the receipt prints, such as USD, ₩, 원 or Rp. Empty when the receipt prints none: never guess it from the address, the language or the merchant name."
    )
    var currencyCode: String

    /// Generated with the total, so the app knows the country when the total arrives and can
    /// show the country's currency at once when the receipt prints none.
    @Guide(
        description:
            "ISO 3166-1 alpha-3 country code of the merchant, from the address, phone number or language the receipt prints. Empty when unknown."
    )
    var countryCode: String

    @Guide(description: "The tip amount, only when the receipt prints one. 0 otherwise.")
    var tip: Double

    @Guide(description: "The merchant name, in the receipt language. Empty when not printed.")
    var merchantName: String

    @Guide(description: "The merchant address, in the receipt language. Empty when not printed.")
    var formattedAddress: String

    @Guide(
        description:
            "The purchase date, with the time when printed, as an ISO 8601 string. Empty when not printed."
    )
    var createdAt: String

    var category: Category

    @Guide(
        description:
            "Purchased lines in printed order. No subtotal, service charge, GST, tax, rounding, cover, table, payment or total lines."
    )
    var items: [Item]

    @Guide(description: "Short receipt notes. Empty when there are none.")
    var notes: String

    @Guide(description: "True only when the receipt shows an explicit final paid total.")
    var hasReliableTotal: Bool

    @Generable
    enum Category {
        case restaurant
        case grocery
        case retail
        case transportation
        case entertainment
        case accommodation
        case other

        /// The category name the app stores.
        var name: String {
            switch self {
            case .restaurant: "restaurant"
            case .grocery: "grocery"
            case .retail: "retail"
            case .transportation: "transportation"
            case .entertainment: "entertainment"
            case .accommodation: "accommodation"
            case .other: "other"
            }
        }
    }

    /// One purchased line.
    @Generable
    struct Item {
        @Guide(description: "The item name as printed, in the receipt language.")
        var name: String

        @Guide(description: "The line price as printed. 0 when no price is printed.")
        var price: Double

        @Guide(description: "The quantity as printed. 0 when no quantity is printed.")
        var quantity: Int

        @Guide(
            description:
                "ISO 4217 currency code, only when it differs from the total's. Empty otherwise."
        )
        var currencyCode: String
    }
}

/// Turns streamed ``ReceiptReading`` snapshots into the ``ReceiptExtractionEvent`` values the app
/// already shows, each field once and only when it is finished.
///
/// A partial snapshot can hold a half-written field, such as a total of `12` that becomes
/// `12.34`. Because the model generates properties in declaration order, a field is finished once
/// a later property has started, or when the stream ends.
struct ReceiptReadingEventEmitter {
    /// Event groups in generation order. A group is finished when a property after its last one
    /// has started.
    private enum Stage: Int, Comparable {
        case total = 0
        case merchant
        case date
        case category
        /// The country, generated with the total and emitted just before it.
        case location
        case items
        case notes
        case complete

        static func < (lhs: Stage, rhs: Stage) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Whether line breaks in the notes become spaces. The streaming path shows notes on one
    /// line; the summary notes keep their lines.
    let keepsNotesOnOneLine: Bool
    /// The receipt's OCR lines. A currency the model read that they do not print is left out of
    /// the events (see ``ReceiptCurrencyVerifier``); `nil` keeps every currency.
    let printedLines: [String]?
    /// The currency the expense is in before the scan, which decides between the currencies
    /// that share a printed symbol. `nil` keeps the currency the model read.
    let preferredCurrencyCode: String?

    private var emittedStages = Set<Stage>()
    /// The currency each code checked so far stands for (`nil` inside when the receipt does not
    /// print it), so a code is checked once and not on every snapshot.
    private var printedCurrencyCodes = [String: String?]()
    private var emittedItemCount = 0

    init(
        keepsNotesOnOneLine: Bool = true,
        printedLines: [String]? = nil,
        preferredCurrencyCode: String? = nil
    ) {
        self.keepsNotesOnOneLine = keepsNotesOnOneLine
        self.printedLines = printedLines
        self.preferredCurrencyCode = preferredCurrencyCode?.uppercased()
    }

    /// The currency the receipt states, or `nil` when it does not print the one the model read.
    /// With no OCR lines the model's currency stands.
    ///
    /// When the receipt prints only a symbol that several currencies share, the model's choice
    /// among them is a guess. The expense's own currency is used instead when the receipt
    /// prints that one too: a traveller's expense is normally in the currency of the place.
    private mutating func printedCurrencyCode(_ currencyCode: String?) -> String? {
        guard let currencyCode, let printedLines else { return currencyCode }
        if let known = printedCurrencyCodes[currencyCode] { return known }
        let printed: String?
        switch ReceiptCurrencyVerifier.evidence(for: currencyCode, ocrLines: printedLines) {
        case .notPrinted:
            printed = nil
        case .unambiguous:
            printed = currencyCode
        case .sharedSymbol:
            if let preferredCurrencyCode, preferredCurrencyCode != currencyCode.uppercased(),
                ReceiptCurrencyVerifier.isPrinted(preferredCurrencyCode, ocrLines: printedLines)
            {
                printed = preferredCurrencyCode
            }
            else {
                printed = currencyCode
            }
        }
        printedCurrencyCodes[currencyCode] = printed
        return printed
    }

    /// The events that became final with this snapshot.
    ///
    /// An item is finished when the next item has started, or when the item list is.
    ///
    /// - Parameters:
    ///   - reading: The latest snapshot.
    ///   - isFinal: Whether the stream has ended, so every field is finished.
    mutating func events(
        from reading: ReceiptReading.PartiallyGenerated,
        isFinal: Bool
    ) -> [ReceiptExtractionEvent] {
        let started = Self.latestStartedStage(in: reading)
        func isFinished(_ stage: Stage) -> Bool {
            isFinal || (started.map { $0 > stage } ?? false)
        }

        var events = [ReceiptExtractionEvent]()
        let currencyCode = printedCurrencyCode(Self.text(reading.currencyCode))
        if isFinished(.total), markEmitted(.location),
            let countryCode = Self.text(reading.countryCode)
        {
            events.append(ReceiptExtractionEvent(kind: .location, countryCode: countryCode))
        }
        if isFinished(.total), markEmitted(.total), let totalPrice = Self.amount(reading.totalPrice)
        {
            events.append(
                ReceiptExtractionEvent(
                    kind: .total,
                    currencyCode: currencyCode,
                    totalPrice: totalPrice,
                    tip: Self.amount(reading.tip)
                )
            )
        }
        if isFinished(.merchant), markEmitted(.merchant),
            Self.text(reading.merchantName) != nil || Self.text(reading.formattedAddress) != nil
        {
            events.append(
                ReceiptExtractionEvent(
                    kind: .merchant,
                    title: Self.text(reading.merchantName),
                    formattedAddress: Self.text(reading.formattedAddress)
                )
            )
        }
        if isFinished(.date), markEmitted(.date), let createdAt = Self.text(reading.createdAt) {
            events.append(ReceiptExtractionEvent(kind: .date, createdAt: createdAt))
        }
        if isFinished(.category), markEmitted(.category), let category = reading.category {
            events.append(ReceiptExtractionEvent(kind: .category, category: category.name))
        }

        let items = reading.items ?? []
        let finishedItemCount = isFinished(.items) ? items.count : max(items.count - 1, 0)
        while emittedItemCount < finishedItemCount {
            let item = items[emittedItemCount]
            emittedItemCount += 1
            events.append(
                ReceiptExtractionEvent(
                    kind: .item,
                    currencyCode: printedCurrencyCode(Self.text(item.currencyCode)) ?? currencyCode,
                    itemName: item.name,
                    itemPrice: Self.amount(item.price),
                    itemQuantity: item.quantity.flatMap { $0 > 0 ? $0 : nil }
                )
            )
        }

        if isFinished(.notes), markEmitted(.notes), let notes = Self.text(reading.notes) {
            events.append(
                ReceiptExtractionEvent(
                    kind: .notes,
                    notes: keepsNotesOnOneLine
                        ? notes.replacingOccurrences(of: "\n", with: " ") : notes
                )
            )
        }
        if isFinal, markEmitted(.complete) {
            events.append(
                ReceiptExtractionEvent(
                    kind: .complete,
                    hasReliableTotal: reading.hasReliableTotal ?? false
                )
            )
        }
        return events
    }

    /// Generated text, or `nil` when the model wrote an empty string for "not on the receipt".
    private static func text(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
            !trimmed.isEmpty
        else { return nil }
        return trimmed
    }

    /// A generated amount, or `nil` when the model wrote `0` for "not on the receipt".
    private static func amount(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return value
    }

    /// Marks a stage as emitted, and returns `false` when it already was.
    private mutating func markEmitted(_ stage: Stage) -> Bool {
        emittedStages.insert(stage).inserted
    }

    /// The last stage with any generated property, or `nil` before the first one.
    private static func latestStartedStage(
        in reading: ReceiptReading.PartiallyGenerated
    ) -> Stage? {
        if reading.hasReliableTotal != nil { return .complete }
        if reading.notes != nil { return .notes }
        if reading.items?.isEmpty == false { return .items }
        if reading.category != nil { return .category }
        if reading.createdAt != nil { return .date }
        if reading.merchantName != nil || reading.formattedAddress != nil { return .merchant }
        if reading.totalLine != nil || reading.totalPrice != nil || reading.currencyCode != nil
            || reading.countryCode != nil || reading.tip != nil
        {
            return .total
        }
        return nil
    }
}
