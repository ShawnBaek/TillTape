import SwiftUI
import TillTape
import TillTapeUI

/// Shows the frames with brackets on the paper, and the receipt as it is read.
struct ScanView: View {
    let source: ScanSource
    @State private var model = ScanModel()
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if let picture = model.picture {
                    Image(decorative: picture, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .overlay {
                            ReceiptPaperBrackets(
                                corners: model.corners,
                                isConfirmed: model.phase != .looking,
                                confirmedColor: .green
                            )
                        }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Scanned picture")
            ReceiptFields(phase: model.phase, receipt: model.receipt)
                .frame(maxHeight: 320)
        }
        .navigationTitle("Scan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Scan Again", systemImage: "arrow.clockwise") {
                model = ScanModel()
                attempt += 1
            }
        }
        .task(id: attempt) { await model.scan(source) }
    }
}

private struct ReceiptFields: View {
    let phase: ScanModel.Phase
    let receipt: ReceiptModel?

    var body: some View {
        List {
            LabeledContent("Status") { Text(status) }
            if let receipt {
                LabeledContent("Total") { Text(amount(receipt.totalPrice)) }
                LabeledContent("Merchant") { Text(receipt.title) }
                if let date = receipt.createdAt { LabeledContent("Date") { Text(date) } }
                ForEach(Array((receipt.subItems ?? []).enumerated()), id: \.offset) { _, item in
                    LabeledContent(item.name ?? "Item") { Text(item.price.map(amount) ?? "") }
                }
            }
        }
    }

    private var status: String {
        switch phase {
        case .looking: "Looking for a receipt"
        case .confirmed: "Receipt found"
        case .analyzing: "Reading"
        case .finished: "Done"
        case .failed(let reason): reason
        }
    }

    private func amount(_ value: Double) -> String {
        guard let code = receipt?.currencyCode, !code.isEmpty else { return value.formatted() }
        return value.formatted(.currency(code: code))
    }
}
