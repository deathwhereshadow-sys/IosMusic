# Offline Music

A native SwiftUI iOS music player. Import audio you are allowed to keep, organise it, and play it offline
with background playback, lock-screen controls and AirPlay.

- iOS 17+ · Swift 5 · SwiftUI + SwiftData + AVFoundation · **no third-party dependencies, no paid APIs**
- Dark mode by default, Apple Music–style UI (mini player, full-screen player sheet, queue)

> **Status:** every file was syntax-checked (Swift parser) and the `.xcodeproj` was validated, but this project was
> written on a Linux machine with no Swift compiler, so it has **not been compiled or run**. Expect to fix, at most,
> a few small compiler messages on the first build. See *Troubleshooting*.

## Metadata lookup vs. real downloads (what the app actually does)

| You paste… | What happens | Audio saved? |
|---|---|---|
| YouTube link (`youtube.com`, `youtu.be`, `music.youtube.com`) | Public **oEmbed** lookup → title, channel (used as artist), thumbnail. Optional match on the free **iTunes Search API** for artist/album/hi-res artwork. | **No.** Metadata only. |
| Spotify track link (`open.spotify.com/track/…`, `spotify.link`) | Public **oEmbed** → title + cover. Artist is read from the public page’s `og:description` (best effort). Optional iTunes Search match. | **No.** Metadata only. |
| Direct audio URL (`https://…/song.mp3`, `.m4a`, `.wav`, `.flac`, …) | **Real HTTPS download** with progress and cancel. The response is validated (status, Content-Type), the file must be a playable audio file, then it is stored and tagged. | **Yes.** |
| Any other link | You may “try” it; it is kept only if the server returns real, playable audio. HTML pages, HLS playlists, etc. are rejected. | Only if real audio |

For an identified YouTube/Spotify track the app offers **Open in YouTube/Spotify** (use their own offline features) and
**Add My File**: pick an audio file you already own and the looked-up title/artist/artwork are applied to it.

The app never signs in to a service, sends cookies/credentials, removes DRM, or works around subscriptions or
platform terms. A 401/403 response is reported as “requires permission”, not retried. Only `https://` downloads are allowed
(App Transport Security is left at its secure default).

## Features

- **Library**: search (title/artist/album), sort (recent, title, artist, album, most played), favorites filter,
  swipe to favorite/delete, context menu (play next, add to queue, add to playlist, edit info).
- **Playlists & Favorites**: create, rename, delete, reorder, remove songs.
- **Player**: play/pause, previous/next, seek bar, shuffle, repeat (off/all/one), queue (“Up Next”),
  AirPlay route picker, background audio, lock-screen / Control Center controls with artwork and scrubbing,
  pauses when headphones are unplugged, resumes after interruptions.
- **Formats**: MP3, M4A/AAC, WAV, FLAC, AIFF, CAF (whatever iOS can decode; unplayable files are rejected on import).
- **Import from Files**, and **Share → Open in Offline Music** from other apps.
- Edit title/artist/album and artwork (Photos picker).

## Build and run

1. Install **Xcode 16 or newer** (Mac App Store). iOS 17+ device or simulator.
2. Open `OfflineMusic.xcodeproj`.
3. Select the **OfflineMusic** target → **Signing & Capabilities**:
   - tick *Automatically manage signing*, choose your **Team** (a free Apple ID works: Xcode → Settings → Accounts → add it);
   - change **Bundle Identifier** to something unique, e.g. `com.yourname.OfflineMusic`.
4. Pick an iPhone simulator and press **Run (⌘R)** to try it immediately.

If the project file ever misbehaves: `python3 tools/gen_pbxproj.py` regenerates it, or `xcodegen generate` using `project.yml`.

## Install on a real iPhone

1. Connect the iPhone with a cable (or enable wireless debugging), unlock it, tap **Trust This Computer**.
2. On the iPhone: **Settings → Privacy & Security → Developer Mode → On**, then restart when asked.
3. In Xcode choose your iPhone in the device menu and press **Run**.
4. First launch with a free Apple ID: **Settings → General → VPN & Device Management → your Apple ID → Trust**.
   Free-account builds expire after 7 days; run again from Xcode to refresh. A paid developer account lasts a year.

