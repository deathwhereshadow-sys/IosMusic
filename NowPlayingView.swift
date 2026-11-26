import SwiftUI
import SwiftData
import AVKit

struct NowPlayingView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.modelContext) private var context
    @Query private var tracks: [Track]

    @State private var scrubValue: Double = 0
    @State private var scrubbing = false
    @State private var showQueue = false

    private var currentTrack: Track? {
        guard let id = player.current?.id else { return nil }
        return tracks.first { $0.id == id }
    }

    var body: some View {
        ZStack {
            background

            if let item = player.current {
                GeometryReader { geo in
                    let artSize = min(geo.size.width - 56, 360)

                    VStack(spacing: 0) {
                        Spacer(minLength: 12)

                        ArtworkView(key: item.id.uuidString, data: item.artworkData, size: artSize, cornerRadius: 16)
                            .scaleEffect(player.isPlaying ? 1.0 : 0.84)
                            .shadow(color: .black.opacity(player.isPlaying ? 0.5 : 0.25), radius: player.isPlaying ? 30 : 10, y: 16)
                            .animation(.spring(response: 0.5, dampingFraction: 0.7), value: player.isPlaying)
                            .id(item.id)
                            .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity), removal: .opacity))

                        Spacer(minLength: 24)

                        titleRow(item)
                            .padding(.horizontal, 28)

                        scrubber
                            .padding(.horizontal, 28)
                            .padding(.top, 20)

                        transport
                            .padding(.top, 14)

                        bottomBar
                            .padding(.horizontal, 40)
                            .padding(.top, 22)
                            .padding(.bottom, 16)
                    }
                    .frame(maxWidth: .infinity)
                }
                .animation(.easeInOut(duration: 0.35), value: item.id)
            } else {
                ContentUnavailableView("Nothing Playing", systemImage: "music.note")
            }
        }
        .foregroundStyle(.white)
        .sheet(isPresented: $showQueue) {
            QueueView().presentationDetents([.medium, .large])
        }
    }

    // MARK: Pieces

    private var background: some View {
        ZStack {
            Color.black
            if let item = player.current, let data = item.artworkData,
               let img = ArtworkCache.image(key: item.id.uuidString, data: data, maxPixel: 200) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 70)
                    .saturation(1.4)
                    .opacity(0.55)
                    .overlay(Color.black.opacity(0.25))
                    .id(item.id)
                    .transition(.opacity)
            } else {
                LinearGradient(colors: [Color(white: 0.18), .black], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: player.current?.id)
    }

    private func titleRow(_ item: PlayerItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.title3.weight(.bold)).lineLimit(1)
                Text(item.artist).font(.title3).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer()
            if let track = currentTrack {
                Button {
                    track.isFavorite.toggle()
                    try? context.save()
                } label: {
                    Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                        .font(.title2)
                        .foregroundStyle(track.isFavorite ? Theme.accent : .white)
                        .symbolEffect(.bounce, value: track.isFavorite)
                }
            }
        }
    }

    private var scrubber: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { scrubbing ? scrubValue : player.currentTime },
                    set: { scrubValue = $0 }
                ),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubValue = player.currentTime
                        scrubbing = true
                        player.beginScrub()
                    } else {
                        player.endScrub(to: scrubValue)
                        scrubbing = false
                    }
                }
            )
            .tint(.white)

            HStack {
                Text((scrubbing ? scrubValue : player.currentTime).clockString)
                Spacer()
                Text("-" + max(0, player.duration - (scrubbing ? scrubValue : player.currentTime)).clockString)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .font(.title3)
                    .foregroundStyle(player.shuffleEnabled ? Theme.accent : .white.opacity(0.7))
                    .frame(maxWidth: .infinity)
            }

            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 30)).frame(maxWidth: .infinity)
            }

            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 68))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(maxWidth: .infinity)
            }

            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 30)).frame(maxWidth: .infinity)
            }

            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode.symbol)
                    .font(.title3)
                    .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.7) : Theme.accent)
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, 20)
    }

    private var bottomBar: some View {
        HStack {
            AirPlayButton().frame(width: 36, height: 36)
            Spacer()
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet").font(.title3)
            }
            .buttonStyle(PressableStyle())
        }
    }
}

/// Subtle scale-on-press feedback.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - AirPlay

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor.white.withAlphaComponent(0.85)
        v.activeTintColor = UIColor(Theme.accent)
        v.prioritizesVideoDevices = false
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Queue

struct QueueView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let current = player.current {
                    Section("Now Playing") {
                        row(current, highlighted: true)
                    }
                }
                Section("Up Next") {
                    if player.upNext.isEmpty {
                        Text("Nothing queued").foregroundStyle(.secondary)
                    }
                    ForEach(Array(player.upNext.enumerated()), id: \.element.id) { offset, item in
                        Button {
                            if let i = player.currentIndex { player.jump(to: i + 1 + offset) }
                        } label: { row(item, highlighted: false) }
                        .buttonStyle(.plain)
                    }
                    .onDelete { player.removeFromUpNext(at: $0) }
                }
            }
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func row(_ item: PlayerItem, highlighted: Bool) -> some View {
        HStack(spacing: 12) {
            ArtworkView(key: item.id.uuidString, data: item.artworkData, size: 42, cornerRadius: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).foregroundStyle(highlighted ? Theme.accent : .primary).lineLimit(1)
                Text(item.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}
