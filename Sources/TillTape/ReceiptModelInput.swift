import Foundation
import FoundationModels

/// What the on-device model reads to find the receipt.
///
/// The app ships ``ocrText``. The image inputs exist so the evaluation in
/// `TillTapeEvaluation` can compare them with it on the same receipts, and the app adopts
/// one only if it scores at least as well.
public enum ReceiptModelInput: String, CaseIterable, Sendable {
    /// Vision OCR text only: the shipping path.
    case ocrText
    /// The receipt photo only. OCR still feeds the local fallbacks (line items, date, language),
    /// so this changes only what the model sees.
    case image
    /// The receipt photo with its OCR text, so the model can check one against the other.
    case imageAndOCRText

    /// Whether the model sees the photo.
    public var includesImage: Bool {
        self != .ocrText
    }

    /// Whether the model sees the OCR text.
    public var includesOCRText: Bool {
        self != .image
    }

    /// Whether the model can take images. A model without the vision capability falls back to
    /// ``ocrText``.
    public static func isImageInputSupported(
        by model: SystemLanguageModel = .default
    ) -> Bool {
        model.capabilities.contains(.vision)
    }

    /// The input to use when this one is requested: an image input becomes ``ocrText`` when
    /// there is no photo or the model cannot take images.
    public func resolved(
        hasImage: Bool,
        supportsImageInput: Bool
    ) -> ReceiptModelInput {
        guard includesImage else { return self }
        guard hasImage, supportsImageInput else { return .ocrText }
        return self
    }

    /// ``resolved(hasImage:supportsImageInput:)`` for the given model's capabilities.
    public func resolved(
        hasImage: Bool,
        model: SystemLanguageModel = .default
    ) -> ReceiptModelInput {
        resolved(
            hasImage: hasImage,
            supportsImageInput: Self.isImageInputSupported(by: model)
        )
    }

    /// How the instructions name what the model reads.
    var sourceDescription: String {
        switch self {
        case .ocrText: "OCR text"
        case .image: "receipt photo"
        case .imageAndOCRText: "receipt photo and its OCR text"
        }
    }
}
