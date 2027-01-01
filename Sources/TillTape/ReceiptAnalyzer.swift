import CoreGraphics
import Foundation
import FoundationModels
import ImageIO

public enum ReceiptAnalyzerError: Error {
    case unsupportedReceiptLanguage(String)
    /// The model's answer was cut off before it had read a total. Another try can succeed.
    case unfinishedAnswer
}

/// One step of a streamed recognition. A custom UI can draw everything from these: the first
/// update carries the OCR result with line positions, later ones the fields found so far.
public struct ReceiptAnalysisUpdate: Sendable {
    public let event: ReceiptExtractionEvent?
    public let ocr: ReceiptOCRResult?
    public let receiptModel: ReceiptModel?
    public let isComplete: Bool

    public init(
        event: ReceiptExtractionEvent? = nil,
        ocr: ReceiptOCRResult? = nil,
        receiptModel: ReceiptModel? = nil,
        isComplete: Bool = false
    ) {
        self.event = event
        self.ocr = ocr
        self.receiptModel = receiptModel
        self.isComplete = isComplete
    }
}

/// Turns a receipt photo into structured data without using the network. Receipt contents are
/// never logged.
public struct ReceiptAnalyzer: Sendable {
    private let ocrReader: ReceiptOCRReader

    public init(ocrReader: ReceiptOCRReader = ReceiptOCRReader()) {
        self.ocrReader = ocrReader
    }

    /// Reads the receipt and returns once it is finished.
    ///
    /// It reads the same way as ``streamReceipt(from:orientation:preparedOCR:expectedCurrencyCode:input:notesFormat:)``.
    ///
    /// - Returns: What OCR read, and the receipt, which is nil when the photo shows no total.
    public func summaryReceipt(
        from image: CGImage,
        orientation: CGImagePropertyOrientation = .up,
        preparedOCR: ReceiptOCRResult? = nil,
        expectedCurrencyCode: String? = nil,
        input: ReceiptModelInput = .ocrText,
        notesFormat: ReceiptNotesFormat = .guideLines
    ) async throws -> (ocr: ReceiptOCRResult, receiptModel: ReceiptModel?) {
        var ocr: ReceiptOCRResult?
        var receipt: ReceiptModel?
        for try await update in streamReceipt(
            from: image,
            orientation: orientation,
            preparedOCR: preparedOCR,
            expectedCurrencyCode: expectedCurrencyCode,
            input: input,
            notesFormat: notesFormat
        ) {
            ocr = update.ocr ?? ocr
            receipt = update.receiptModel
        }
        try Task.checkCancellation()
        guard let ocr else { throw CancellationError() }
        return (ocr, receipt)
    }

