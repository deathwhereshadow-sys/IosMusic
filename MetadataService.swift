import Foundation
import UIKit

// MARK: - Link classification

enum LinkKind: Equatable {
    case youtube, spotify, directAudio, unknown

    static func classify(_ url: URL) -> LinkKind {
        let host = (url.host ?? "").lowercased()
        if host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com") { return .youtube }
        if host == "spotify.link" || host == "spotify.com" || host.hasSuffix(".spotify.com") { return .spotify }
        if AudioFormat.isSupported(extension: url.pathExtension) { return .directAudio }
        return .unknown
    }
}

// MARK: - Result type

/// Descriptive information about a track. Retrieving this NEVER downloads audio.
struct TrackMetadata: Equatable {
    enum Origin: String { case youtube = "YouTube", spotify = "Spotify" }

    var title: String
    var artist: String
    var album: String?
    var artworkURL: URL?
    var origin: Origin
    var sourceURL: URL
    var enrichedWithITunes = false
}

enum MetadataError: LocalizedError {
    case notATrack
    case notFound
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notATrack: return "Only links to a single track or video can be identified."
        case .notFound: return "No public information was found for this link. It may be private or removed."
        case .network(let m): return "Network problem: \(m)"
        }
    }
}

// MARK: - Service

/// Uses only free, public, key-less endpoints:
/// - YouTube oEmbed (title, channel, thumbnail)
/// - Spotify oEmbed (title, thumbnail) + public page <meta> tags (artist, best effort)
/// - iTunes Search API (optional enrichment: artist, album, high-res artwork)
struct MetadataService {
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) OfflineMusic/1.0"]
        return URLSession(configuration: c)
    }()

    func identify(_ url: URL) async throws -> TrackMetadata {
        let base: TrackMetadata
        switch LinkKind.classify(url) {
        case .youtube: base = try await youTube(url)
        case .spotify: base = try await spotify(url)
        default: throw MetadataError.notFound
        }
        return await enrich(base)
    }

    // MARK: YouTube

    private struct OEmbed: Decodable {
        let title: String
        let author_name: String?
        let thumbnail_url: String?
    }

    private func youTube(_ url: URL) async throws -> TrackMetadata {
        guard let canonical = Self.canonicalYouTubeURL(url) else { throw MetadataError.notATrack }
        var comps = URLComponents(string: "https://www.youtube.com/oembed")!
        comps.queryItems = [.init(name: "url", value: canonical.absoluteString), .init(name: "format", value: "json")]
        let oembed: OEmbed = try await getJSON(comps.url!)

        let channel = Self.cleanChannel(oembed.author_name ?? "")
        let parsed = Self.splitArtistTitle(Self.cleanTitle(oembed.title), fallbackArtist: channel)
        return TrackMetadata(
            title: parsed.title,
            artist: parsed.artist,
            album: nil,
            artworkURL: oembed.thumbnail_url.flatMap(URL.init(string:)),
            origin: .youtube,
            sourceURL: url
        )
    }

    static func canonicalYouTubeURL(_ url: URL) -> URL? {
        let host = (url.host ?? "").lowercased()
        var videoID: String?
        if host == "youtu.be" {
            videoID = url.pathComponents.dropFirst().first
        } else if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            videoID = comps.queryItems?.first(where: { $0.name == "v" })?.value
            if videoID == nil {
                let parts = url.pathComponents
                if let i = parts.firstIndex(where: { ["shorts", "embed", "live"].contains($0) }), i + 1 < parts.count {
                    videoID = parts[i + 1]
                }
            }
        }
        guard let id = videoID, !id.isEmpty else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(id)")
    }

    // MARK: Spotify

    private func spotify(_ original: URL) async throws -> TrackMetadata {
        var url = original
        if (url.host ?? "").lowercased() == "spotify.link" {
            // Short links redirect to open.spotify.com; URLSession follows public redirects.
            let (_, resp) = try await dataRequest(url)
            if let final = resp.url { url = final }
        }
        guard url.pathComponents.contains("track") else { throw MetadataError.notATrack }

        // Drop tracking query items for a stable canonical URL.
        var clean = URLComponents(url: url, resolvingAgainstBaseURL: false)
        clean?.query = nil
        let canonical = clean?.url ?? url

        var comps = URLComponents(string: "https://open.spotify.com/oembed")!
        comps.queryItems = [.init(name: "url", value: canonical.absoluteString)]
        let oembed: OEmbed = try await getJSON(comps.url!)
        let title = oembed.title.trimmingCharacters(in: .whitespacesAndNewlines)

        // Best effort: the public page's og:description is usually "Artist · Song · Year".
        var artist = ""
        if let (data, _) = try? await dataRequest(canonical),
           let html = String(data: data, encoding: .utf8),
           let desc = Self.metaContent(property: "og:description", in: html) {
            artist = Self.artist(fromSpotifyDescription: desc, title: title)
        }

        return TrackMetadata(
            title: title,
            artist: artist,
            album: nil,
            artworkURL: oembed.thumbnail_url.flatMap(URL.init(string:)),
            origin: .spotify,
            sourceURL: original
        )
    }

    static func metaContent(property: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let patterns = [
            "<meta[^>]+property=\"\(escaped)\"[^>]+content=\"([^\"]*)\"",
            "<meta[^>]+content=\"([^\"]*)\"[^>]+property=\"\(escaped)\""
        ]
        for p in patterns {
            if let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
               let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: html) {
                return decodeEntities(String(html[r]))
            }
        }
        return nil
    }

    static func artist(fromSpotifyDescription desc: String, title: String) -> String {
        let parts = desc.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespaces) }
        for part in parts where !part.isEmpty {
            if part.caseInsensitiveCompare(title) == .orderedSame { continue }
            if part.range(of: "^\\d{4}$", options: .regularExpression) != nil { continue }
            if let r = part.range(of: " by ", options: .caseInsensitive) { return String(part[r.upperBound...]) }
            if part.lowercased().hasPrefix("listen to") { continue }
            return part
        }
        return ""
    }

    static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    // MARK: Title cleaning

    static func cleanTitle(_ raw: String) -> String {
        let noise = "\\s*[\\(\\[\\{][^\\)\\]\\}]*(official|lyric|video|audio|visuali[sz]er|\\bhd\\b|\\bhq\\b|4k|m/v|clip|remaster)[^\\)\\]\\}]*[\\)\\]\\}]"
        return raw.replacingOccurrences(of: noise, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cleanChannel(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\s*-\\s*Topic$", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "VEVO$", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func splitArtistTitle(_ title: String, fallbackArtist: String) -> (artist: String, title: String) {
        for sep in [" - ", " – ", " — "] {
            if let r = title.range(of: sep) {
                let left = String(title[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                let right = String(title[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !left.isEmpty, !right.isEmpty { return (left, right) }
            }
        }
        return (fallbackArtist, title)
    }

    // MARK: iTunes Search enrichment (optional, public, no key)

    private struct ITunesResponse: Decodable { let results: [ITunesTrack] }
    private struct ITunesTrack: Decodable {
        let trackName: String?
        let artistName: String?
        let collectionName: String?
        let artworkUrl100: String?
    }

    private func enrich(_ meta: TrackMetadata) async -> TrackMetadata {
        let term = [meta.artist, meta.title].filter { !$0.isEmpty }.joined(separator: " ")
        guard !term.isEmpty, var comps = URLComponents(string: "https://itunes.apple.com/search") else { return meta }
        comps.queryItems = [
            .init(name: "term", value: term),
            .init(name: "media", value: "music"),
            .init(name: "entity", value: "song"),
            .init(name: "limit", value: "10")
        ]
        guard let url = comps.url,
              let response: ITunesResponse = try? await getJSON(url) else { return meta }

        let wantTitle = Self.normalize(meta.title)
        let wantArtist = Self.normalize(meta.artist)

        // Require a title match and (when we know the artist) an artist overlap, to avoid wrong matches.
        let match = response.results.first { r in
            guard let name = r.trackName, let artist = r.artistName else { return false }
            let t = Self.normalize(name), a = Self.normalize(artist)
            let titleOK = t == wantTitle || (!wantTitle.isEmpty && (t.contains(wantTitle) || wantTitle.contains(t)))
            let artistOK = wantArtist.isEmpty || a.contains(wantArtist) || wantArtist.contains(a)
            return titleOK && artistOK
        }
        guard let m = match else { return meta }

        var out = meta
        out.title = m.trackName ?? meta.title
        out.artist = m.artistName ?? meta.artist
        out.album = m.collectionName
        if let art = m.artworkUrl100?.replacingOccurrences(of: "100x100bb", with: "600x600bb"),
           let artURL = URL(string: art) {
            out.artworkURL = artURL
        }
        out.enrichedWithITunes = true
        return out
    }

    static func normalize(_ s: String) -> String {
        let allowed = s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(allowed))
            .split(separator: " ").joined(separator: " ")
    }

    // MARK: Networking helpers

    private func dataRequest(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse else { throw MetadataError.notFound }
            guard (200..<300).contains(http.statusCode) else { throw MetadataError.notFound }
            return (data, http)
        } catch let e as MetadataError {
            throw e
        } catch {
            throw MetadataError.network(error.localizedDescription)
        }
    }

    private func getJSON<T: Decodable>(_ url: URL) async throws -> T {
        let (data, _) = try await dataRequest(url)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw MetadataError.notFound }
    }
}

// MARK: - Artwork

enum ArtworkLoader {
    /// Downloads a public cover image (only image bytes; validated by decoding).
    static func load(_ url: URL) async -> Data? {
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              data.count < 15_000_000,
              UIImage(data: data) != nil else { return nil }
        return data
    }
}
