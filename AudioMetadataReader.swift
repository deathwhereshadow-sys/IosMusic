import AVFoundation

struct EmbeddedMetadata {
    var title: String?
    var artist: String?
    var album: String?
    var artworkData: Data?
    var duration: Double = 0
    var isPlayable = false
}

/// Reads tags embedded in a local audio file (ID3, iTunes atoms, etc.) via AVFoundation.
/// FLAC/WAV files often have little or no readable tag data; callers fall back to the file name.
enum AudioMetadataReader {
    static func read(url: URL) async -> EmbeddedMetadata {
        let asset = AVURLAsset(url: url)
        var result = EmbeddedMetadata()

        result.isPlayable = (try? await asset.load(.isPlayable)) ?? false
        if let d = try? await asset.load(.duration), d.isNumeric, d.seconds.isFinite {
            result.duration = max(0, d.seconds)
        }

        let items = (try? await asset.load(.commonMetadata)) ?? []

        func string(_ id: AVMetadataIdentifier) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first,
                  let value = try? await item.load(.stringValue) else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        result.title = await string(.commonIdentifierTitle)
        result.artist = await string(.commonIdentifierArtist)
        result.album = await string(.commonIdentifierAlbumName)

        if let art = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first {
            result.artworkData = try? await art.load(.dataValue)
        }
        return result
    }
}