    /// Reads the receipt and reports each field as soon as it is known.
    ///
    /// The last update carries the final receipt, or nil when there is no positive total.
    ///
    /// - Parameters:
    ///   - preparedOCR: Lines the user already highlighted; when nil the whole photo is read.
    ///   - expectedCurrencyCode: The ISO 4217 code that settles a symbol several currencies share,
    ///     such as "$", when nothing else on the receipt does. The currency of where the photo was
    ///     taken is the best choice. A receipt that says nothing about its currency has none in
    ///     the result, whatever is expected.
    ///   - input: What the model reads. An image input becomes ``ReceiptModelInput/ocrText`` when
    ///     the model cannot take images.
    public func streamReceipt(
        from image: CGImage,
        orientation: CGImagePropertyOrientation = .up,
        preparedOCR: ReceiptOCRResult? = nil,
        expectedCurrencyCode: String? = nil,
        input: ReceiptModelInput = .ocrText,
        notesFormat: ReceiptNotesFormat = .oneLine
    ) -> AsyncThrowingStream<ReceiptAnalysisUpdate, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let ocr: ReceiptOCRResult
                    if let preparedOCR {
                        ocr = preparedOCR
                    }
                    else {
                        ocr = try await ocrReader.requestBestOCR(image, orientation: orientation)
                    }
                    continuation.yield(.init(ocr: ocr))
                    try await extractReceipt(
                        from: ocr,
                        expectedCurrencyCode: expectedCurrencyCode,
                        input: input.resolved(hasImage: true),
                        notesFormat: notesFormat
                    ) {
                        continuation.yield($0)
                    }
                    continuation.finish()
                }
                catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The model reads printed rows, so each label is on its amount's line. The checks after it
    /// compare what it read with the OCR text.
    private func extractReceipt(
        from ocr: ReceiptOCRResult,
        expectedCurrencyCode: String?,
        input: ReceiptModelInput,
        notesFormat: ReceiptNotesFormat,
        yield: (ReceiptAnalysisUpdate) -> Void
    ) async throws {
        let textLines = ocr.recognizedText
        let rows = ocr.recognizedRows
        let localeInstruction: String
        do {
            localeInstruction = try receiptLocaleInstruction(for: textLines)
        }
        catch ReceiptAnalyzerError.unsupportedReceiptLanguage {
            localeInstruction = ""
        }
        let session = ReceiptPrompts.session(
            localeInstruction: localeInstruction,
            input: input,
            notesFormat: notesFormat
        )
        let promptText = ReceiptPrompts.prompt(for: input, ocrLines: rows)
        let prompt =
            input.includesImage
            ? Prompt {
                promptText
                Attachment(ocr.image).label("receipt photo")
            } : Prompt(promptText)

        var draft = ReceiptExtractionDraft()
        func apply(_ events: [ReceiptExtractionEvent]) {
            for event in events {
                draft.apply(event)
                yield(
                    .init(
                        event: event,
                        receiptModel: draft.receiptModel(allowIncompleteTotal: true)
                    )
                )
            }
        }

        var emitter = ReceiptReadingEventEmitter(
            keepsNotesOnOneLine: notesFormat == .oneLine,
            currencyResolver: ReceiptCurrencyResolver(
                lines: textLines,
                expectedCurrencyCode: expectedCurrencyCode
            ),
            ocrLines: textLines
        )
        var lastReading: ReceiptReading.PartiallyGenerated?
        let stream = session.streamResponse(
            to: prompt,
            generating: ReceiptReading.self,
            options: GenerationOptions(
                temperature: 0.1,
                maximumResponseTokens: ReceiptPrompts.maximumResponseTokens(rowCount: rows.count)
            )
        )
        do {
            for try await snapshot in stream {
                lastReading = snapshot.content
                apply(emitter.events(from: snapshot.content, isFinal: false))
            }
        }
        catch LanguageModelError.contextSizeExceeded where draft.hasPositiveTotal {
            // The fields read before the answer grew too long are kept.
        }
        if let lastReading {
            apply(emitter.lastEvents(from: lastReading))
            guard lastReading.hasReliableTotal != nil || draft.hasPositiveTotal else {
                throw ReceiptAnalyzerError.unfinishedAnswer
            }
        }
        apply(Self.corrections(to: draft, textLines: textLines))
        let ocrItems = ReceiptOCRLineItemExtractor.extractItems(from: textLines)
        if Self.shouldPreferOCRLineItems(ocrItems, over: draft.subItems) {
            draft.removeSubItems()
            apply(Self.itemEvents(from: ocrItems, fallbackCurrencyCode: draft.currencyCode))
        }
        draft.removeUnpurchasedItems(rows: rows)
        draft.correctQuantities(rows: rows)
        yield(
            .init(
                receiptModel: draft.hasPositiveTotal ? draft.receiptModel() : nil,
                isComplete: true
            )
        )
    }

    /// The printed amount that replaces a total OCR disproves, or nil when the total stands.
    static func printedTotalEvent(
        for draft: ReceiptExtractionDraft,
        ocrLines: [String]
    ) -> ReceiptExtractionEvent? {
        draft.totalPrice
            .flatMap {
                ReceiptTotalVerifier.correctedTotal(
                    $0,
                    currencyCode: draft.currencyCode,
                    ocrLines: ocrLines
                )
            }
            .map { ReceiptExtractionEvent(kind: .total, totalPrice: $0) }
    }

    /// The total and date that OCR shows to be different from what the model read.
    static func corrections(
        to draft: ReceiptExtractionDraft,
        textLines: [String]
    ) -> [ReceiptExtractionEvent] {
        var events: [ReceiptExtractionEvent] = []
        if let total = printedTotalEvent(for: draft, ocrLines: textLines) {
            events.append(total)
        }
        let createdAt = ReceiptOCRDateTimeExtractor.extractCreatedAt(from: textLines)
        if shouldPreferOCRCreatedAt(createdAt, over: draft.createdAt) {
            events.append(.init(kind: .date, createdAt: createdAt))
        }
        return events
    }

    private func receiptLocaleInstruction(
        for textLines: [String]
    ) throws -> String {
        guard
            let languageIdentifier =
                ReceiptLanguageDetector.dominantLanguageIdentifier(
                    from: textLines
                )
        else {
            return ""
        }

        let locale = Locale(identifier: languageIdentifier)
        guard SystemLanguageModel.default.supportsLocale(locale) else {
            throw ReceiptAnalyzerError.unsupportedReceiptLanguage(
                languageIdentifier
            )
        }

        return ReceiptLanguageDetector.localeInstruction(
            for: languageIdentifier
        )
    }

    private static func shouldPreferOCRCreatedAt(
        _ ocrCreatedAt: String?,
        over streamedCreatedAt: String?
    ) -> Bool {
        guard let ocrCreatedAt, !ocrCreatedAt.isEmpty else { return false }
        guard let streamedCreatedAt, !streamedCreatedAt.isEmpty else { return true }
        return isDateOnly(streamedCreatedAt) && !isDateOnly(ocrCreatedAt)
    }

    private static func itemEvents(
        from items: [ReceiptModel.ReceiptItemModel],
        fallbackCurrencyCode: String?
    ) -> [ReceiptExtractionEvent] {
        items
            .filter(ReceiptOCRLineItemExtractor.isLikelyItem)
            .map {
                itemEvent(from: $0, fallbackCurrencyCode: fallbackCurrencyCode)
            }
    }

    private static func shouldPreferOCRLineItems(
        _ ocrItems: [ReceiptModel.ReceiptItemModel],
        over streamedItems: [ReceiptModel.ReceiptItemModel]
    ) -> Bool {
        guard !ocrItems.isEmpty else { return false }
        guard !streamedItems.isEmpty else { return true }
        if ocrItems.count > streamedItems.count { return true }

        let ocrNames = ocrItems.compactMap { normalizedItemName($0.name) }
        let streamedNames = streamedItems.compactMap { normalizedItemName($0.name) }
        if ocrItems.count < streamedItems.count,
            ocrNames == Array(streamedNames.prefix(ocrNames.count))
        {
            return ocrItems.contains { $0.price != nil }
        }

        guard ocrItems.count == streamedItems.count,
            ocrNames == streamedNames
        else {
            return false
        }

        return ocrItems.contains { $0.price != nil }
    }

    private static func isDateOnly(_ value: String) -> Bool {
        value.range(
            of: #"^\d{4}-\d{2}-\d{2}$"#,
            options: .regularExpression
        ) != nil
    }

    private static func normalizedItemName(_ name: String?) -> String? {
        guard let name else { return nil }
        let normalized =
            name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized.isEmpty ? nil : normalized
    }

    private static func itemEvent(
        from item: ReceiptModel.ReceiptItemModel,
        fallbackCurrencyCode: String?
    ) -> ReceiptExtractionEvent {
        ReceiptExtractionEvent(
            kind: .item,
            currencyCode: item.currencyCode ?? fallbackCurrencyCode,
            itemName: item.name,
            itemPrice: item.price,
            itemQuantity: item.quantity
        )
    }
}
