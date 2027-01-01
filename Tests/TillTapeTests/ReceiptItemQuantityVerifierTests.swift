import Testing

@testable import TillTape

@Suite("Receipt item quantity check against printed rows")
struct ReceiptItemQuantityVerifierTests {
    @Test("A row that prints unit price, quantity and line price proves the quantity")
    func readsQuantityFromRow() {
        let rows = [
            "삼립 토스트를위해태 3,680 2 7,360",
            "노브랜드 미고렝누들 2,580 1 2,580",
            "합 계 27,640",
        ]
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(
                name: "노브랜드 미고렝누들",
                price: 2_580,
                rows: rows
            ) == 1
        )
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(
                name: "삼립 토스트를위해태",
                price: 7_360,
                rows: rows
            ) == 2
        )
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(
                name: "삼립 토스트를위해태",
                price: 3_680,
                rows: rows
            ) == 2
        )
    }

    @Test("The numbers may be on the row after the name, past an index and a barcode")
    func readsQuantityFromNextRow() {
        let rows = ["001 칠성사이다 제로 1.5L", "8801056177553 2,850 1 2,850"]
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(
                name: "칠성사이다 제로 1.5L",
                price: 2_850,
                rows: rows
            ) == 1
        )
    }

    @Test("The price printed twice is a quantity of one, also when OCR splits its thousands")
    func readsOneFromRepeatedPrice() {
        let rows = [
            "노브랜드 미고렝누들 2,580 2,580",
            "004 그래놀라단백질바 4P",
            "8801117138103 2, 990 2, 990*",
        ]
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(
                name: "노브랜드 미고렝누들",
                price: 2_580,
                rows: rows
            ) == 1
        )
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(
                name: "그래놀라단백질바 4P",
                price: 2_990,
                rows: rows
            ) == 1
        )
    }

    @Test("Decimal prices are compared in hundredths")
    func readsDecimalPrices() {
        let rows = ["2 x Latte 4.50 9.00"]
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(name: "Latte", price: 9.00, rows: rows)
                == 2
        )
    }

    @Test(
        "No quantity is proved",
        arguments: [
            ("one price only", "Nasi Goreng", 25_000.0, ["2 Nasi Goreng 25,000"]),
            ("1 × 5 = 5 and 5 × 1 = 5 both fit", "Candy", 5.0, ["Candy 1 5 5"]),
            ("the row's prices are not the item's", "Latte", 12.0, ["2 x Latte 4.50 9.00"]),
            ("the name is not on the receipt", "Mocha", 9.0, ["2 x Latte 4.50 9.00"]),
            ("a leading zero is an index", "Water", 2.0, ["002 Water 1.00 2.00"]),
            ("the next item's quantity", "Pizza", 20.0, ["1 Pizza 20.00", "2 Coke 10.00"]),
            ("the next item's unit price", "MILK", 2.0, ["MILK 2.00", "2 @ 1.00 BREAD 2.00"]),
            (
                "a longer name that contains this one", "COKE", 2.0,
                ["COKE 2.00", "DIET COKE", "3 @ 2.00 6.00"]
            ),
            (
                "a longer name on a row with the same price", "COKE", 2.0,
                ["COKE 2.00", "DIET COKE 3 2.00 6.00"]
            ),
            ("the same item on two rows", "Latte", 4.5, ["Latte 4.50", "Latte 2 4.50 9.00"]),
            ("a quantity equal to the price", "Water", 2.0, ["2 Water 2.00"]),
            ("a 10% rate beside its amount", "Shirt", 50.0, ["Shirt 50.00 10% 5.00 45.00"]),
            ("a 10 % rate after a quantity", "Widget", 50.0, ["Widget 1 50.00 10 % 5.00 55.00"]),
            ("a percentage equal to the price", "Shirt", 20.0, ["2 Shirt 20.00 20%"]),
            ("the price twice beside a quantity", "Latte", 9.0, ["2 Latte 9.00 9.00"]),
            ("the price twice beside its double", "Burger", 5.0, ["Burger 5.00 5.00 10.00"]),
        ]
    )
    func provesNothing(reason: String, name: String, price: Double, rows: [String]) {
        #expect(
            ReceiptItemQuantityVerifier.printedQuantity(name: name, price: price, rows: rows)
                == nil,
            "\(reason)"
        )
    }

    @Test("A quantity column copied into the names becomes the quantities")
    func readsQuantityColumnFromNames() {
        let split = ReceiptItemQuantityVerifier.leadingQuantities(
            in: ["4 AMBUSH DBL CHS", "10 AMBUSH CHS BUR", "Ice Tea"]
        )
        #expect(split[0]?.name == "AMBUSH DBL CHS")
        #expect(split[0]?.quantity == 4)
        #expect(split[1]?.quantity == 10)
        #expect(split[2] == nil)
    }

    @Test(
        "A single number before one name is part of the name",
        arguments: [
            ["7 Up", "Burger"], ["2 Pcs Chicken"], ["04 Water", "05 Bread"], ["0 Coke", "0 Tea"],
            ["101 Nasi Goreng", "102 Mie Goreng"], ["11 Latte", "12 Mocha", "13 Tea"],
            ["21 Es Teh", "35 Nasi Goreng"],
        ]
    )
    func keepsNumberInName(names: [String]) {
        #expect(ReceiptItemQuantityVerifier.leadingQuantities(in: names).allSatisfy { $0 == nil })
    }

    @Test("A quantity read from the price's digits is dropped")
    func dropsQuantityFromPriceDigits() {
        #expect(
            ReceiptItemQuantityVerifier.isPriceFragment(
                quantity: 75,
                name: "SUL LUNG TANG",
                price: 75_000,
                rows: ["SUL LUNG TANG 75,000", "MAKOLI 100,000"]
            )
        )
    }

    @Test(
        "A printed quantity is kept",
        arguments: [
            (2, 2_000.0, ["Teh 2 2,000"]),
            (2, 2_000.0, ["Teh", "2 x 1,000 2,000"]),
            (3, 4_500.0, ["Teh 4,500"]),
            (1, 1_000.0, ["Teh 1,000"]),
            (2, 20_000.0, ["BULGOG1 20,000"]),
        ]
    )
    func keepsPrintedQuantity(quantity: Int, price: Double, rows: [String]) {
        #expect(
            !ReceiptItemQuantityVerifier.isPriceFragment(
                quantity: quantity,
                name: "Teh",
                price: price,
                rows: rows
            )
        )
    }

    private func corrected(
        _ items: [(name: String, price: Double?, quantity: Int?)],
        rows: [String]
    ) -> [ReceiptModel.ReceiptItemModel] {
        var draft = ReceiptExtractionDraft()
        draft.subItems = items.map {
            .init(name: $0.name, price: $0.price, quantity: $0.quantity, currencyCode: nil)
        }
        draft.correctQuantities(rows: rows)
        return draft.subItems
    }

    private static let unprintedQuantities: [(String, Double, Int, String)] = [
        ("PIZZA POLLO", 3.19, 2, "PIZZA POLLO 3.19"),
        ("TORTILLAS", 1.29, 10, "TORTILLAS 10% 1,29"),
        ("CRESTA 2U", 1.59, 2, "CRESTA 2U 1,59"),
        ("FILET DE POULET X2 S/OG", 5.53, 2, "FILET DE POULET X2 S/OG 5,53"),
        ("TORRO XOCOL", 3.10, 300, "TORRO XOCOL N 300 G.. 3,10"),
        ("COLA 500ml", 126, 126, "COLA 500ml *126"),
        ("BEANS", 2, 896_634, "BEANS 896634 2.00"),
        ("BEANS", 2, 2, "BEANS 2.00"),
        ("BUTTER", 2.5, 2, "BUTTER T2 2.50"),
        ("WATER", 1.2, 2, "WATER 2L 1.20"),
    ]

    @Test(
        "A quantity that no row prints is dropped",
        arguments: unprintedQuantities
    )
    func dropsUnprintedQuantity(name: String, price: Double, quantity: Int, row: String) {
        #expect(
            corrected([(name, price, quantity)], rows: ["SHOP", row, "TOTAL"])[0].quantity
                ?? 1 == 1
        )
    }

    private static let printedQuantities: [(String, Double, Int, [String])] = [
        ("LATTE", 9.0, 2, ["2 LATTE 9.00"]),
        ("NOODLES", 338, 2, ["NOODLES 2.00 169.0 338.0"]),
        ("A 2 double mint", 3, 2, ["A 2 double mint 3.00"]),
        ("Fried Beef 2X", 8.9, 2, ["Fried Beef 2X 8.90"]),
        ("TAZA", 3.09, 2, ["TAZA 3,09", "TAZA 3,09"]),
        ("BREAD", 4, 2, ["BREAD", "2 PCS 4.00"]),
        ("NOT PRINTED", 4, 2, ["BREAD 4.00"]),
        ("Brezel", 3, 3, ["3 Brezel 3,00", "1 Kaffee 2,50"]),
        ("ROTI", 2, 2, ["2 ROTI RM2.00"]),
        ("DONUT", 2, 2, ["2 DONUT 2.00A"]),
        ("Bread Roll", 2, 2, ["2 Bread Roll", "2.00"]),
        ("BREAD", 4, 2, ["BREAD 2pcs 4.00"]),
        ("BREAD", 4, 2, ["BREAD", "2PCS 4.00"]),
        ("Brot", 6, 2, ["Brot 2Stk 6,00"]),
        ("Coke", 6, 2, ["Coke Qty2 6.00"]),
        ("x2 Coke", 6, 2, ["x2 Coke 6.00"]),
        ("2pcs Bread", 4, 2, ["2pcs Bread 4.00"]),
        ("(2) Coke", 6, 2, ["(2) Coke 6.00"]),
        ("COFFEE", 1.5, 2, ["COFFEE", "2 x 1.50", "TOTAL 3.00"]),
        ("ACQUA NAT", 3, 2, ["ACQUA NAT 2,000 x 1,50 3,00"]),
        ("AQUA", 6000, 2, ["AQUA 2.000 3.000 6.000"]),
        ("COKE", 3, 2, ["02 COKE 3.00"]),
        ("弁当セット", 800, 2, ["弁当セット ２個 ¥800"]),
        ("신라면컵", 1000, 3, ["신라면컵", "8801043014809", "1,000 3 3,000"]),
        ("COFFEE", 3, 2, ["COFFEE", "2 x 1.50", "3.00"]),
        ("美式咖啡 2杯", 56, 2, ["美式咖啡 2杯 56.00"]),
        ("김밥전문 2개", 7000, 2, ["김밥전문 2개 7,000"]),
        ("신라면x2", 3000, 2, ["신라면x2 3,000"]),
        ("Latte (2)", 9, 2, ["Latte (2) 9.00"]),
        ("Samosa 2pcs", 4, 2, ["Samosa 2pcs 4.00"]),
    ]

    @Test(
        "A quantity the receipt prints stays",
        arguments: printedQuantities
    )
    func keepsPrintedQuantity(name: String, price: Double, quantity: Int, rows: [String]) {
        #expect(corrected([(name, price, quantity)], rows: rows)[0].quantity == quantity)
    }

    @Test("A row with quantity and unit price goes to the item whose amount it makes")
    func quantityBesideItem() {
        #expect(
            corrected(
                [("FISH", 1.99, 10), ("MILK CHOC", 5.5, 1)],
                rows: ["FISH 1.99", "10 x 0.55", "MILK CHOC 5.50"]
            )
            .map { $0.quantity ?? 1 } == [1, 10]
        )
        #expect(
            corrected([("Broccoli", 3.27, 1)], rows: ["Broccoli 3.27 FA", "3 x 1.09", "TOTAL"])[0]
                .quantity == 3
        )
        #expect(
            corrected(
                [("PATATINE", 2.29, 2), ("UOVA", 4.38, 4)],
                rows: ["PATATINE 2,29 L", "2 x 2,190 EUR", "UOVA 4,38 L"]
            )
            .map { $0.quantity ?? 1 } == [1, 2]
        )
    }

    @Test("Equal amounts on both sides of a quantity row prove nothing")
    func ambiguousQuantityRow() {
        #expect(
            ReceiptItemQuantityVerifier.quantityBeside(
                name: "MILK",
                price: 4,
                rows: ["MILK 4.00", "2 x 2.00", "EGGS 4.00"]
            ) == nil
        )
    }

    @Test("A quantity row gives nothing to an item with a shorter name or another price")
    func quantityRowOfLongerName() {
        #expect(
            corrected(
                [("YOGURT", 0.99, 1), ("YOGURT STRAWB", 2.97, 1)],
                rows: ["YOGURT 0.99", "YOGURT STRAWB 2.97", "3 x 0.99"]
            )
            .map(\.quantity) == [1, 3]
        )
    }

    @Test("The portion count behind a Chinese item name becomes the quantity")
    func portionCount() {
        let items = corrected(
            [("烤肉自助 /1份", 49.9, 1), ("宫保鸡丁 2份", 56, 2), ("酸菜鱼片 2份", 80, nil)],
            rows: ["烤肉自助 /1份 49.9", "宫保鸡丁 2份 56.00", "酸菜鱼片 2份 80.00"]
        )
        #expect(items.map(\.name) == ["烤肉自助", "宫保鸡丁", "酸菜鱼片"])
        #expect(items.map(\.quantity) == [1, 2, 2])
        #expect(ReceiptItemQuantityVerifier.portionCount(in: "1份") == nil)
        #expect(ReceiptItemQuantityVerifier.portionCount(in: "北京烤鸭 0.5份") == nil)
        #expect(ReceiptItemQuantityVerifier.portionCount(in: "北京烤鸭 1/2份") == nil)
    }
}
