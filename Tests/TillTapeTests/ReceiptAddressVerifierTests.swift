import Testing

@testable import TillTape

@Suite("Addresses without what is printed beside them")
struct ReceiptAddressVerifierTests {
    private let itemLines = ["745238 FISH FINGERS 1.99", "836797 MILK CHOCOLATE 5.50"]

    @Test(
        "Phone numbers, item codes, priced lines and web addresses are removed",
        arguments: [
            (
                "Via Roma 198, 80014 Giugliano (NA) Tel.081/8391424",
                "Via Roma 198, 80014 Giugliano (NA)"
            ),
            ("BRENDA ROAD, HARTLEPOOL, 745238", "BRENDA ROAD, HARTLEPOOL"),
            ("98 Main Street\n212280105 WAFERS $1.89", "98 Main Street"),
            ("5 High Street\nwww.shop.com", "5 High Street"),
            ("5 High Street www.shop.com", "5 High Street"),
            ("TEL 03-1234-5678 東京都渋谷区道玄坂2-1", "東京都渋谷区道玄坂2-1"),
            ("전화 02-555-1234 서울시 강남구 역삼동 123", "서울시 강남구 역삼동 123"),
            ("東京都渋谷区道玄坂2-1 Tel 03-1234-5678 Fax", "東京都渋谷区道玄坂2-1"),
            ("Muster GmbH & Co. KG, Hauptstraße 5, 10115 Berlin", "Hauptstraße 5, 10115 Berlin"),
            ("Esempio S.p.A., Via Roma 1, 20121 Milano", "Via Roma 1, 20121 Milano"),
            ("Kopi Sdn Bhd\n12 Jalan Besar", "12 Jalan Besar"),
            ("51 CENTRAL 1 #01-04 29/10/2026 13:07", "51 CENTRAL 1 #01-04"),
            ("51 CENTRAL 1 #01-04\n29/10/2026 13:07 T002", "51 CENTRAL 1 #01-04"),
        ]
    )
    func removesForeignParts(address: String, expected: String) {
        #expect(
            ReceiptAddressVerifier.correctedAddress(address, ocrLines: itemLines) == expected
        )
    }

    @Test(
        "An address is returned as it was read",
        arguments: [
            "51 YISHUN CENTRAL 1 #01-04, SINGAPORE, 768794",
            "14 Place de la Liberte, 38000, GRENOBLE",
            "C/ Traspalau,8 , Guissona",
            "常兴路126号常兴广场一层1号店",
            "上海市南京东路新世界店",
            "深圳市南山区海岸城店",
            "大阪府大阪市北区梅田店",
            "12 rue de Rivoli Tel: 01 42 60 12 34 75001 Paris",
            "Hotel Telford 123456, Bath",
            "Sri Rampai, 53300 Kuala Lumpur",
            "Muster GmbH, Berlin",
            "Royal Leamington Spa, CV32 4LY",
            "Boston Spa\nLS23 6AA",
            "Zagreb Tag, 10115 Berlin",
        ]
    )
    func keepsAddress(address: String) {
        #expect(
            ReceiptAddressVerifier.correctedAddress(
                address,
                ocrLines: itemLines + ["38000 GRENOBLE", "TEL 6757 7732"]
            ) == address
        )
    }

    @Test(
        "Text without any part of an address is no address",
        arguments: ["金山店", "Shop.fr\nwww. shop. fr", "29/10/2026 13:07 T002 Pax: 1"]
    )
    func noAddress(text: String) {
        #expect(ReceiptAddressVerifier.correctedAddress(text, ocrLines: []) == nil)
    }
}
