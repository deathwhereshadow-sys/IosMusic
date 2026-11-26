import Foundation
import Observation
import SwiftData

/// Drives the Import screen. The phases make the difference between
/// *metadata lookup* (`identified`) and a *real audio download* (`downloading`) explicit.
@MainActor
@Observable
final class ImportController {
    enum Phase: Equatable {
        case idle
        case resolving
        /// Metadata retrieved from YouTube/Spotify. No audio has been downloaded.
        case identified(TrackMetadata)
        /// A direct audio link that can be downloaded. `verified` = the extension is a known audio type.
        case directReady(url: URL, verified: Bool)
        case downloading(progress: Double)
        case finished(title: String)
        case failed(String)
    }

    var input = ""
    var phase: Phase = .idle
    var notice: String?

    private var task: Task<Void, Never>?
    private let metadata = MetadataService()

    var isBusy: Bool {
        switch phase {
        case .resolving, .downloading: return true
        default: return false
        }
    }

    func reset() {
        task?.cancel()
        phase = .idle
        notice = nil
    }

    func cancel() {
        task?.cancel()
        phase = .idle
    }

    // MARK: Link handling

    func submit() {
        notice = nil
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else {
            phase = .failed("Enter a valid link starting with https://")
            return
        }

        switch LinkKind.classify(url) {
        case .youtube, .spotify:
            phase = .resolving
            task?.cancel()
            task = Task {
                do {
                    let meta = try await metadata.identify(url)
                    if !Task.isCancelled { phase = .identified(meta) }
                } catch {
                    if !Task.isCancelled { phase = .failed(error.localizedDescription) }
                }
            }
        case .directAudio:
            phase = .directReady(url: url, verified: true)
        case .unknown:
            phase = .directReady(url: url, verified: false)
        }
    }

    // MARK: Real download (direct audio links only)

    func download(_ url: URL, context: ModelContext) {
        task?.cancel()
        phase = .downloading(progress: 0)
        task = Task {
            do {
                let (temp, name) = try await DirectDownload.fetch(url) { [weak self] p in
                    Task { @MainActor in
                        guard let self else { return }
                        if case .downloading = self.phase { self.phase = .downloading(progress: p) }
                    }
                }
                let track = try await LibraryService.ingest(
                    file: temp, suggestedName: name, copy: false,
                    overrides: IngestOverrides(sourceURL: url), context: context
                )
                phase = .finished(title: track.title)
                input = ""
            } catch is CancellationError {
                phase = .idle
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
            }
        }
    }

    // MARK: Local files (Files app, iCloud Drive, etc.)

    /// Imports audio files the user picked. If `metadata` is given (from a YouTube/Spotify lookup),
    /// it is applied to the picked file as tags — this is how a user attaches a file they legally own.
    func importFiles(_ urls: [URL], metadata meta: TrackMetadata? = nil, context: ModelContext) {
        task?.cancel()
        phase = .downloading(progress: 0)   // reuse busy indicator for copying
        task = Task {
            var imported = 0
            var errors: [String] = []

            var overrides = IngestOverrides()
            if let meta {
                overrides.title = meta.title
                overrides.artist = meta.artist
                overrides.album = meta.album
                overrides.sourceURL = meta.sourceURL
                if let art = meta.artworkURL { overrides.artworkData = await ArtworkLoader.load(art) }
            }

            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    try await LibraryService.ingest(
                        file: url, copy: true,
                        overrides: urls.count == 1 ? overrides : IngestOverrides(),
                        context: context
                    )
                    imported += 1
                } catch {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }

            if imported > 0 {
                phase = .finished(title: imported == 1 ? "1 track" : "\(imported) tracks")
                notice = errors.isEmpty ? nil : errors.joined(separator: "\n")
            } else {
                phase = .failed(errors.joined(separator: "\n"))
            }
        }
    }

    /// Imports a file handed to the app via “Open in…” / Share sheet.
    func importOpenedFile(_ url: URL, context: ModelContext) {
        importFiles([url], context: context)
    }
}
