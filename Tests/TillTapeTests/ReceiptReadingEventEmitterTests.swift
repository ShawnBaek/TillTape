import FoundationModels
import Testing

@testable import TillTape

@Suite("Receipt reading event emitter")
struct ReceiptReadingEventEmitterTests {
    /// A snapshot as the stream delivers it: only the properties generated so far.
    private func snapshot(
        _ properties: KeyValuePairs<String, any ConvertibleToGeneratedContent>
    ) throws -> ReceiptReading.PartiallyGenerated {
        try ReceiptReading.PartiallyGenerated(GeneratedContent(properties: properties))
    }

    private func item(_ name: String, price: Double) -> GeneratedContent {
        GeneratedContent(properties: ["name": name, "price": price])
    }

    @Test("A total still being written is not emitted")
    func unfinishedTotalIsHeld() throws {
        var emitter = ReceiptReadingEventEmitter()
        let events = emitter.events(from: try snapshot(["totalPrice": 12.0]), isFinal: false)
        #expect(events.isEmpty)
    }

    @Test("The total is emitted once a later field starts, and only once")
    func totalIsEmittedOnce() throws {
        var emitter = ReceiptReadingEventEmitter()
        let reading = try snapshot([
            "totalPrice": 60000.0,
            "currencyCode": "IDR",
            "merchantName": "Warung",
        ])

        let first = emitter.events(from: reading, isFinal: false)
        #expect(first.map(\.kind) == [.total])
        #expect(first.first?.totalPrice == 60000)
        #expect(first.first?.currencyCode == "IDR")
        #expect(emitter.events(from: reading, isFinal: false).isEmpty)
    }

    @Test("The total and its items carry the resolved currency")
    func currencyIsResolved() throws {
        let lines = ["서울 강남구 테헤란로 1", "커피 4,500", "합계 ₩4,500"]
        var emitter = ReceiptReadingEventEmitter(
            currencyResolver: ReceiptCurrencyResolver(lines: lines, fallbackCurrencyCode: "SGD")
        )
        let coffee = GeneratedContent(
            properties: ["name": "커피", "price": 4500.0]
        )
        let reading = try snapshot([
            "totalPrice": 4500.0, "currencyCode": "EUR", "countryCode": "USA",
            "items": [coffee],
        ])
        let events = emitter.events(from: reading, isFinal: true)
        #expect(events.first { $0.kind == .location }?.countryCode == "KOR")
        #expect(events.first { $0.kind == .total }?.currencyCode == "KRW")
        #expect(events.filter { $0.kind == .item }.map(\.currencyCode) == ["KRW"])
    }

    @Test("A misread total and item price are corrected before the app sees them")
    func amountsAreCorrected() throws {
        var emitter = ReceiptReadingEventEmitter(
            ocrLines: ["CROISSANT 2,95", "PEPITO 1,95", "TOTAL TTC 4,90 EUR"]
        )
        let reading = try snapshot([
            "totalPrice": 4900.0, "merchantName": "Boulangerie",
            "items": [item("CROISSANT", price: 295), item("PEPITO", price: 1.95)],
        ])
        let events = emitter.events(from: reading, isFinal: false)
        #expect(events.first { $0.kind == .total }?.totalPrice == 4.9)
        #expect(events.filter { $0.kind == .item }.map(\.itemPrice) == [2.95])
    }

