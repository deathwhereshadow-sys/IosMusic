import Foundation
import SwiftData

enum LibraryError: LocalizedError {
    case unsupportedFormat(String)
    case notPlayable

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let e):
            return "“.\(e)” is not a supported format. Supported: MP3, M4A/AAC, WAV, FLAC, AIFF, CAF."
        case .notPlayable:
            return "This file could not be played by iOS, so it was not added."
        }
    }
}

struct IngestOverrides {
    var title: String?
    var artist: String?
    var album: String?
    var artworkData: Data?
    var sourceURL: URL?
}

@MainActor
enum LibraryService {
    /// Moves/copies an audio file into the app's music folder, validates it is playable, reads tags and stores a Track.
    @discardableResult
    static func ingest(
        file: URL,
        suggestedName: String? = nil,
        copy: Bool,
        overrides: IngestOverrides = IngestOverrides(),
        context: ModelContext
    ) async throws -> Track {
        let name = suggestedName ?? file.lastPathComponent
        let ext = (name as NSString).pathExtension.lowercased()
        guard AudioFormat.isSupported(extension: ext) else { throw LibraryError.unsupportedFormat(ext) }

        let dest = FileStore.uniqueDestination(for: name)
        if copy {
            try FileManager.default.copyItem(at: file, to: dest)
        } else {
            try FileManager.default.moveItem(at: file, to: dest)
        }

        let embedded = await AudioMetadataReader.read(url: dest)
        guard embedded.isPlayable else {
            try? FileManager.default.removeItem(at: dest)
            throw LibraryError.notPlayable
        }

        let fallbackTitle = ((name as NSString).deletingPathExtension)
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespaces)

        let track = Track(
            title: nonEmpty(overrides.title) ?? embedded.title ?? fallbackTitle,
            artist: nonEmpty(overrides.artist) ?? embedded.artist ?? "Unknown Artist",
            album: nonEmpty(overrides.album) ?? embedded.album ?? "",
            fileName: dest.lastPathComponent,
            fileExtension: ext,
            duration: embedded.duration,
            artworkData: overrides.artworkData ?? embedded.artworkData,
            sourceURLString: overrides.sourceURL?.absoluteString
        )
        context.insert(track)
        try context.save()
        return track
    }

    static func delete(_ tracks: [Track], context: ModelContext, player: AudioPlayer) {
        let ids = Set(tracks.map(\.id))
        if let playlists = try? context.fetch(FetchDescriptor<Playlist>()) {
            for p in playlists { p.trackIDs.removeAll { ids.contains($0) } }
        }
        for t in tracks {
            FileStore.remove(fileName: t.fileName)
            context.delete(t)
        }
        try? context.save()
        player.handleDeleted(ids)
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
