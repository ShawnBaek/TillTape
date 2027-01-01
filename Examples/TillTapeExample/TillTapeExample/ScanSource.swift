import CoreImage
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Where the receipt comes from. A video and the camera go through the same live scan.
enum ScanSource: Hashable {
    case photo(URL)
    case video(URL)
    case camera

    static let samplePhoto = Bundle.main.url(forResource: "SampleReceipt", withExtension: "jpg")
        .map(Self.photo)
    static let sampleVideo = Bundle.main.url(forResource: "SampleReceipt", withExtension: "mov")
        .map(Self.video)
}

/// A photo or video picked from the library, copied so it outlives the transfer.
struct PickedFile: Transferable {
    let url: URL
    let isVideo: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) {
            try Self(copying: $0.file, isVideo: true)
        }
        FileRepresentation(importedContentType: .image) {
            try Self(copying: $0.file, isVideo: false)
        }
    }

    private init(copying file: URL, isVideo: Bool) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let copy = Self.folder
            .appending(path: UUID().uuidString)
            .appendingPathExtension(file.pathExtension)
        try FileManager.default.copyItem(at: file, to: copy)
        url = copy
        self.isVideo = isVideo
    }

    private static let folder = URL.temporaryDirectory.appending(path: "PickedReceipts")

    /// Receipts hold personal data, so no copy stays after its scan.
    static func removeCopies() {
        try? FileManager.default.removeItem(at: folder)
    }

    var source: ScanSource { isVideo ? .video(url) : .photo(url) }
}

extension CGImage {
    /// Reads a photo file and turns it upright.
    static func upright(contentsOf url: URL) throws -> CGImage {
        guard
            let photo = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
            let image = CIContext().createCGImage(photo, from: photo.extent)
        else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }
}
