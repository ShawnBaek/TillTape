import Testing

@testable import TillTape

@Suite("Items that the printed rows show were not bought")
struct ReceiptItemVerifierTests {
    private func item(_ name: String, _ price: Double?) -> ReceiptModel.ReceiptItemModel {
        ReceiptModel.ReceiptItemModel(name: name, price: price, quantity: 1, currencyCode: nil)
    }

    private func names(
        _ items: [ReceiptModel.ReceiptItemModel],
        total: Double? = nil,
        rows: [String]
    ) -> [String?] {
        ReceiptItemVerifier.purchasedItems(items, total: total, rows: rows).map(\.name)
    }

    @Test(
        "A line without a price that prints an amount below zero is a reduction",
        arguments: ["PRICE OFF 0.60-", "PRICE OFF -0,60", "PRICE OFF €-0.60", "PRICE OFF - $0.60"]
    )
    func removesReduction(row: String) {
        let items = [item("FLOUR 1KG", 2.80), item("PRICE OFF", nil)]
        #expect(names(items, total: 2.20, rows: ["FLOUR 1KG 2.80", row]) == ["FLOUR 1KG"])
    }

    @Test("A returned item goes, and the same item that was bought stays")
    func removesReturn() {
        let items = [item("SHOPPER", 0.12), item("SHOPPER", nil)]
        let kept = ReceiptItemVerifier.purchasedItems(
            items,
            total: 13.87,
            rows: ["SHOPPER 0,12", "--RETTIFICA--", "SHOPPER -0,12"]
        )
        #expect(kept.map(\.price) == [0.12])
    }

    @Test(
        "An item whose price is missing stays when no reduction is printed",
        arguments: [
            "YOGUR 300", "YOGUR 1-2", "YOGUR 0773-0090", "YOGUR 1,500-", "YOGUR 0.60-A",
            "YOGUR - 1.5L", "YOGUR - 1.50L", "YOGUR 11.30 - 14.30", "YOGUR - 0.00",
            "YOGUR 10.06.2021 - 12.06.2021", "YOGUR 3.00 -3.00 0.00", "YOGUR DISCOUNT -1.00",
        ]
    )
    func keepsItemWithoutPrice(row: String) {
        #expect(names([item("YOGUR", nil)], rows: [row]) == ["YOGUR"])
    }

    @Test(
        "The heading of the item table is not an item, also when OCR misreads one of its words",
        arguments: [
            ("晶项", "晶项 数量 小计 优惠价"), ("Item", "Qty Item Price Total"),
            ("상품명", "NO. 상품명 단가 수량 금액"), ("DESCRIZIONE", "DESCRIZIONE IVA Prezzo(€)"),
        ]
    )
    func removesHeading(name: String, row: String) {
        let items = [item(name, 49.9), item("押金", 30)]
        #expect(names(items, rows: [row, "押金 1份 30"]) == ["押金"])
    }

    @Test("A name with one heading word, or one that is also on another row, stays")
    func keepsNameWithHeadingWord() {
        let rows = ["Qty Item Price", "GIFT ITEM 5.00", "Price Tag 1.00"]
        #expect(names([item("GIFT ITEM", 5), item("Price Tag", 1)], rows: rows).count == 2)
        #expect(names([item("Item", 5)], rows: rows) == ["Item"])
    }

    @Test("A line read twice but printed once is listed once when the items exceed the total")
    func removesCopy() {
        let items = [item("VEGE VEGE", 1.2), item("VEGE VEGE", 1.2)]
        #expect(names(items, total: 1.2, rows: ["VEGE VEGE", "$1.20 $1.20"]) == ["VEGE VEGE"])
    }

    @Test("A line printed twice stays twice, and so does one the total has room for")
    func keepsPrintedCopies() {
        let items = [item("PANFORTE", 2.99), item("PANFORTE", 2.99)]
        #expect(names(items, total: 3, rows: ["PANFORTE 2,99", "PANFORTE 2,99"]).count == 2)
        #expect(names(items, total: 5.98, rows: ["PANFORTE 2,99", "PANF0RTE 2,99"]).count == 2)
        #expect(names(items, rows: ["PANFORTE 2,99"]).count == 2)
    }

    @Test("An item that is on no row stays")
    func keepsUnknownItem() {
        #expect(names([item("COFFEE", nil)], rows: ["DISCOUNT -1.00"]) == ["COFFEE"])
    }

    @Test("A name inside another word or a longer name on a reduction row stays")
    func keepsNameInsideOtherRow() {
        let rows = ["TEA 0.00", "STEAK DISCOUNT -1.00", "RICE", "PRICE OFF 0.60-"]
        #expect(names([item("TEA", nil), item("RICE", nil)], rows: rows) == ["TEA", "RICE"])
        #expect(names([item("RICE", 2)], rows: ["QTY ITEM PRICE", "1 R1CE 2.00"]) == ["RICE"])
    }

    @Test(
        "An item row that labels its own numbers is not a heading",
        arguments: [
            ("Latte", "Latte Qty: 1 Price: $4.50"), ("아메리카노", "아메리카노 수량: 2 금액: 9,000"),
            ("SALE ITEM HALF PRICE", "SALE ITEM HALF PRICE 5.00"),
        ]
    )
    func keepsLabelledRow(name: String, row: String) {
        #expect(names([item(name, 4.5)], rows: [row]) == [name])
    }

    @Test("A heading with abbreviated words is recognized")
    func removesAbbreviatedHeading() {
        #expect(names([item("Cant.", nil)], rows: ["Cant. Precio"]).isEmpty)
    }

    @Test("A second copy stays when a discount explains why the items exceed the total")
    func keepsCopyBesideDiscount() {
        let items = [item("PANFORTE", 2.99), item("PANFORTE", 2.99)]
        let rows = ["PANFORTE 2,99", "PANF0RTE 2,99", "SCONTO -1,00"]
        #expect(names(items, total: 4.98, rows: rows).count == 2)
    }

    @Test("The draft checks its items against its own total")
    func draftRemovesUnpurchasedItems() {
        var draft = ReceiptExtractionDraft()
        draft.totalPrice = 1.2
        draft.subItems = [item("VEGE", 1.2), item("VEGE", 1.2), item("PRICE OFF", nil)]
        draft.removeUnpurchasedItems(rows: ["VEGE $1.20", "PRICE OFF 0.60-"])
        #expect(draft.subItems.map(\.name) == ["VEGE"])
    }

    @Test("The quantity row of an item is not an item of its own")
    func removesQuantityRow() {
        let rows = ["VINEGAR 3.98", "2 @ $1.99"]
        #expect(names([item("VINEGAR", 3.98), item("2 @ $1.99", 1.99)], rows: rows) == ["VINEGAR"])
        #expect(names([item("2 @ $1.99", 1.99)], rows: rows) == ["2 @ $1.99"])
        let priced = [item("VINEGAR", nil), item("2 @ $1.99", 3.98)]
        #expect(names(priced, rows: ["VINEGAR", "2 @ $1.99 3.98"]).count == 2)
    }
}
