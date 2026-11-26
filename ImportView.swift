import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(ImportController.self) private var importer

    @State private var showPicker = false
    /// When set, the picked file receives this metadata (user attaches a file they own to an identified track).
    @State private var attachMetadata: TrackMetadata?

    private var audioTypes: [UTType] {
        var types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        if let flac = UTType(filenameExtension: "flac") { types.append(flac) }
        return types
    }

    var body: some View {
        @Bindable var importer = importer

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    linkCard(importer: $importer.input)
                    phaseCard
                    filesCard
                    legalCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: importer.phase)
            }
            .background(Theme.background)
            .navigationTitle("Import")
            .scrollDismissesKeyboard(.interactively)
            .fileImporter(isPresented: $showPicker, allowedContentTypes: audioTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result, !urls.isEmpty {
                    self.importer.importFiles(urls, metadata: attachMetadata, context: context)
                }
                attachMetadata = nil
            }
        }
        .miniPlayerInset()
    }

    // MARK: Link input

    private func linkCard(importer text: Binding<String>) -> some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Paste a link", systemImage: "link").font(.headline)

                HStack(spacing: 8) {
                    TextField("https://…", text: text)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { importer.submit() }
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    PasteButton(payloadType: String.self) { strings in
                        guard let s = strings.first else { return }
                        Task { @MainActor in importer.input = s }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                }

                Button {
                    importer.submit()
                } label: {
                    Text("Check Link").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(importer.input.trimmingCharacters(in: .whitespaces).isEmpty || importer.isBusy)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        ModeBadge(kind: .metadata)
                        Text("YouTube, Spotify: identify only").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        ModeBadge(kind: .download)
                        Text("Direct audio file links (.mp3 .m4a .wav .flac)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Phase-specific result

    @ViewBuilder
    private var phaseCard: some View {
        switch importer.phase {
        case .idle:
            EmptyView()

        case .resolving:
            card {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking up public track info…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .identified(let meta):
            card {
                VStack(alignment: .leading, spacing: 14) {
                    ModeBadge(kind: .metadata)
                    HStack(spacing: 14) {
                        AsyncImage(url: meta.artworkURL) { phase in
                            switch phase {
                            case .success(let img): img.resizable().scaledToFill()
                            default:
                                ZStack {
                                    Color.white.opacity(0.08)
                                    Image(systemName: "music.note").foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(width: 84, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(meta.title).font(.headline).lineLimit(2)
                            Text(meta.artist.isEmpty ? "Artist unknown" : meta.artist)
                                .font(.subheadline).foregroundStyle(.secondary)
                            if let album = meta.album {
                                Text(album).font(.caption).foregroundStyle(.secondary)
                            }
                            Text("Source: \(meta.origin.rawValue)" + (meta.enrichedWithITunes ? " + iTunes Search" : ""))
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 0)
                    }

                    Text("No audio was downloaded. \(meta.origin.rawValue) does not allow saving its audio, and this app does not bypass that. To listen offline, use \(meta.origin.rawValue)'s own offline feature, or add an audio file you already own and this info will be applied to it.")
                        .font(.footnote).foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Link(destination: meta.sourceURL) {
                            Label("Open in \(meta.origin.rawValue)", systemImage: "arrow.up.right.square")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            attachMetadata = meta
                            showPicker = true
                        } label: {
                            Label("Add My File", systemImage: "doc.badge.plus").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                }
            }

        case .directReady(let url, let verified):
            card {
                VStack(alignment: .leading, spacing: 12) {
                    ModeBadge(kind: .download)
                    Text(url.lastPathComponent.isEmpty ? url.host ?? "Audio file" : url.lastPathComponent)
                        .font(.headline).lineLimit(2)
                    Text(url.host ?? "").font(.subheadline).foregroundStyle(.secondary)
                    Text(verified
                         ? "This looks like a direct audio file. Tapping Download fetches the real file to your iPhone. The server must serve it publicly; links that need a login or permission will be refused."
                         : "This link isn't a recognized music service or audio file type. You can try it: the app only keeps the result if the server returns real, playable audio.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        importer.download(url, context: context)
                    } label: {
                        Label("Download Audio", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }

        case .downloading(let progress):
            card {
                VStack(alignment: .leading, spacing: 12) {
                    Label(progress > 0 ? "Downloading…" : "Working…", systemImage: "arrow.down.circle")
                        .font(.headline)
                    ProgressView(value: progress > 0 ? progress : nil)
                    HStack {
                        if progress > 0 { Text("\(Int(progress * 100))%").font(.footnote.monospacedDigit()).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Cancel", role: .cancel) { importer.cancel() }
                    }
                }
            }

        case .finished(let title):
            card {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                        .symbolEffect(.bounce, value: title)
                    Text("Added to Library").font(.headline)
                    Text(title).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let notice = importer.notice {
                        Text(notice).font(.footnote).foregroundStyle(.orange)
                    }
                    Button("Done") { importer.reset() }.buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
            }

        case .failed(let message):
            card {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Couldn't import", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundStyle(.orange)
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                    Button("Dismiss") { importer.reset() }.buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: Files

    private var filesCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Import from Files", systemImage: "folder").font(.headline)
                Text("Add MP3, M4A, WAV or FLAC files you own from Files, iCloud Drive, or another app.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    attachMetadata = nil
                    showPicker = true
                } label: {
                    Label("Choose Audio Files", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(importer.isBusy)
            }
        }
    }

    private var legalCard: some View {
        Text("Only import audio you have the right to use. Offline Music does not remove DRM, sign in to services, or circumvent subscription or platform restrictions.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct ModeBadge: View {
    enum Kind { case metadata, download }
    let kind: Kind

    var body: some View {
        Label(kind == .metadata ? "METADATA ONLY" : "AUDIO DOWNLOAD",
              systemImage: kind == .metadata ? "info.circle.fill" : "arrow.down.circle.fill")
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(kind == .metadata ? Color.blue : Color.green)
            .background((kind == .metadata ? Color.blue : Color.green).opacity(0.16), in: Capsule())
    }
}
