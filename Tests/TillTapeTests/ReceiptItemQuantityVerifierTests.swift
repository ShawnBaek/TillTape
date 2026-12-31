import Testing
import TillTape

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
}
