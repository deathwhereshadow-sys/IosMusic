import AVFoundation
import Combine
import MediaPlayer
import Observation
import UIKit

/// Lightweight, value-type snapshot of a track used by the player queue.
struct PlayerItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let artist: String
    let album: String
    let fileName: String
    let artworkData: Data?
    let duration: Double

    var url: URL { FileStore.url(for: fileName) }

    init(_ t: Track) {
        id = t.id; title = t.title; artist = t.artist; album = t.album
        fileName = t.fileName; artworkData = t.artworkData; duration = t.duration
    }
}

enum RepeatMode: CaseIterable {
    case off, all, one
    var next: RepeatMode {
        switch self { case .off: return .all; case .all: return .one; case .one: return .off }
    }
    var symbol: String { self == .one ? "repeat.1" : "repeat" }
}

@MainActor
@Observable
final class AudioPlayer {
    // MARK: Observable state
    private(set) var queue: [PlayerItem] = []
    private(set) var currentIndex: Int?
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var shuffleEnabled = false
    private(set) var repeatMode: RepeatMode = .off
    var showFullPlayer = false

    var current: PlayerItem? {
        guard let i = currentIndex, queue.indices.contains(i) else { return nil }
        return queue[i]
    }
    var upNext: [PlayerItem] {
        guard let i = currentIndex, i + 1 < queue.count else { return [] }
        return Array(queue[(i + 1)...])
    }

    /// Called whenever a track starts playing (used for play counts).
    @ObservationIgnored var onTrackStarted: ((UUID) -> Void)?

    // MARK: Private
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var originalOrder: [PlayerItem] = []
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var isScrubbing = false
    @ObservationIgnored private var sessionConfigured = false

    init() {
        player.automaticallyWaitsToMinimizeStalling = false
        configureSession()
        observePlayer()
        observeSystemEvents()
        configureRemoteCommands()
    }

