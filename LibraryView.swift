import SwiftUI
import SwiftData

struct LibraryView: View {
    enum SortOption: String, CaseIterable, Identifiable {
        case recent = "Recently Added"
        case title = "Title"
        case artist = "Artist"
        case album = "Album"
        case mostPlayed = "Most Played"
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var context
    @Environment(AudioPlayer.self) private var player
    @Query private var tracks: [Track]

    @AppStorage("librarySort") private var sortRaw = SortOption.recent.rawValue
    @State private var search = ""
    @State private var favoritesOnly = false
    @State private var editing: Track?
    @State private var addingToPlaylist: Track?
    @State private var pendingDelete: Track?

    private var sort: SortOption { SortOption(rawValue: sortRaw) ?? .recent }

    private var visibleTracks: [Track] {
        var list = tracks
        if favoritesOnly { list = list.filter(\.isFavorite) }
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(q) ||
                $0.artist.localizedCaseInsensitiveContains(q) ||
                $0.album.localizedCaseInsensitiveContains(q)
            }
        }
        switch sort {
        case .recent:     return list.sorted { $0.addedAt > $1.addedAt }
        case .title:      return list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist:     return list.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .album:      return list.sorted { $0.album.localizedStandardCompare($1.album) == .orderedAscending }
        case .mostPlayed: return list.sorted { $0.playCount > $1.playCount }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if tracks.isEmpty {
                    ContentUnavailableView {
                        Label("No Music Yet", systemImage: "music.note")
                    } description: {
                        Text("Open the Import tab to add audio files you own or direct download links. Your music is stored on this iPhone and plays offline.")
                    }
                } else {
                    list
                }
            }
            .background(Theme.background)
            .navigationTitle("Library")
            .searchable(text: $search, prompt: "Songs, artists, albums")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: $sortRaw) {
                            ForEach(SortOption.allCases) { Text($0.rawValue).tag($0.rawValue) }
                        }
                        Toggle(isOn: $favoritesOnly) { Label("Favorites Only", systemImage: "heart") }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .sheet(item: $editing) { EditTrackView(track: $0) }
            .sheet(item: $addingToPlaylist) { AddToPlaylistSheet(track: $0).presentationDetents([.medium, .large]) }
            .confirmationDialog(
                "Delete “\(pendingDelete?.title ?? "")”?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete from iPhone", role: .destructive) {
                    if let t = pendingDelete { LibraryService.delete([t], context: context, player: player) }
                    pendingDelete = nil
                }
            } message: {
                Text("The audio file will be removed from this device.")
            }
        }
        .miniPlayerInset()
    }

    private var list: some View {
        let items = visibleTracks
        let queueItems = items.map(PlayerItem.init)

        return List {
            if !items.isEmpty {
                HStack(spacing: 12) {
                    Button { player.play(queueItems, startAt: 0, shuffled: false) } label: {
                        Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    Button { player.playShuffled(queueItems) } label: {
                        Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.white.opacity(0.12))
                .foregroundStyle(Theme.accent)
                .controlSize(.large)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                Button {
                    player.play(queueItems, startAt: index, shuffled: nil)
                } label: {
                    TrackRow(track: track, isCurrent: player.current?.id == track.id, isPlaying: player.isPlaying)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .swipeActions(edge: .leading) {
                    Button { track.isFavorite.toggle(); try? context.save() } label: {
                        Label(track.isFavorite ? "Unfavorite" : "Favorite", systemImage: track.isFavorite ? "heart.slash" : "heart")
                    }
                    .tint(Theme.accent)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { pendingDelete = track } label: { Label("Delete", systemImage: "trash") }
                }
                .contextMenu {
                    Button { player.playNext(PlayerItem(track)) } label: { Label("Play Next", systemImage: "text.insert") }
                    Button { player.addToQueue(PlayerItem(track)) } label: { Label("Add to Queue", systemImage: "text.append") }
                    Button { addingToPlaylist = track } label: { Label("Add to Playlist", systemImage: "text.badge.plus") }
                    Button { track.isFavorite.toggle(); try? context.save() } label: {
                        Label(track.isFavorite ? "Remove Favorite" : "Favorite", systemImage: track.isFavorite ? "heart.slash" : "heart")
                    }
                    Button { editing = track } label: { Label("Edit Info", systemImage: "pencil") }
                    Divider()
                    Button(role: .destructive) { pendingDelete = track } label: { Label("Delete", systemImage: "trash") }
                }
            }

            if items.isEmpty {
                ContentUnavailableView.search
                    .listRowBackground(Color.clear)
            } else {
                Text("\(items.count) \(items.count == 1 ? "song" : "songs")")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .animation(.default, value: items.map(\.id))
    }
}

struct TrackRow: View {
    let track: Track
    var isCurrent = false
    var isPlaying = false

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(key: track.id.uuidString, data: track.artworkData, size: 48, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body)
                    .foregroundStyle(isCurrent ? Theme.accent : .primary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isCurrent {
                Image(systemName: "waveform")
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            }
            if track.isFavorite {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(Theme.accent)
            }
            Text(track.duration.clockString)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}
