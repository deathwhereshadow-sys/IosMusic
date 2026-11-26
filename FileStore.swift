import Foundation

enum AudioFormat {
    /// Containers AVFoundation can play on iOS (MP3, M4A/AAC, WAV, FLAC, AIFF, CAF).
    static let supportedExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff", "caf"]

    static let mimeToExtension: [String: String] = [
        "audio/mpeg": "mp3", "audio/mp3": "mp3",
        "audio/mp4": "m4a", "audio/x-m4a": "m4a", "audio/m4a": "m4a",
        "audio/aac": "aac", "audio/aacp": "aac",
        "audio/wav": "wav", "audio/x-wav": "wav", "audio/wave": "wav", "audio/vnd.wave": "wav",
        "audio/flac": "flac", "audio/x-flac": "flac",
        "audio/aiff": "aiff", "audio/x-aiff": "aiff"
    ]

    static func isSupported(extension ext: String) -> Bool {
        supportedExtensions.contains(ext.lowercased())
    }
}

enum FileStore {
    static var musicDirectory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Music", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func url(for fileName: String) -> URL {
        musicDirectory.appendingPathComponent(fileName)
    }

    static func sanitize(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\?%*|\"<>:\n\r\t")
        let cleaned = name.components(separatedBy: bad).joined(separator: "_")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "track" : String(cleaned.prefix(120))
    }

    /// Returns a destination URL inside the music folder that does not collide with an existing file.
    static func uniqueDestination(for preferredName: String) -> URL {
        let safe = sanitize(preferredName)
        let ns = safe as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        var candidate = musicDirectory.appendingPathComponent(safe)
        var n = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            candidate = musicDirectory.appendingPathComponent(name)
            n += 1
        }
        return candidate
    }

    static func remove(fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }
}
