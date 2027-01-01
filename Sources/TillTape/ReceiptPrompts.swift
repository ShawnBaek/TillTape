import FoundationModels

/// Instructions and prompts for the on-device model. The schema of ``ReceiptReading`` reaches the
/// model with the prompt, so these hold only the reading rules.
enum ReceiptPrompts {
    static func session(
        localeInstruction: String,
        input: ReceiptModelInput,
        notesFormat: ReceiptNotesFormat,
        rows: [String]
    ) -> LanguageModelSession {
        LanguageModelSession(
            tools: [],
            instructions: Instructions {
                localeInstruction

                """
                Read receipt data from the \(input.sourceDescription).
                """

                ReceiptRules.shared.totalGuidance(for: rows)

                """
                Rules:
                - Fill only fields that are explicit in the \(input.sourceDescription). Use 0 for other amounts and an empty string for other text.
                - Never invent or estimate missing amounts.
                - If there is no explicit final paid total, set totalPrice 0 and hasReliableTotal false.
                - Prefer final paid total over subtotal, tax, discount, cash received, change, balance, or points.
                - Each OCR line is one printed row read left to right, so a label and its amount share a line: totalPrice is the amount on the same line as the final total label.
                - When labels and amounts are on separate lines instead, pair them by row order: the third label goes with the third amount.
                - A line that states the tax inside the total, such as a total that includes GST or VAT followed by the tax amount, is a tax line, not the total.
                - When a rounding line follows the total, the final paid total is the amount after rounding.
                - Only use amounts printed on this receipt. Never copy a number from these instructions.
                - For receipts with item columns, pair item names with the matching quantity and price columns by row order.
                - Do not list subtotal, service charge, GST, tax, rounding, cover, table, payment, or total lines as items.
                - Keep merchant names, item names, and addresses in the receipt language.
                - \(notesFormat.rule)
                """
            }
        )
    }

    /// The most tokens an answer to a receipt of this many rows may take.
    ///
    /// A few answers never end: the model starts to copy its instructions into the notes. Real
    /// answers take far fewer, at most 577 tokens in the receipt evaluation.
    static func maximumResponseTokens(rowCount: Int) -> Int {
        max(1000, 400 + 50 * rowCount)
    }

    /// Only what the prompt points at depends on the input, so an evaluation compares inputs and
    /// not wordings.
    static func prompt(for input: ReceiptModelInput, ocrLines: [String]) -> String {
        let text = ocrLines.joined(separator: "\n")
        return switch input {
        case .ocrText:
            """
            Read the receipt in this OCR text.
            OCR:
            \(text)
            """
        case .image:
            """
            Read the receipt in the attached photo. Ignore the background and other objects in \
            the photo.
            """
        case .imageAndOCRText:
            """
            Read the receipt in the attached photo. Ignore the background and other objects in \
            the photo.
            OCR text of the same photo follows. It can misread characters or split columns; when \
            it disagrees with the photo, trust the photo.
            OCR:
            \(text)
            """
        }
    }
}
