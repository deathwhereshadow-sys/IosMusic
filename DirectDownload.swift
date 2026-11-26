import Foundation

enum DownloadError: LocalizedError {
    case insecureURL
    case platformLink
    case authenticationRequired(Int)
    case httpStatus(Int)
    case notAudio(String?)
    case unsupportedFormat
    case notPlayable

    var errorDescription: String? {
        switch self {
        case .insecureURL:
            return "Only secure https:// links can be downloaded."
        case .platformLink:
            return "YouTube and Spotify links are identified for metadata only. This app does not download audio from streaming platforms."
        case .authenticationRequired(let c):
            return "The server refused access (HTTP \(c)). This link needs a login or permission, which this app will not bypass."
        case .httpStatus(let c):
            return "The server responded with HTTP \(c)."
        case .notAudio(let t):
            return "This link does not serve an audio file" + (t.map { " (it returned \($0))." } ?? ".")
        case .unsupportedFormat:
            return "Unsupported audio format. Supported: MP3, M4A/AAC, WAV, FLAC, AIFF, CAF."
        case .notPlayable:
            return "The downloaded file could not be played, so it was discarded."
        }
    }
}

enum DownloadValidator {
    static func validate(_ http: HTTPURLResponse) throws {
        switch http.statusCode {
        case 401, 403, 407: throw DownloadError.authenticationRequired(http.statusCode)
        case 200..<300: break
        default: throw DownloadError.httpStatus(http.statusCode)
        }
        let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "")
            .split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard let mime, !mime.isEmpty else { return }   // missing header: verified by playability check later
        if mime.hasPrefix("audio/") && !mime.contains("mpegurl") { return }
        if mime == "application/octet-stream" || mime == "binary/octet-stream" { return }
        throw DownloadError.notAudio(mime)
    }
}

/// Real HTTP download of a file the server chooses to serve publicly. Sends no cookies or credentials.
final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<(URL, HTTPURLResponse), Error>?
    private var progress: (@Sendable (Double) -> Void)?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var validated = false
    private var failure: Error?
    private var tempURL: URL?

    func download(_ request: URLRequest, progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, HTTPURLResponse) {
        self.progress = progress
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.httpShouldSetCookies = false
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let s = URLSession(configuration: config, delegate: self, delegateQueue: queue)
        session = s

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(URL, HTTPURLResponse), Error>) in
                self.continuation = cont
                let t = s.downloadTask(with: request)
                self.task = t
                t.resume()
            }
        } onCancel: { [weak self] in
            self?.task?.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if !validated, let http = downloadTask.response as? HTTPURLResponse {
            validated = true
            do { try DownloadValidator.validate(http) } catch {
                failure = error
                downloadTask.cancel()
                return
            }
        }
        if totalBytesExpectedToWrite > 0 {
            progress?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let http = downloadTask.response as? HTTPURLResponse else { return }
        do {
            try DownloadValidator.validate(http)
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: location, to: dest)
            tempURL = dest
        } catch {
            failure = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        let cont = continuation
        continuation = nil

        if let failure {
            if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
            cont?.resume(throwing: failure)
        } else if let error {
            if (error as? URLError)?.code == .cancelled {
                cont?.resume(throwing: CancellationError())
            } else {
                cont?.resume(throwing: error)
            }
        } else if let tempURL, let http = task.response as? HTTPURLResponse {
            cont?.resume(returning: (tempURL, http))
        } else {
            cont?.resume(throwing: URLError(.badServerResponse))
        }
    }
}

enum DirectDownload {
    /// Downloads `url` to a temporary file and returns it together with a suggested file name that carries a supported extension.
    static func fetch(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> (tempFile: URL, fileName: String) {
        guard url.scheme?.lowercased() == "https" else { throw DownloadError.insecureURL }
        let kind = LinkKind.classify(url)
        guard kind != .youtube, kind != .spotify else { throw DownloadError.platformLink }

        var request = URLRequest(url: url)
        request.setValue("audio/*;q=1.0, */*;q=0.1", forHTTPHeaderField: "Accept")
        request.setValue("OfflineMusic/1.0", forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false

        let (temp, http) = try await FileDownloader().download(request, progress: progress)

        var name = http.suggestedFilename ?? url.lastPathComponent
        if name.isEmpty { name = "track" }
        let ns = name as NSString
        if !AudioFormat.isSupported(extension: ns.pathExtension) {
            let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "")
                .split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            guard let ext = AudioFormat.mimeToExtension[mime] else {
                try? FileManager.default.removeItem(at: temp)
                throw DownloadError.unsupportedFormat
            }
            name = ns.deletingPathExtension + "." + ext
        }
        return (temp, name)
    }
}
