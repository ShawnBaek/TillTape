import FoundationModels

/// Whether this device can recognize receipts right now. TillTape has no messages of its own, so
/// each app words and translates these cases itself.
public enum ReceiptRecognitionAvailability: Equatable, Sendable {
    case available
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    /// The system has not finished downloading its model. That download needs a connection once;
    /// recognition itself never does.
    case modelNotReady
    case unavailable

    public static var current: ReceiptRecognitionAvailability {
        switch SystemLanguageModel.default.availability {
        case .available: .available
        case .unavailable(.deviceNotEligible): .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled): .appleIntelligenceNotEnabled
        case .unavailable(.modelNotReady): .modelNotReady
        case .unavailable: .unavailable
        }
    }
}
