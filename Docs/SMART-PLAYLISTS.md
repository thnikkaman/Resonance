# Smart Playlists • Android 417 and iOS parity

Implement under Playlists reached from either library. Keep ordinary playlists and server playlists unchanged. This is an implementation contract, not an iOS completion record.

## User flow

Collapsible **Smart Playlists** heading, expanded initially and remembered. **New Smart Playlist** opens a teal and white editor with pinned Cancel / title / Save. Set Playlist name, Library (Both libraries by default, Local, Streaming), Match all or Match any, Sort by and Limit (blank means unlimited).

### Rule editor

**Add Rule** is the only add action. Choose a field, then comparison, then value. Display the same comparison on saved rows. Text offers Is / Is not / Contains / Does not contain / Starts with / Does not start with. Numeric fields offer Equals / Does not equal / Greater than / Less than / At least / At most / Between / Exclude at least / Exclude at most / Exclude between. Favorite, Content and Availability offer Is / Is not before their two choices. Store negatives with the original positive operator and exclusion flag. Never negate twice. Strict greater and less use GT and LT. Preserve old definitions and their exclusion flags unchanged. Editing can change polarity. With Match any, a matching exclusion still vetoes every positive hit.

For music across all genres use Random 100 → Options → Edit Smart Playlist → Add Rule → Content → Is not → Audiobooks → Save. Apply exclusions before shuffle and limit. Test both Audiobook and Audio Book tags, manually marked albums, exclusion-only rules, mixed Match any conditions, cold reopen and reset.

Show a readable summary of each condition. Tap to edit or remove. Validate before saving. Persist definitions by stable ID, never duplicate the result as an ordinary playlist. Tap a list to evaluate, then Play, Shuffle or Add to Queue.

### Playlist actions

Long press a row or use Options. For built-ins show **Edit Smart Playlist**, **Duplicate Smart Playlist**, **Restore Defaults** in that order. For custom lists replace Restore Defaults with **Delete Smart Playlist**. Use **Both libraries** in the source selector and every row subtitle for local plus streaming. Edit saves in place. Store built-in overrides by stable preset ID separate from custom entries. A duplicate opens a new editable draft named “Copy of {name}” with the current rules and settings, and gets an independent ID only on save. Cancel discards the draft. Confirm restore for one built-in, clearing its override and returning its localized name, library, rules, match mode, order and limit to defaults without changing duplicates, files or queue. Confirm custom deletion separately. Test persistence after restart, cancel, reset and duplicate independence. Never remove files. Reopening reevaluates using current indexes and history. Preserve the playing queue as a snapshot. Do not put smart lists in manual Add to Playlist targets.

### Evaluation

Match included conditions with AND or OR. Zero positive conditions includes everything. Every matching exclusion vetoes the item regardless of mode. Missing facts fail comparisons. Title, Artist, Album artist, Album, Genre and Audio format support case insensitive text matching. Year, Decade (start year), Date added and Last played (age in days), Play count, Rating (0–5), Duration (seconds), Channels, Sample rate (Hz) and Bit depth support numeric comparisons including inclusive ranges. Favorite, Content (Music/Audiobooks) and Availability (Downloaded/Streaming) are choices. Use indexed local presence for Downloaded. Match selected source first, prefer local equivalents in Both libraries using metadata and compatible track number. Keep source-specific IDs through playback. Apply sort then limit. Use indexed tracks, no automatic hydration or background file scans. Offer explicit missing-data reads for incomplete catalogs. Keep automatic offline synchronization for a separate roadmap item.

## Built-ins

Use Both libraries and Match all. Recently Added and Recently Played show up to 100 known records newest first. Most Played uses positive counts descending, up to 100. Never Played requires no recorded plays. Forgotten Favorites means favorite and no play within 90 days, including never played. Random 100 samples again on open. High-Resolution Audio matches >48000 Hz or >16 bits. Surround Sound matches at least six channels. Default ordering otherwise is artist, album, disc and track. Preserve album order on ties.

