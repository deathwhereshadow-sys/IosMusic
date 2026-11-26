import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(AudioPlayer.self) private var player
    @Environment(ImportController.self) private var importer
    @Environment(\.modelContext) private var context
    @State private var tab: Tab = .library

    enum Tab: Hashable { case library, playlists, importer }

    var body: some View {
        @Bindable var player = player

        TabView(selection: $tab) {
            LibraryView()
                .tabItem { Label("Library", systemImage: "music.note.list") }
                .tag(Tab.library)

            PlaylistsView()
                .tabItem { Label("Playlists", systemImage: "rectangle.stack.fill") }
                .tag(Tab.playlists)

            ImportView()
                .tabItem { Label("Import", systemImage: "arrow.down.circle.fill") }
                .tag(Tab.importer)
        }
        .sheet(isPresented: $player.showFullPlayer) {
            NowPlayingView()
                .presentationDragIndicator(.visible)
                .presentationBackground(.black)
        }
        .onAppear {
            player.onTrackStarted = { id in
                let descriptor = FetchDescriptor<Track>(predicate: #Predicate { $0.id == id })
                if let t = try? context.fetch(descriptor).first {
                    t.playCount += 1
                    try? context.save()
                }
            }
        }
        // “Open in Offline Music” from Files / Share sheet.
        .onOpenURL { url in
            guard url.isFileURL else { return }
            tab = .importer
            importer.importOpenedFile(url, context: context)
        }
    }
}

// MARK: - Mini player

extension View {
    /// Places the mini player just above the tab bar.
    func miniPlayerInset() -> some View { modifier(MiniPlayerInset()) }
}

private struct MiniPlayerInset: ViewModifier {
    @Environment(AudioPlayer.self) private var player

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if player.current != nil {
                    MiniPlayerView()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: player.current != nil)
    }
}

struct MiniPlayerView: View {
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        if let item = player.current {
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    ArtworkView(key: item.id.uuidString, data: item.artworkData, size: 44, cornerRadius: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(item.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture { player.showFullPlayer = true }

                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 40, height: 40)
                        .contentTransition(.symbolEffect(.replace))
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .frame(width: 40, height: 40)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: geo.size.width * progress, height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 1)
                }
                .allowsHitTesting(false)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        }
    }

    private var progress: Double {
        guard player.duration > 0 else { return 0 }
        return min(1, max(0, player.currentTime / player.duration))
    }
}
