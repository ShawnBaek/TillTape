import Foundation

public struct ReceiptModel: Codable, Equatable, Sendable {
    public let title: String
    public let createdAt: String?
    public let formattedAddress: String?
    public let latitude: Double?
    public let longitude: Double?
    public let countryCode: String?
    /// ISO 4217. When the receipt prints no clear currency, this follows its address, the country
    /// the model read or its language, in this order. The currency the app expects only settles a
    /// symbol that several currencies share. Nil when the receipt says nothing about its currency.
    public let currencyCode: String?
    public let category: String?
    public let totalPrice: Double
    public let tip: Double?

    public struct ReceiptItemModel: Codable, Equatable, Sendable {
        public let name: String?
        public let price: Double?
        public let quantity: Int?
        public let currencyCode: String?

        public init(
            name: String?,
            price: Double?,
            quantity: Int?,
            currencyCode: String? = nil
        ) {
            self.name = name
            self.price = price
            self.quantity = quantity
            self.currencyCode = currencyCode
        }
    }

    public let subItems: [ReceiptItemModel]?
    public let notes: String

    public init(
        title: String,
        createdAt: String?,
        formattedAddress: String?,
        latitude: Double?,
        longitude: Double?,
        countryCode: String?,
        currencyCode: String?,
        category: String?,
        totalPrice: Double,
        tip: Double?,
        subItems: [ReceiptItemModel]?,
        notes: String
    ) {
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
        self.subItems = subItems
        self.notes = notes
    }

    public enum CodingKeys: String, CodingKey {
        case title
        case createdAt
        case formattedAddress
        case latitude
        case longitude
        case countryCode
        case currencyCode
        case category
        case totalPrice
        case tip
        case subItems
        case notes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        title =
            try container.decodeIfPresent(
                String.self,
                forKey: .title
            ) ?? ""
        createdAt = try container.decodeIfPresent(
            String.self,
            forKey: .createdAt
        )
        formattedAddress = try container.decodeIfPresent(
            String.self,
            forKey: .formattedAddress
        )
        latitude = try container.decodeIfPresent(
            Double.self,
            forKey: .latitude
        )
        longitude = try container.decodeIfPresent(
            Double.self,
            forKey: .longitude
        )
        countryCode = try container.decodeIfPresent(
            String.self,
            forKey: .countryCode
        )
        currencyCode = try container.decodeIfPresent(
            String.self,
            forKey: .currencyCode
        )
        category = try container.decodeIfPresent(
            String.self,
            forKey: .category
        )
        totalPrice = try container.decode(
            Double.self,
            forKey: .totalPrice
        )
        tip = try container.decodeIfPresent(
            Double.self,
            forKey: .tip
        )
        subItems = try container.decodeIfPresent(
            [ReceiptItemModel].self,
            forKey: .subItems
        )
        notes =
            try container.decodeIfPresent(
                String.self,
                forKey: .notes
            ) ?? ""
    }
}