    // MARK: - Audio session (background playback)

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            sessionConfigured = true
        } catch {
            print("AVAudioSession category error: \(error)")
        }
    }

    private func activateSession() {
        if !sessionConfigured { configureSession() }
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: - Queue control

    /// Replace the queue with `items` and start at `startIndex` of the given (unshuffled) list.
    func play(_ items: [PlayerItem], startAt startIndex: Int = 0, shuffled: Bool? = nil) {
        guard items.indices.contains(startIndex) else { return }
        if let shuffled { shuffleEnabled = shuffled }
        originalOrder = items
        let start = items[startIndex]
        if shuffleEnabled {
            var rest = items
            rest.remove(at: startIndex)
            queue = [start] + rest.shuffled()
        } else {
            queue = items
        }
        load(index: queue.firstIndex(of: start) ?? 0)
    }

    func playShuffled(_ items: [PlayerItem]) {
        guard !items.isEmpty else { return }
        shuffleEnabled = true
        let startIndex = Int.random(in: 0..<items.count)
        play(items, startAt: startIndex, shuffled: true)
    }

    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        load(index: index)
    }

    func playNext(_ item: PlayerItem) {
        guard let i = currentIndex else { play([item]); return }
        queue.insert(item, at: i + 1)
        originalOrder.append(item)
    }

    func addToQueue(_ item: PlayerItem) {
        if queue.isEmpty { play([item]); return }
        queue.append(item)
        originalOrder.append(item)
    }

    func removeFromUpNext(at offsets: IndexSet) {
        guard let i = currentIndex else { return }
        for offset in offsets.sorted(by: >) {
            let index = offset + i + 1
            if queue.indices.contains(index) { queue.remove(at: index) }
        }
    }

    func handleDeleted(_ ids: Set<UUID>) {
        let wasCurrent = current.map { ids.contains($0.id) } ?? false
        let currentID = current?.id
        queue.removeAll { ids.contains($0.id) }
        originalOrder.removeAll { ids.contains($0.id) }
        if wasCurrent {
            stop()
        } else if let currentID {
            currentIndex = queue.firstIndex { $0.id == currentID }
        }
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        originalOrder = []
        currentIndex = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        showFullPlayer = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Transport

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func resume() {
        guard current != nil else { return }
        activateSession()
        player.play()
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        updateNowPlaying()
    }

    func next() { advance(automatic: false) }

    func previous() {
        guard let i = currentIndex else { return }
        if currentTime > 3 || (i == 0 && repeatMode != .all) {
            seek(to: 0)
        } else if i > 0 {
            load(index: i - 1)
        } else {
            load(index: queue.count - 1)
        }
    }

    func seek(to seconds: Double) {
        let t = CMTime(seconds: max(0, min(seconds, duration > 0 ? duration : seconds)), preferredTimescale: 600)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = t.seconds
                self.updateNowPlaying()
            }
        }
        currentTime = t.seconds
    }

    func beginScrub() { isScrubbing = true }
    func endScrub(to seconds: Double) {
        seek(to: seconds)
        isScrubbing = false
    }

    func skip(by seconds: Double) { seek(to: currentTime + seconds) }

    func toggleShuffle() {
        shuffleEnabled.toggle()
        guard let cur = current else { return }
        if shuffleEnabled {
            var rest = queue
            if let i = currentIndex { rest.remove(at: i) }
            queue = [cur] + rest.shuffled()
            currentIndex = 0
        } else {
            let remaining = originalOrder.filter { o in queue.contains(where: { $0.id == o.id }) }
            queue = remaining
            currentIndex = queue.firstIndex { $0.id == cur.id }
        }
    }

    func cycleRepeat() { repeatMode = repeatMode.next }

    // MARK: - Loading / advancing

    private func load(index: Int, attempts: Int = 0) {
        guard queue.indices.contains(index) else { return }
        let item = queue[index]

        guard FileManager.default.fileExists(atPath: item.url.path) else {
            // File went missing; skip it, but never loop forever.
            guard attempts < queue.count else { stop(); return }
            let id = item.id
            queue.remove(at: index)
            originalOrder.removeAll { $0.id == id }
            if queue.isEmpty { stop(); return }
            load(index: min(index, queue.count - 1), attempts: attempts + 1)
            return
        }

        currentIndex = index
        currentTime = 0
        duration = item.duration

        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        let avItem = AVPlayerItem(url: item.url)
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: avItem, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.itemDidFinish() }
        }
        player.replaceCurrentItem(with: avItem)

        // Prefer the real duration reported by the asset.
        Task { [weak self] in
            if let d = try? await avItem.asset.load(.duration), d.isNumeric, d.seconds > 0 {
                await MainActor.run {
                    if self?.current?.id == item.id { self?.duration = d.seconds; self?.updateNowPlaying() }
                }
            }
        }

        activateSession()
        player.play()
        updateNowPlaying()
        onTrackStarted?(item.id)
    }

    private func itemDidFinish() {
        if repeatMode == .one {
            seek(to: 0)
            player.play()
        } else {
            advance(automatic: true)
        }
    }

    private func advance(automatic: Bool) {
        guard let i = currentIndex, !queue.isEmpty else { return }
        if i + 1 < queue.count {
            load(index: i + 1)
        } else if repeatMode == .all {
            load(index: 0)
        } else if automatic {
            // End of queue: stop at the beginning of the last track, paused.
            player.pause()
            seek(to: 0)
        }
    }

    // MARK: - Observers

    private func observePlayer() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.isScrubbing, time.isNumeric else { return }
                self.currentTime = max(0, time.seconds)
            }
        }

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                Task { @MainActor in
                    guard let self else { return }
                    self.isPlaying = (status != .paused)
                    self.updateNowPlaying()
                }
            }
            .store(in: &cancellables)
    }

    private func observeSystemEvents() {
        let nc = NotificationCenter.default

        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let optRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume)
            Task { @MainActor in
                if type == .ended, shouldResume { self?.resume() }
            }
        }

        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            // Headphones unplugged / AirPlay lost: pause, like Apple Music does.
            if reason == .oldDeviceUnavailable {
                Task { @MainActor in self?.pause() }
            }
        }
    }

    // MARK: - Lock screen / Control Center

    private func configureRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()

        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }; return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }; return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }; return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }; return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }; return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let pos = e.positionTime
            Task { @MainActor in self?.seek(to: pos) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let item = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.artist,
            MPMediaItemPropertyAlbumTitle: item.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]
        if let data = item.artworkData, let image = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
