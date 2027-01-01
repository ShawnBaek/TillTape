import Foundation

public struct ReceiptExtractionEvent: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case total
        case merchant
        case category
        case date
        case location
        case item
        case notes
        case complete
    }

    public let kind: Kind
    public let hasReliableTotal: Bool?
    public let title: String?
    public let createdAt: String?
    public let formattedAddress: String?
    public let latitude: Double?
    public let longitude: Double?
    public let countryCode: String?
    public let currencyCode: String?
    public let category: String?
    public let totalPrice: Double?
    public let tip: Double?
    public let itemName: String?
    public let itemPrice: Double?
    public let itemQuantity: Int?
    public let notes: String?

    public init(
        kind: Kind,
        hasReliableTotal: Bool? = nil,
        title: String? = nil,
        createdAt: String? = nil,
        formattedAddress: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        countryCode: String? = nil,
        currencyCode: String? = nil,
        category: String? = nil,
        totalPrice: Double? = nil,
        tip: Double? = nil,
        itemName: String? = nil,
        itemPrice: Double? = nil,
        itemQuantity: Int? = nil,
        notes: String? = nil
    ) {
        self.kind = kind
        self.hasReliableTotal = hasReliableTotal
        self.title = title
        self.createdAt = createdAt
        self.formattedAddress = formattedAddress
        self.latitude = latitude
        self.longitude = longitude
        self.countryCode = countryCode
        self.currencyCode = currencyCode
        self.category = category
        self.totalPrice = totalPrice
        self.tip = tip
        self.itemName = itemName
        self.itemPrice = itemPrice
        self.itemQuantity = itemQuantity
        self.notes = notes
    }
}

public struct ReceiptExtractionDraft: Equatable, Sendable {
    public var hasReliableTotal = false
    public var title = ""
    public var createdAt: String?
    public var formattedAddress: String?
    public var latitude: Double?
    public var longitude: Double?
    public var countryCode: String?
    public var currencyCode: String?
    public var category: String?
    public var totalPrice: Double?
    public var tip: Double?
    public var subItems = [ReceiptModel.ReceiptItemModel]()
    public var notes = ""

    public init() {}

    public var hasUsefulData: Bool {
        totalPrice != nil
            || !title.isEmpty
            || category != nil
            || !subItems.isEmpty
            || !notes.isEmpty
    }

    public var hasPositiveTotal: Bool {
        (totalPrice ?? 0) > 0
    }

    public mutating func apply(_ event: ReceiptExtractionEvent) {
        switch event.kind {
        case .total:
            if let totalPrice = event.totalPrice, totalPrice > 0 {
                self.totalPrice = totalPrice
                hasReliableTotal = true
            }
            assignIfNotEmpty(event.currencyCode, to: &currencyCode)
            if let tip = event.tip, tip > 0 {
                self.tip = tip
            }
        case .merchant:
            assignIfNotEmpty(event.title, to: &title)
            assignIfNotEmpty(event.formattedAddress, to: &formattedAddress)
        case .category:
            assignIfNotEmpty(event.category, to: &category)
        case .date:
            assignIfNotEmpty(event.createdAt, to: &createdAt)
        case .location:
            latitude = event.latitude ?? latitude
            longitude = event.longitude ?? longitude
            assignIfNotEmpty(event.countryCode, to: &countryCode)
        case .item:
            guard
                event.itemName?.isEmpty == false
                    || event.itemPrice != nil
                    || event.itemQuantity != nil
            else {
                return
            }
            let item = ReceiptModel.ReceiptItemModel(
                name: event.itemName,
                price: event.itemPrice,
                quantity: event.itemQuantity,
                currencyCode: event.currencyCode ?? currencyCode
            )
            guard ReceiptOCRLineItemExtractor.isLikelyItem(item) else {
                return
            }
            subItems.append(
                item
            )
        case .notes:
            assignIfNotEmpty(event.notes, to: &notes)
        case .complete:
            if let hasReliableTotal = event.hasReliableTotal {
                self.hasReliableTotal = hasReliableTotal
            }
        }
    }

    /// Corrects item quantities that the printed rows disprove.
    ///
    /// Moves a quantity the model left in the names into the quantities, drops one that is not
    /// printed or came from the digits of the price, and takes the one a printed row proves. See
    /// ``ReceiptItemQuantityVerifier``.
    mutating func correctQuantities(rows: [String]) {
        let leading = ReceiptItemQuantityVerifier.leadingQuantities(
            in: subItems.map { $0.name ?? "" }
        )
        for (index, item) in subItems.enumerated() {
            var name = item.name
            var quantity = item.quantity
            if let printed = leading[index], (quantity ?? 1) <= 1 || quantity == printed.quantity {
                name = printed.name
                quantity = printed.quantity
            }
            else if let read = quantity, let name, let price = item.price,
                ReceiptItemQuantityVerifier.isPriceFragment(
                    quantity: read,
                    name: name,
                    price: price,
                    rows: rows
                )
            {
                quantity = nil
            }
            if let counted = name.flatMap(ReceiptItemQuantityVerifier.portionCount),
                (quantity ?? 1) <= 1 || quantity == counted.quantity
            {
                name = counted.name
                quantity = counted.quantity
            }
            else if let read = quantity, let name,
                ReceiptItemQuantityVerifier.isUnprinted(
                    quantity: read,
                    name: name,
                    price: item.price,
                    rows: rows
                )
            {
                quantity = nil
            }
            if let name, let price = item.price,
                let printed = ReceiptItemQuantityVerifier.printedQuantity(
                    name: name,
                    price: price,
                    rows: rows
                )
                    ?? ReceiptItemQuantityVerifier.quantityBeside(
                        name: name,
                        price: price,
                        rows: rows
                    )
            {
                quantity = printed
            }
            subItems[index] = ReceiptModel.ReceiptItemModel(
                name: name,
                price: item.price,
                quantity: quantity,
                currencyCode: item.currencyCode
            )
        }
    }

    /// Removes the items that the printed rows show were not bought. See ``ReceiptItemVerifier``.
    mutating func removeUnpurchasedItems(rows: [String]) {
        subItems = ReceiptItemVerifier.purchasedItems(subItems, total: totalPrice, rows: rows)
    }

    public mutating func removeSubItems() {
        subItems.removeAll()
    }

    public func receiptModel(allowIncompleteTotal: Bool = false) -> ReceiptModel? {
        guard let totalPrice = totalPrice ?? (allowIncompleteTotal ? 0 : nil) else {
            return nil
        }
        return ReceiptModel(
            title: title,
            createdAt: createdAt,
            formattedAddress: formattedAddress,
            latitude: latitude,
            longitude: longitude,
            countryCode: countryCode,
            currencyCode: currencyCode,
            category: category,
            totalPrice: totalPrice,
            tip: tip,
            subItems: subItems.isEmpty ? nil : subItems,
            notes: notes
        )
    }

    private func assignIfNotEmpty(_ value: String?, to field: inout String?) {
        guard let value, !value.isEmpty else { return }
        field = value
    }

    private func assignIfNotEmpty(_ value: String?, to field: inout String) {
        guard let value, !value.isEmpty else { return }
        field = value
    }
}