## Playlist track artwork

Show **each song’s album art** in every track row inside smart, ordinary and server playlists, including results from **Both libraries**. Match Android 417’s shared `trackRow` layout from left to right:

1. **Smart Playlists** start with artwork. Omit the album track number, placeholder bullet and number column entirely, including in later batches. Do not substitute a playlist position. Ordinary and server playlists retain the album track number or a bullet if unknown. Album detail rows are unchanged.
2. Circular album artwork, 58 pt square by default or 36 pt with Focus Album Art enabled. Fit the image without stretching. Leave 12 pt before the labels.
3. Bold single-line title above an artist — album caption. Omit the separator when the album is unknown.

Use the individual track’s artwork when available, then the album fallback. Reserve the artwork space while loading. Key asynchronous results by source and track identity so fast scrolling cannot put another song’s cover on a reused row. Tapping the thumbnail plays the row, just like tapping the title. The downward navigation gesture belongs to the large detail cover only.

Check that built-in and custom smart lists put artwork at the leading padding even when the track has a number. Open that same track’s album and confirm the number still appears. Verify with two albums that share a title but have different artists and covers, a song with unique artwork, and a mixed local and streaming playlist. Scroll away and back, then reopen the playlist and confirm every cover still matches its song.

## Playlist navigation and artwork gestures

Android 417 follow-up, confirmed working on the Samsung by its owner. Use this behavior for smart, ordinary and server playlists. Keep playlist editing and the playback queue unchanged.

| User action | Expected result |
| --- | --- |
| Open the player from a playlist or expand the mini-player over it, then dismiss the player | Return to the same playlist, row order and scroll position. Do not regenerate random results or replace the underlying list with an album during player entry. |
| Choose **Album** in the player | Resolve the currently playing track at tap time, including after a skip. Show its full album in the correct local or streaming library. Use the track's source even when a **Both libraries** playlist was opened from the other library. |
| Tap **Artist** on that album or swipe down on its visible cover | Show the album's artist and their albums. Both actions share one destination. The album header must say **Artist** even when playback began in Playlists. |
| Tap the parent control on the artist page or swipe down on its artwork | Return to the artist's library. Preserve the existing tile animation and scroll restoration. |

### Swift implementation notes

- In `RootView.swift`, keep `layerBeforePlayer` for dismissal. Check `showPlayer(returningTo:)` call sites for a stale selected album overriding the playlist. In `PlayerViews.swift`, reuse `openCurrentAlbum()` for explicit Album navigation. Set the matching root, album and artist together. Preserve track-ID matching and the unique owner fallback for remote albums. Never resolve by title alone or use the playlist subset as the album.
- Reuse `resonanceHeroArtworkSwipe()` and the shared `heroDismissGesture` in `RootView.swift`. Check both artwork layouts in `AlbumDetailView.swift`, `LibraryView.swift` and `StreamingLibraryView.swift`. Attach the gesture to the moving image. At touch-down, accept only its visible portion after clipping and excluding the pinned toolbar. A partly scrolled cover still works. A fully hidden one has no active area.
- Android commits on release with downward travel ≥64 dp and greater than 1.15 × absolute horizontal travel. Start with 64 pt on iOS. Once an upward or sideways drag passes touch slop, let native scrolling or horizontal gestures continue. A reversal in that same drag cannot navigate. Cancel on multitouch or interruption. Avoid a screen-wide overlay, a fixed hit rectangle or extra top padding.

### Regression checks

1. Start midway through a long album from a playlist. Dismiss the expanded mini-player and verify the same rows and offset. Reopen it, choose Album and verify tracks outside the playlist are present.
2. Scroll the cover offscreen. Drag down where it used to be. Only the rows should move. Repeat with the cover partially visible, starting inside its shifted visible portion. Expect Artist. Reopen the album and verify the header reaches the same artist, then Library.
3. Test quick upward flicks starting on artwork, direction reversals, toolbar taps, focused and compact covers, mixed-source lists, two artists with identically titled albums, and skipping to a different artist before choosing Album.

