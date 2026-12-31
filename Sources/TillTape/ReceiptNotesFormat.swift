/// How the model writes a receipt's notes. No other reading rule depends on it.
public enum ReceiptNotesFormat: Sendable {
    /// Everything on one line.
    case oneLine
    /// A transaction sentence, then optional Subtotal, Tip, Tax and Items lines.
    case guideLines

    /// The notes rule in the session's instructions.
    var rule: String {
        switch self {
        case .oneLine:
            "Keep notes on one line with no embedded newline characters."
        case .guideLines:
            "Write notes as a transaction sentence, then optional Subtotal/Tip/Tax lines, then optional Items lines."
        }
    }
}
