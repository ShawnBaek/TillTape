import Testing
import TillTape

@Suite("Receipt model input")
struct ReceiptModelInputTests {
    @Test("OCR text stays OCR text", arguments: [false, true], [false, true])
    func ocrTextIsKept(hasImage: Bool, supportsImageInput: Bool) {
        #expect(
            ReceiptModelInput.ocrText.resolved(
                hasImage: hasImage,
                supportsImageInput: supportsImageInput
            ) == .ocrText
        )
    }

    @Test(
        "An image input is used with a photo and a vision model",
        arguments: [ReceiptModelInput.image, .imageAndOCRText]
    )
    func imageInputIsKept(input: ReceiptModelInput) {
        #expect(input.resolved(hasImage: true, supportsImageInput: true) == input)
    }

    @Test(
        "An image input falls back to OCR text without a photo or a vision model",
        arguments: [ReceiptModelInput.image, .imageAndOCRText],
        [(false, true), (true, false), (false, false)]
    )
    func imageInputFallsBack(input: ReceiptModelInput, condition: (Bool, Bool)) {
        #expect(
            input.resolved(hasImage: condition.0, supportsImageInput: condition.1) == .ocrText
        )
    }

    @Test("What each input shows the model")
    func contents() {
        #expect(ReceiptModelInput.ocrText.includesOCRText)
        #expect(!ReceiptModelInput.ocrText.includesImage)
        #expect(ReceiptModelInput.image.includesImage)
        #expect(!ReceiptModelInput.image.includesOCRText)
        #expect(ReceiptModelInput.imageAndOCRText.includesImage)
        #expect(ReceiptModelInput.imageAndOCRText.includesOCRText)
    }
}
