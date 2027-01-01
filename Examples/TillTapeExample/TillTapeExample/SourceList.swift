import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Chooses what to scan. Without a camera, as in the Simulator, a video takes its place.
struct SourceList: View {
    @State private var path: [ScanSource] = Self.launchSource.map { [$0] } ?? []
    @State private var pickedItem: PhotosPickerItem?
    @State private var couldNotOpen = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Live scan") {
                    if let sample = ScanSource.sampleVideo {
                        NavigationLink("Sample Video", value: sample)
                    }
                    PhotosPicker("Choose Video", selection: $pickedItem, matching: .videos)
                    NavigationLink("Camera", value: ScanSource.camera)
                        .disabled(!Self.hasCamera)
                }
                Section("Photo") {
                    if let sample = ScanSource.samplePhoto {
                        NavigationLink("Sample Photo", value: sample)
                    }
                    PhotosPicker("Choose Photo", selection: $pickedItem, matching: .images)
                }
            }
            .navigationTitle("TillTape")
            .navigationDestination(for: ScanSource.self) { ScanView(source: $0) }
            .onChange(of: path) { if path.isEmpty { PickedFile.removeCopies() } }
            .task(id: pickedItem) { await openPickedItem() }
            .alert("The file could not be opened.", isPresented: $couldNotOpen) {}
        }
    }

    private func openPickedItem() async {
        guard let item = pickedItem else { return }
        do {
            guard let file = try await item.loadTransferable(type: PickedFile.self) else {
                throw CocoaError(.fileReadUnknown)
            }
            path = [file.source]
        }
        catch is CancellationError { return }
        catch { couldNotOpen = true }
        pickedItem = nil
    }

    private static let hasCamera = AVCaptureDevice.default(for: .video) != nil

    /// The launch arguments `-scan video` and `-scan photo` open a sample at once. The value can
    /// also be the path of a photo or video.
    private static var launchSource: ScanSource? {
        switch UserDefaults.standard.string(forKey: "scan") {
        case nil: nil
        case "video": .sampleVideo
        case "photo": .samplePhoto
        case let path?:
            UTType(filenameExtension: URL(filePath: path).pathExtension)?.conforms(to: .image)
                == true ? .photo(URL(filePath: path)) : .video(URL(filePath: path))
        }
    }
}
