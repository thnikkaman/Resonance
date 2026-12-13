# MeiKyo iOS CarPlay porting guide

Port the Android Auto library surface to iOS CarPlay while keeping the existing iOS catalog and playback architecture. CarPlay must be another control surface for the same player, not a second player or a second catalog.

## Root

The root CarPlay template must show exactly two choices, in this order:

1. Local Library
2. Streaming Library

Use themed MeiKyo icons in a native CarPlay grid. Include an icon-led Now Playing action on the root and browse templates. Do not rely on custom action titles where the host template does not permit them.

## Navigation

Mirror the phone hierarchy:

`Library → Artists → Albums → Tracks`

Respect the phone's active sort and filter settings. Album Artist sorting must display album artists. Music filtering must exclude audiobook-only content; audiobook filtering must show audiobook content.

Back must return to the exact parent list. Selecting a track must enqueue the complete album, start the selected track, and open native CarPlay Now Playing.

Do not rescan the whole library for each screen. Resolve artists first, albums for the selected artist, and tracks for the selected album from cached catalog data. Bound result sizes for CarPlay.

## Playback synchronization

Use the existing iOS playback session as the only source of truth. Integrate it with `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.

- CarPlay and phone must show the same track, artwork, position, duration, and play state.
- Selecting a track replaces the current queue/session rather than creating another audio session.
- Pause, play, seek, next, and previous from either surface update the other surface.
- Disconnecting CarPlay must not leave a second session playing.
- Back from Now Playing should return to the previous album track list when available.
- Keep a Now Playing affordance visible while browsing.

## Search and voice

Use the native CarPlay search template. Search artists at the artist level, then open the matching album list. Support voice search and allow typed search only when the host permits it while parked. Never require typing while driving.

Search must be asynchronous, preserve Back navigation, and show empty/error states instead of blocking or crashing the CarPlay scene.

## Catalog sources

- Local Library uses the cached local catalog and the same permission state as the phone app.
- Streaming Library uses the authenticated streaming catalog already available to the phone.
- Do not expose credentials, server URLs, filesystem paths, or debug data in labels.
- Handle revoked local permissions and expired streaming sessions without terminating the app.

## Artwork and theme

Load artwork asynchronously and cache it. Use a neutral placeholder while loading. Never configure a CarPlay grid/list item with both an image and a loading state; the host rejects that combination. Artwork failures must be recoverable.

Use MeiKyo's selected colors for supported CarPlay tint/accent properties and icons. CarPlay owns template backgrounds, typography, and layout; do not assume the phone wallpaper can be injected into a native template. When the phone theme changes, reload supported CarPlay templates without resetting playback or catalog state.

## Lifecycle and performance

- Treat connect/disconnect as presentation lifecycle events, not player creation events.
- Remove observers and artwork tasks when screens are discarded.
- Keep catalog work off the main thread.
- Coalesce repeated filesystem/catalog notifications; a notification during a full scan must not schedule a competing scan.
- Process large catalog work in bounded chunks and release temporary objects between chunks.
- Log CarPlay lifecycle, source, selected IDs, queue replacement, and errors in test builds. Never log credentials or full URLs.

## Acceptance tests

Verify on a real CarPlay host or supported simulator:

- MeiKyo appears as a launchable CarPlay app.
- Root shows only Local Library and Streaming Library with themed icons.
- Now Playing is reachable from root and every browse level.
- Local and streaming artist → album → track navigation works.
- Album playback queues the entire album and starts the selected track.
- Voice search works; typed search works while parked.
- Sorting and filters match the phone app.
- Artwork loading never crashes or creates an invalid template.
- Phone and CarPlay stay synchronized after source changes, pause/play, disconnect, reconnect, and backgrounding.
- No duplicate playback session is created.
- Theme changes update supported CarPlay styling without resetting playback.

Use the Android implementation in `Project Watch/mobile/src/main/java/com/pacospicman/meikyo/mobile/MeikyoCarAppService.java` as a behavioral reference. Do not copy Android host-specific APIs or assume a CarPlay host permits the same action titles, backgrounds, or template structure.
