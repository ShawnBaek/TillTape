import Testing

@testable import TillTape

@Suite("Receipt date verifier")
struct ReceiptDateVerifierTests {
    @Test(
        "A date copied as printed becomes ISO 8601 in the order of its country",
        arguments: [
            ("30/11/24 11:57", "ITA", "2024-11-30T11:57"),
            ("09/01/25 13:55", "ITA", "2025-01-09T13:55"),
            ("21.09.26T18:50:00", "DEU", "2026-09-21T18:50:00"),
            ("2022/07/07T16:24:13", "KOR", "2022-07-07T16:24:13"),
            ("22/07/08", "KR", "2022-07-08"),
            ("04/05/2026 4:40 PM", "USA", "2026-04-05T16:40"),
            ("04/05/2026 12:10 am", "GBR", "2026-05-04T00:10"),
            ("25/12/2026", nil, "2026-12-25"),
            ("12/25/2026", nil, "2026-12-25"),
        ]
    )
    func asPrinted(read: String, country: String?, expected: String) {
        #expect(
            ReceiptDateVerifier.correctedCreatedAt(read, countryCode: country, ocrLines: [])
                == expected
        )
    }

    @Test(
        "A day taken for the month is put right",
        arguments: [
            ("2024-01-12T20:11:00", "ITA", "01/12/24 20:11", "2024-12-01T20:11:00"),
            ("2026-05-04", "USA", "DATE-04/05/2026", "2026-04-05"),
        ]
    )
    func swapped(read: String, country: String, line: String, expected: String) {
        #expect(
            ReceiptDateVerifier.correctedCreatedAt(read, countryCode: country, ocrLines: [line])
                == expected
        )
    }

    @Test(
        "A date stands when the receipt does not show another one",
        arguments: [
            ("2024-12-01T20:11", "ITA", ["01/12/24 20:11"]),
            ("2024-01-12", nil, ["01/12/24"]),
            ("2024-01-12", "ITA", ["01/12/24", "12/01/24"]),
            ("2024-01-12", "ITA", ["2024-01-12", "01/12/24"]),
            ("2024-01-12", "KOR", ["24/12/01"]),
            ("2024-12-01", "FRA", ["Tel 12.01.24.33.44"]),
            ("12/05/2569", "THA", []),
            ("31/02/2026", "ITA", []),
            ("210726 21920", "SGP", []),
            ("yesterday", "SGP", []),
        ] as [(String, String?, [String])]
    )
    func stands(read: String, country: String?, lines: [String]) {
        #expect(
            ReceiptDateVerifier.correctedCreatedAt(read, countryCode: country, ocrLines: lines)
                == read
        )
    }

    @Test("The date event is already corrected")
    func correctedEvent() throws {
        var emitter = ReceiptReadingEventEmitter(ocrLines: ["01/12/24 20:11"])
        let events = emitter.events(
            from: try ReceiptReading.PartiallyGenerated(
                .init(
                    json:
                        #"{"totalPrice": 5, "countryCode": "ITA", "createdAt": "2024-01-12T20:11", "hasReliableTotal": true}"#
                )
            ),
            isFinal: true
        )
        #expect(events.first { $0.kind == .date }?.createdAt == "2024-12-01T20:11")
    }
}
