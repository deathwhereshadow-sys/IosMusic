import SwiftUI
import SwiftData

@main
struct OfflineMusicApp: App {
    @State private var player = AudioPlayer()
    @State private var importer = ImportController()
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: Track.self, Playlist.self)
        } catch {
            fatalError("Could not create the SwiftData container: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(player)
                .environment(importer)
                .modelContainer(container)
                .preferredColorScheme(.dark)   // dark by default
                .tint(Theme.accent)
        }
    }
}
