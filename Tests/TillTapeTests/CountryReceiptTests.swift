import CoreGraphics
import Foundation
import Testing

@testable import TillTape

/// Reads a made-up receipt from every country with Vision, without the on-device model.
@Suite("Country receipts")
struct CountryReceiptTests {
    @Test("Every country rule has a made-up receipt in its currency")
    func coverage() {
        let countries = ReceiptRules.shared.countries
        #expect(Set(DrawnReceipt.all.map(\.country)) == Set(countries.map(\.country)))
        for receipt in DrawnReceipt.all {
            let country = countries.first { $0.country == receipt.country }
            #expect(country?.currency == receipt.expected.currency, "\(receipt.country)")
        }
    }

    @Test("The total sits beside its label", arguments: DrawnReceipt.all)
    func level(receipt: DrawnReceipt) async throws {
        try await checkTotalRow(receipt, in: await ReceiptDrawingQueue.shared.draw(receipt.rows))
    }

    @Test("The total sits beside its label on tilted paper", arguments: DrawnReceipt.all)
    func tilted(receipt: DrawnReceipt) async throws {
        let index = DrawnReceipt.all.firstIndex { $0.country == receipt.country } ?? 0
        let degrees = index.isMultiple(of: 2) ? 5.0 : -5.0
        try await checkTotalRow(
            receipt,
            in: await ReceiptDrawingQueue.shared.draw(receipt.rows, tiltDegrees: degrees)
        )
    }

    @Test(
        "The total sits beside its label in a sideways photo",
        arguments: DrawnReceipt.all.filter { ["US", "KR", "TH"].contains($0.country) }
    )
    func sideways(receipt: DrawnReceipt) async throws {
        let upright = await ReceiptDrawingQueue.shared.draw(receipt.rows)
        try await checkTotalRow(
            receipt,
            in: try ReceiptOCRReader.redraw(upright, orientation: .left)
        )
    }

    private func checkTotalRow(_ receipt: DrawnReceipt, in image: CGImage) async throws {
        let rows = try await ReceiptOCRReader().requestBestOCR(image).selectableLines.map(\.text)
        let key = ReceiptTotalVerifier.key(receipt.expected.total)
        #expect(
            rows.contains {
                ReceiptRules.shared.printsTotalLabel($0)
                    && ReceiptTotalVerifier.amounts(in: [$0])[key] != nil
            },
            "\(rows)"
        )
    }
}
