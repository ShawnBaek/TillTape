import Foundation
import Testing

@testable import TillTape

@Suite("Receipt addresses")
struct ReceiptAddressTests {
    struct Example: Sendable, CustomTestStringConvertible {
        let country: String
        let full: String
        var postcode: String?
        var region: String?
        var locality: String?
        var district: String?

        var testDescription: String { "\(country) \(full)" }
    }

    static let examples: [Example] = [
        .init(
            country: "KOR",
            full: "충북 청주시 서원구 산남동 334-3",
            region: "충북",
            locality: "청주시",
            district: "서원구"
        ),
        .init(
            country: "KOR",
            full: "충북 흥덕구 청주시 복대동107-1",
            region: "충북",
            locality: "청주시",
            district: "흥덕구"
        ),
        .init(
            country: "KOR",
            full: "청주시상당구사직대로 346",
            locality: "청주시",
            district: "상당구"
        ),
        .init(
            country: "KOR",
            full: "(04524) 서울특별시 중구 세종대로 110",
            postcode: "04524",
            region: "서울특별시",
            district: "중구"
        ),
        .init(
            country: "KOR",
            full: "대구 달서구 달구벌대로 1",
            region: "대구",
            district: "달서구"
        ),
        .init(
            country: "KOR",
            full: "경기도 광주시 경안로 1",
            region: "경기도",
            locality: "광주시"
        ),
        .init(
            country: "MYS",
            full: "NO 2 & 4, JALAN BAYU 4, BANDAR SERI ALAM, 81750 MASAI, JOHOR",
            postcode: "81750",
            region: "JOHOR",
            locality: "MASAI"
        ),
        .init(
            country: "MYS",
            full: "NO.59 JALAN PERMAS 9/5 BANDAR BARU PERMAS JAYA 81750 JOHOR BAHRU",
            postcode: "81750",
            locality: "JOHOR BAHRU"
        ),
        .init(
            country: "MYS",
            full: "No: 28, JALAN ASTANA 1C, BANDAR BUKIT RAJA, 41050 KLANG SELANGOR D.E, MALAYSIA",
            postcode: "41050",
            region: "SELANGOR",
            locality: "KLANG"
        ),
        .init(
            country: "MYS",
            full: "Lot 1, Jalan Perak, 51200 KL.",
            postcode: "51200",
            locality: "KL"
        ),
        .init(
            country: "USA",
            full: "54321 Oak St, Reston, VA 20190",
            postcode: "20190",
            region: "VA",
            locality: "Reston"
        ),
        .init(
            country: "DEU",
            full: "Hauptstr. 5, 10115 Berlin",
            postcode: "10115",
            locality: "Berlin"
        ),
        .init(
            country: "FRA",
            full: "10 Rue de Rivoli, 75001 Paris",
            postcode: "75001",
            locality: "Paris"
        ),
        .init(
            country: "ESP",
            full: "Calle Mayor 1, 28013 Madrid",
            postcode: "28013",
            locality: "Madrid"
        ),
        .init(
            country: "ITA",
            full: "Via Roma 1, 20121 Milano (MI)",
            postcode: "20121",
            region: "MI",
            locality: "Milano"
        ),
        .init(
            country: "GBR",
            full: "10 High Street, London SW1A 1AA",
            postcode: "SW1A 1AA",
            locality: "London"
        ),
        .init(
            country: "JPN",
            full: "〒100-8994東京都千代田区丸ノ内2-7-2",
            postcode: "100-8994",
            region: "東京都",
            locality: "千代田区"
        ),
        .init(
            country: "JPN",
            full: "京都府京都市中京区1-2",
            region: "京都府",
            locality: "京都市"
        ),
        .init(
            country: "CHN",
            full: "广东省深圳市南山区科技路1号 518000",
            postcode: "518000",
            region: "广东省",
            locality: "深圳市",
            district: "南山区"
        ),
        .init(country: "SGP", full: "1 Orchard Road, Singapore 238801", postcode: "238801"),
        .init(country: "IDN", full: "Jl. Merdeka No. 1, Jakarta 10110", postcode: "10110"),
        .init(country: "THA", full: "1 Sukhumvit 51, Watthana, Bangkok 10110", postcode: "10110"),
        .init(country: "VNM", full: "1 Lê Lợi, Quận 1, TP. Hồ Chí Minh"),
    ]

    @Test("An address is split into the parts it prints", arguments: examples)
    func components(example: Example) {
        let address = ReceiptAddress(full: example.full, country: example.country)
        #expect(address.full == example.full)
        #expect(address.countryCode?.count == 2)
        #expect(address[.postcode] == example.postcode)
        #expect(address[.region] == example.region)
        #expect(address[.locality] == example.locality)
        #expect(address[.district] == example.district)
    }

    @Test("Every country has an example, and only valid patterns")
    func rules() throws {
        for country in ReceiptRules.shared.countries {
            #expect(Self.examples.contains { $0.country == country.alpha3 }, "\(country.country)")
            for (kind, pattern) in country.addressPatterns ?? [:] {
                #expect(ReceiptAddress.Kind(rawValue: kind) != nil, "\(country.country) \(kind)")
                #expect(try NSRegularExpression(pattern: pattern).numberOfCaptureGroups == 1)
            }
        }
    }

    @Test("An unknown country keeps the printed address whole")
    func unknownCountry() {
        let address = ReceiptAddress(full: "1 Main Street 12345", country: nil)
        #expect(address.components.isEmpty)
        #expect(address.countryCode == nil)
    }

    @Test("It is written as an RFC 9553 address, and read back")
    func json() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let address = ReceiptAddress(full: "Hauptstr. 5, 10115 Berlin", country: "DE")
        let data = try encoder.encode(address)
        #expect(
            String(decoding: data, as: UTF8.self) == """
                {"components":[{"kind":"postcode","value":"10115"},\
                {"kind":"locality","value":"Berlin"}],"countryCode":"DE",\
                "full":"Hauptstr. 5, 10115 Berlin"}
                """
        )
        #expect(try JSONDecoder().decode(ReceiptAddress.self, from: data) == address)
        let bare = try encoder.encode(ReceiptAddress(full: "Main Street", country: nil))
        #expect(String(decoding: bare, as: UTF8.self) == #"{"full":"Main Street"}"#)
    }
}