Android evidence — Recently Added, track 9 of a 20-track local album. The emulator confirmed list dismissal, scrolling at the old position, a successful cover swipe after 158 px of scroll, and header navigation. That offset is a test observation only. The Samsung owner confirmed the fix. Live Navidrome and iOS still need independent verification.

## State and verification

Track actions → Rate song. Offer one through five stars and Clear rating. Store local ratings in the app, keep source IDs separate, send explicit remote ratings through setRating (0 clears) when supported. Preserve local changes on failure and tell the user. Never infer past play counts from how many times an item appears in the queue. Count a playback start once per active transition, ignore stalls and pause/resume. Test rules and exclusions, unknown fields, date boundaries, limits, metadata collisions, source identity, all templates, persistence, rating change, cancellation, back navigation, manual playlist isolation and no implicit downloads. Verify with synthetic fixtures before hardware tests.

## Exact behavior for the Mac agent

Use the [48 Android resource keys and arrays in five locales](SMART-PLAYLISTS-STRINGS.json) for labels and order. Map en/es/fr/ja/zh-Hans to the iOS string catalog, converting numbered integer formats. Keep the ordinary playlist section below the foldable group. Show the New action, then alphabetized custom lists, then templates. Tap a saved list to open results. Follow the built-in and custom action menus above. Do not mutate live definitions until Save. Refresh results reruns the definition, including Random. Provide an accessible alternative to long press. Use 50-row pages or a SwiftUI lazy list with the full result as queue input.

Persist a versioned definition (UUID, name, source 0 Both libraries / 1 Local / 2 Streaming, any boolean, limit 0 unlimited, order, ordered conditions). Conditions are field, operator, value, inclusive upper bound and exclusion flag. No platform file exchange is necessary. Field order in smart_fields corresponds to TITLE, ARTIST, OWNER, ALBUM, GENRE, FORMAT, YEAR, DECADE, ADDED, PLAYED, COUNT, STARS, SECONDS, CHANNELS, HZ, BITS, FAVORITE, BOOK, STREAM. First six use IS / CONTAINS / STARTS. Numeric fields use IS / GT / LT / MIN / MAX / RANGE. Last three use IS with false/true pairs in smart_flags. Normalize text to NFC, trim and collapse spaces and lowercase independent of device locale. Exact genre uses indexed values. Format is the suffix without dot. Decade means the first year of a ten-year span. Age uses floor of elapsed seconds / 86400, minimum 0. Excluding Last played at most 89 days ago is how Forgotten Favorites includes unplayed items. Keep source selection separate from content and availability. Apply local preference before matching. With Both libraries, a local equivalent wins even when the remote version has different ratings. Streaming-only retains the remote copy.

LibraryStore and RemoteLibraryStore should supply immutable snapshots, with the same metadata and track-number checks as [415](ANDROID-415.md). Evaluate off the main actor and drop stale completions. PlayerController owns starts. Count actual play once per item, including a promoted crossfade deck. Old recents establish at least one play without inventing dates. Android takes the larger of server and on-device counts to avoid counting a scrobble twice. Rating overrides are stored by local ID or server/account and song ID. On manual remote rating, send setRating with id and rating 0–5 over the existing authenticated API. Keep the local override on error. No fan-out across servers or file writes.

Technical info may be unknown. Android reuses metadata and playback format first, then exposes Read missing audio details for user-requested missing local header reads. Load missing streaming tracks fetches track listings only for incomplete albums sequentially, with cancellation and failure reporting. Cache successful results. Do not queue audio transfers. Keep this work out of startup. Verify a genre contains Prog rule against two matching local rows and a nonmatch, then save, restart and reopen. Test mixed local and server IDs, unavailable fields, ratings and a renamed duplicate, plus a distinct second disc.
