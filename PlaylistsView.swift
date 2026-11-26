import SwiftUI
import SwiftData

struct PlaylistsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Playlist.createdAt) private var playlists: [Playlist]
    @Query private var tracks: [Track]

    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    FavoritesView()
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent.gradient)
                            Image(systemName: "heart.fill").foregroundStyle(.white)
                        }
                        .frame(width: 48, height: 48)
                        VStack(alignment: .leading) {
                            Text("Favorites").font(.body)
                            Text("\(tracks.filter(\.isFavorite).count) songs").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(Color.clear)

                ForEach(playlists) { playlist in
                    NavigationLink {
                        PlaylistDetailView(playlist: playlist)
                    } label: {
                        HStack(spacing: 12) {
                            PlaylistCover(playlist: playlist, tracks: tracks, size: 48)
                            VStack(alignment: .leading) {
                                Text(playlist.name).font(.body).lineLimit(1)
                                Text("\(playlist.trackIDs.count) songs").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                .onDelete { offsets in
                    for i in offsets { context.delete(playlists[i]) }
                    try? context.save()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { newName = ""; showNew = true } label: { Image(systemName: "plus") }
                }
            }
            .alert("New Playlist", isPresented: $showNew) {
                TextField("Name", text: $newName)
                Button("Create") { createPlaylist(named: newName) }
                Button("Cancel", role: .cancel) {}
            }
            .overlay {
                if playlists.isEmpty && tracks.isEmpty {
                    ContentUnavailableView("No Playlists", systemImage: "rectangle.stack", description: Text("Import some music, then tap + to create a playlist."))
                }
            }
        }
        .miniPlayerInset()
    }

    private func createPlaylist(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        context.insert(Playlist(name: trimmed))
        try? context.save()
    }
}

struct PlaylistCover: View {
    let playlist: Playlist
    let tracks: [Track]
    var size: CGFloat = 48

    var body: some View {
        let first = playlist.trackIDs.compactMap { id in tracks.first { $0.id == id } }.first(where: { $0.artworkData != nil })
        if let first {
            ArtworkView(key: first.id.uuidString, data: first.artworkData, size: size, cornerRadius: 8)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "music.note.list").foregroundStyle(.white.opacity(0.5))
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Favorites

struct FavoritesView: View {
    @Query(filter: #Predicate<Track> { $0.isFavorite }, sort: \Track.title) private var favorites: [Track]

    var body: some View {
        TrackCollectionView(title: "Favorites", tracks: favorites, playlist: nil)
    }
}

// MARK: - Playlist detail

struct PlaylistDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var playlist: Playlist
    @Query private var allTracks: [Track]

    @State private var renaming = false
    @State private var draftName = ""
    @State private var confirmDelete = false

    private var ordered: [Track] {
        let lookup = Dictionary(uniqueKeysWithValues: allTracks.map { ($0.id, $0) })
        return playlist.trackIDs.compactMap { lookup[$0] }
    }

    var body: some View {
        TrackCollectionView(title: playlist.name, tracks: ordered, playlist: playlist)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { draftName = playlist.name; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Playlist", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .alert("Rename Playlist", isPresented: $renaming) {
                TextField("Name", text: $draftName)
                Button("Save") {
                    let t = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { playlist.name = t; try? context.save() }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete this playlist?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Playlist", role: .destructive) {
                    context.delete(playlist)
                    try? context.save()
                    dismiss()
                }
            } message: { Text("Your songs stay in the library.") }
    }
}

/// Shared list for Favorites and playlists. When `playlist` is set, rows can be reordered and removed from it.
struct TrackCollectionView: View {
    @Environment(\.modelContext) private var context
    @Environment(AudioPlayer.self) private var player
    let title: String
    let tracks: [Track]
    let playlist: Playlist?

    var body: some View {
        let items = tracks.map(PlayerItem.init)

        List {
            if !tracks.isEmpty {
                HStack(spacing: 12) {
                    Button { player.play(items, startAt: 0, shuffled: false) } label: {
                        Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    Button { player.playShuffled(items) } label: {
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

            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button {
                    player.play(items, startAt: index, shuffled: nil)
                } label: {
                    TrackRow(track: track, isCurrent: player.current?.id == track.id, isPlaying: player.isPlaying)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .swipeActions(edge: .trailing) {
                    if let playlist {
                        Button(role: .destructive) {
                            playlist.trackIDs.removeAll { $0 == track.id }
                            try? context.save()
                        } label: { Label("Remove", systemImage: "minus.circle") }
                    } else {
                        Button { track.isFavorite = false; try? context.save() } label: {
                            Label("Unfavorite", systemImage: "heart.slash")
                        }
                        .tint(.gray)
                    }
                }
            }
            .onMove { from, to in
                guard let playlist else { return }
                playlist.trackIDs.move(fromOffsets: from, toOffset: to)
                try? context.save()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .overlay {
            if tracks.isEmpty {
                ContentUnavailableView(
                    "No Songs",
                    systemImage: playlist == nil ? "heart" : "music.note.list",
                    description: Text(playlist == nil
                        ? "Swipe right on a song in your library to favorite it."
                        : "In the Library, long-press a song and choose Add to Playlist.")
                )
            }
        }
        .toolbar {
            if playlist != nil && !tracks.isEmpty {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
        }
        // The mini player is provided by the enclosing NavigationStack (see miniPlayerInset()).
    }
}

// MARK: - Add to playlist

struct AddToPlaylistSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Playlist.createdAt) private var playlists: [Playlist]
    let track: Track

    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Button { newName = ""; showNew = true } label: {
                    Label("New Playlist…", systemImage: "plus.circle.fill")
                }
                ForEach(playlists) { playlist in
                    Button {
                        if !playlist.trackIDs.contains(track.id) { playlist.trackIDs.append(track.id) }
                        try? context.save()
                        dismiss()
                    } label: {
                        HStack {
                            Text(playlist.name)
                            Spacer()
                            if playlist.trackIDs.contains(track.id) {
                                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .alert("New Playlist", isPresented: $showNew) {
                TextField("Name", text: $newName)
                Button("Create") {
                    let t = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    context.insert(Playlist(name: t, trackIDs: [track.id]))
                    try? context.save()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