    @Test("An answer cut off in the notes keeps every item, and one cut off in an item drops it")
    func cutOffAnswerKeepsWholeFields() throws {
        let items = [item("NASI GORENG", price: 25000), item("ES TEH", price: 5000)]
        var inNotes = ReceiptReadingEventEmitter()
        let notes = try snapshot(["totalPrice": 30000.0, "items": items, "notes": "type object"])
        let kinds = inNotes.events(from: notes, isFinal: false).map(\.kind)
        #expect(kinds == [.total, .item, .item])
        #expect(inNotes.lastEvents(from: notes).isEmpty)

        var inItem = ReceiptReadingEventEmitter()
        let partial = try snapshot(["totalPrice": 30000.0, "items": items])
        #expect(
            inItem.events(from: partial, isFinal: false).compactMap(\.itemName) == ["NASI GORENG"]
        )
        #expect(inItem.lastEvents(from: partial).isEmpty)
    }

    @Test("An item is emitted once the next item starts")
    func itemsAreEmittedWhenFinished() throws {
        var emitter = ReceiptReadingEventEmitter()
        let twoItems = try snapshot([
            "totalPrice": 60000.0,
            "merchantName": "Warung",
            "items": [item("NASI GORENG", price: 25000), item("ES TEH", price: 5000)],
        ])

        let events = emitter.events(from: twoItems, isFinal: false)
        #expect(events.filter { $0.kind == .item }.map(\.itemName) == ["NASI GORENG"])
    }

    /// The stream stopped inside the item list, before the completion flag, so the total is
    /// not reported as reliable.
    @Test("The end of the stream emits the rest and the completion")
    func finalEmitsRemainingFields() throws {
        var emitter = ReceiptReadingEventEmitter()
        let reading = try snapshot([
            "totalPrice": 60000.0,
            "merchantName": "Warung",
            "category": ReceiptReading.Category.restaurant,
            "items": [item("NASI GORENG", price: 25000), item("ES TEH", price: 5000)],
        ])

        let streamed = emitter.events(from: reading, isFinal: false)
        #expect(streamed.map(\.kind) == [.total, .merchant, .category, .item])
        #expect(streamed.first { $0.kind == .category }?.category == "restaurant")

        let final = emitter.events(from: reading, isFinal: true)
        #expect(final.map(\.kind) == [.item, .complete])
        #expect(final.first?.itemName == "ES TEH")
        #expect(final.last?.hasReliableTotal == false)
    }

    @Test("Notes become one line unless the summary keeps their lines")
    func notesLines() throws {
        let reading = try snapshot(["notes": "Lunch\nwith team", "hasReliableTotal": false])

        var streaming = ReceiptReadingEventEmitter()
        let streamed = streaming.events(from: reading, isFinal: true)
        #expect(streamed.first { $0.kind == .notes }?.notes == "Lunch with team")

        var summary = ReceiptReadingEventEmitter(keepsNotesOnOneLine: false)
        let summarized = summary.events(from: reading, isFinal: true)
        #expect(summarized.first { $0.kind == .notes }?.notes == "Lunch\nwith team")
    }

    @Test("No total gives only the completion, so the draft has no receipt")
    func noTotal() throws {
        var emitter = ReceiptReadingEventEmitter()
        let events = emitter.events(
            from: try snapshot(["hasReliableTotal": false]),
            isFinal: true
        )
        #expect(events.map(\.kind) == [.complete])

        var draft = ReceiptExtractionDraft()
        for event in events { draft.apply(event) }
        #expect(!draft.hasPositiveTotal)
    }

    @Test("A complete response maps into the draft the app reads")
    func completeResponse() {
        let reading = ReceiptReading(
            totalLine: "TOTAL 60.000",
            totalPrice: 60000,
            currencyCode: "IDR",
            countryCode: "IDN",
            tip: 0,
            merchantName: "Warung",
            formattedAddress: "",
            createdAt: "2026-12-14",
            category: .restaurant,
            items: [.init(name: "NASI GORENG", price: 25000, quantity: 1)],
            notes: "",
            hasReliableTotal: true
        )
        var emitter = ReceiptReadingEventEmitter()
        var draft = ReceiptExtractionDraft()
        for event in emitter.events(from: reading.asPartiallyGenerated(), isFinal: true) {
            draft.apply(event)
        }

        let receipt = draft.receiptModel()
        #expect(receipt?.totalPrice == 60000)
        #expect(receipt?.currencyCode == "IDR")
        #expect(receipt?.title == "Warung")
        #expect(receipt?.category == "restaurant")
        #expect(receipt?.countryCode == "IDN")
        #expect(receipt?.createdAt == "2026-12-14")
        #expect(receipt?.subItems?.first?.currencyCode == "IDR")
        #expect(receipt?.formattedAddress == nil)
    }

    @Test("The country arrives just before the total, so the app knows it with the total")
    func countryComesWithTotal() throws {
        var emitter = ReceiptReadingEventEmitter()
        let events = emitter.events(
            from: try snapshot([
                "totalLine": "TOTAL 60.000",
                "totalPrice": 60000.0,
                "currencyCode": "",
                "countryCode": "IDN",
                "tip": 0.0,
                "merchantName": "Warung",
            ]),
            isFinal: false
        )

        #expect(events.map(\.kind) == [.location, .total])
        #expect(events.first?.countryCode == "IDN")
    }

    @Test("Zero amounts and empty text mean the receipt does not show the field")
    func emptyValuesAreNotEmitted() throws {
        var emitter = ReceiptReadingEventEmitter()
        let events = emitter.events(
            from: try snapshot([
                "totalPrice": 0.0,
                "currencyCode": "",
                "tip": 0.0,
                "merchantName": " ",
                "formattedAddress": "",
                "createdAt": "",
                "countryCode": "",
                "items": [
                    GeneratedContent(properties: [
                        "name": "ES TEH", "price": 0.0, "quantity": 0,
                    ])
                ],
                "notes": "",
                "hasReliableTotal": false,
            ]),
            isFinal: true
        )

        #expect(events.map(\.kind) == [.item, .complete])
        let item = try #require(events.first)
        #expect(item.itemPrice == nil)
        #expect(item.itemQuantity == nil)
        #expect(item.currencyCode == nil)
    }

    @Test("A total line alone is held until the amount is written")
    func totalLineIsHeld() throws {
        var emitter = ReceiptReadingEventEmitter()
        let events = emitter.events(
            from: try snapshot(["totalLine": "TOTAL 60.000"]),
            isFinal: false
        )
        #expect(events.isEmpty)
    }

    @Test("A total written as 0 gives no total, whatever the total line says")
    func zeroTotalIsNotReadFromTheTotalLine() throws {
        var emitter = ReceiptReadingEventEmitter()
        let events = emitter.events(
            from: try snapshot([
                "totalLine": "TOTAL 60.000",
                "totalPrice": 0.0,
                "hasReliableTotal": false,
            ]),
            isFinal: true
        )
        #expect(events.map(\.kind) == [.complete])
    }
}