No special entitlements or capabilities are needed: background audio is the `audio` entry in `UIBackgroundModes` (Info.plist).

## Test checklist (real device)

1. **Direct download:** Import → paste a public HTTPS audio file URL (for example a Creative Commons track you have found, or a file on your own server) → *Check Link* → *Download Audio*. Progress appears, the track shows in Library with a duration.
2. **Files import:** Import → *Choose Audio Files* → pick MP3/M4A/WAV/FLAC files. Artwork/title come from embedded tags when present.
3. **Metadata only:** paste a YouTube or Spotify track link → card shows title/artist/artwork with the blue **METADATA ONLY** badge and no audio is added.
4. **Offline:** turn on Airplane Mode and play from the Library.
5. **Background/lock screen:** start a song, lock the phone: artwork, title, play/pause, next/previous and the scrubber work.
6. **Interruptions:** play, then receive a call or alarm; playback should pause and resume.
7. **AirPlay:** open the full player → AirPlay button → choose a speaker/TV.
8. **Edge cases:** try a link to a web page (rejected), a `http://` link (rejected), a login-protected file (reports permission needed).

## Project layout

```
OfflineMusic.xcodeproj
OfflineMusic/
  App/OfflineMusicApp.swift      app entry, SwiftData container, dark scheme
  Models/Track.swift             Track + Playlist (@Model)
  Services/
    AudioPlayer.swift            AVPlayer, AVAudioSession, queue, remote commands, Now Playing
    MetadataService.swift        YouTube/Spotify oEmbed + iTunes Search (NO audio)
    DirectDownload.swift         validated HTTPS audio download with progress
    LibraryService.swift         ingest (move/copy, validate, tag read), delete
    ImportController.swift       import state machine (metadata vs download phases)
    AudioMetadataReader.swift    ID3/iTunes tags, duration, playability
    FileStore.swift              Documents/Music storage, supported formats
  Views/                         Root, Library, Playlists, Import, NowPlaying (+Queue, AirPlay), EditTrack, Theme
  Info.plist                     background audio, document types, dark style
  OfflineMusic.entitlements      intentionally empty (no capabilities required)
  Resources/Assets.xcassets      app icon, accent color
tools/gen_pbxproj.py             regenerates the Xcode project file
project.yml                      optional XcodeGen spec
```

Audio files live in the app’s `Documents/Music`; the library database (SwiftData) stores only relative file names,
metadata, favorites and playlists.

## Known limitations

- Spotify exposes no artist through oEmbed; artist is best effort and may be blank unless the iTunes match succeeds.
- iTunes matching requires the title (and artist, when known) to agree; otherwise the plain lookup result is shown.
- FLAC/WAV files often have no readable tags, so the file name becomes the title (editable).
- Streaming-only content (HLS `.m3u8`) and DRM-protected files (e.g. Apple Music `.m4p`) cannot be imported.
- Lyrics, equalizer, iCloud sync and CarPlay are not included.

## Troubleshooting

- *“Signing requires a development team”* → set a Team and unique bundle ID (step 3).
- *Compiler error on first build* → the code could not be compiled where it was written. Paste the error and it is normally a one-line fix; deployment target is 17.0 (Xcode 16+).
- *No sound in background* → confirm `UIBackgroundModes` → `audio` is present in Info.plist and the device is not in silent-mode routing issues (playback category ignores the mute switch).

## Sideloading (IPA)

No Mac? Push this folder to a GitHub repository (branch `main`). The workflow in `.github/workflows/build-ipa.yml`
builds an **unsigned** `OfflineMusic.ipa` on a free macOS runner (Actions tab → *Build unsigned IPA* → Artifacts).
Then sign and install it with your Apple ID using **AltStore**, **Sideloadly** or **SideStore**.
Free Apple IDs: apps expire after 7 days and you can have 3 sideloaded apps at once.
