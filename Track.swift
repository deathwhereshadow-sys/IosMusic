import Foundation
import SwiftData

/// A track whose audio file lives inside the app's Documents/Music folder.
/// Only the relative `fileName` is stored, because the app container path can change between installs/updates.
@Model
final class Track {
    @Attribute(.unique) var id: UUID
    var title: String
    var artist: String
    var album: String
    var fileName: String
    var fileExtension: String
    var duration: Double
    @Attribute(.externalStorage) var artworkData: Data?
    var addedAt: Date
    var isFavorite: Bool
    var playCount: Int
    var sourceURLString: String?

    init(
        id: UUID = UUID(),
        title: String,
        artist: String,
        album: String = "",
        fileName: String,
        fileExtension: String,
        duration: Double,
        artworkData: Data? = nil,
        addedAt: Date = .now,
        isFavorite: Bool = false,
        playCount: Int = 0,
        sourceURLString: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.fileName = fileName
        self.fileExtension = fileExtension
        self.duration = duration
        self.artworkData = artworkData
        self.addedAt = addedAt
        self.isFavorite = isFavorite
        self.playCount = playCount
        self.sourceURLString = sourceURLString
    }

    var fileURL: URL { FileStore.url(for: fileName) }
}

@Model
final class Playlist {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    /// Ordered list of track IDs (SwiftData relationships are unordered, so order is stored explicitly).
    var trackIDs: [UUID]

    init(id: UUID = UUID(), name: String, createdAt: Date = .now, trackIDs: [UUID] = []) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.trackIDs = trackIDs
    }
}
