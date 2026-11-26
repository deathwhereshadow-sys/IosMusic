import SwiftUI
import SwiftData
import PhotosUI

struct EditTrackView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let track: Track

    @State private var title: String
    @State private var artist: String
    @State private var album: String
    @State private var artworkData: Data?
    @State private var pickerItem: PhotosPickerItem?

    init(track: Track) {
        self.track = track
        _title = State(initialValue: track.title)
        _artist = State(initialValue: track.artist)
        _album = State(initialValue: track.album)
        _artworkData = State(initialValue: track.artworkData)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        ArtworkView(key: "edit-\(track.id.uuidString)-\(artworkData?.count ?? 0)", data: artworkData, size: 140, cornerRadius: 14)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)

                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label("Choose Artwork", systemImage: "photo")
                    }
                    if artworkData != nil {
                        Button("Remove Artwork", role: .destructive) { artworkData = nil }
                    }
                }

                Section("Details") {
                    TextField("Title", text: $title)
                    TextField("Artist", text: $artist)
                    TextField("Album", text: $album)
                }

                Section("File") {
                    LabeledContent("Format", value: track.fileExtension.uppercased())
                    LabeledContent("Duration", value: track.duration.clockString)
                    if let s = track.sourceURLString { LabeledContent("Source", value: s).lineLimit(1) }
                }
            }
            .navigationTitle("Edit Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        artworkData = Self.downscaledJPEG(data, maxSide: 1200)
                    }
                }
            }
        }
    }

    private func save() {
        track.title = title.trimmingCharacters(in: .whitespaces)
        let a = artist.trimmingCharacters(in: .whitespaces)
        track.artist = a.isEmpty ? "Unknown Artist" : a
        track.album = album.trimmingCharacters(in: .whitespaces)
        track.artworkData = artworkData
        try? context.save()
        ArtworkCache.invalidate()
        dismiss()
    }

    private static func downscaledJPEG(_ data: Data, maxSide: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.85)
    }
}
