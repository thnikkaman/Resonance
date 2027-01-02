# Resonance work queue

## Next milestones

[Cloud Sync, Cloud Storage and the expanded roadmap](../ROADMAP.md). Start with cross-device audiobook progress and bookmarks on Google Drive. Keep the provider data format compatible across Android and iOS.

## TestFlight 2.0 (412)

Apple accepted the replacement on January 1, 2027 at 19:59 Arizona time. Built from f401639 with the same app source as 0e4f166 and test diagnostics enabled. The archived Info.plist differs from 411 only in the build number. Xcode used standard App Store Connect distribution with testFlightInternalTestingOnly explicitly false and automatic renumbering disabled. For external testing, never reuse the internal-only export options from 409–411. The user manages group assignment and review. No API changes.

App Store Connect processed build 412 and showed Ready to Submit. Verified an enabled build 412 option in the existing PublicTesters group’s Select a Build to Test dialog under Version 2.0. The picker initially defaulted to Version 2.1, which had no eligible builds. No group assignment or review submission by the agent. External availability is pending.

Rechecked CarPlay Audio, background modes, export declaration and the matching app dSYM. GoogleCast and five JieLi frameworks still lack vendor dSYMs. Verified the archive backup at Offloaded-MacMini/MK412-TestFlight-2.0-0e4f166.xcarchive.zip on SaiyanServer. Project defaults are still 1.2.1 (373).

## TestFlight 2.0 (411)

Apple accepted source 0e4f166 on January 1, 2027 at 19:44 Arizona time. App Store Connect confirmed build 411 marked Internal and Testing. Its detail page listed the existing SaiyanTesters group with two testers. Phone installation via TestFlight was not verified. Xcode used Release with RESONANCE_TEST_BUILD, automatic signing, internal-only distribution, the existing export declaration and explicit version overrides. Project defaults remain 1.2.1 (373). No group, API, public testing or App Review changes. The Bluetooth addendum is still pending.

Verified CarPlay Audio, background modes, the offline task identifier, networking settings, SMB license and matching MeiKyo dSYM 3B5C8DEC-73A6-32EC-914B-7C36F5F5E8C8. GoogleCast and five JieLi framework dSYMs remain unavailable. The archive passed ZIP verification on SaiyanServer under Offloaded-MacMini/MK411-TestFlight-2.0-0e4f166.xcarchive.zip. Use a separate production archive for any future public release.

## Library tile alignment

Baseline 0be2b70, detached main. ProjectStateCheck still requires the historical branch. The iPhone capture showed missing genres shifting Globular and F.I.E.L.D.Y. down. ResonanceGridMetrics owns column alignment. Keep column count, taps and genre visibility unchanged. The shared top alignment also uses the same header gap for All Albums as its neighbors. Revert the shared column and header spacing to roll back.

A macOS SwiftUI three-tile layout test measured artwork top offsets of 10, 0, 0 before and 0, 0, 0 after. Passed 540 alphabet layout cases and both Debug builds. Verified signed in-place iPhone install 1.2.3 (410), UUID F2CD8F68-8208-3CE8-89E5-BFCDEEF28015. Source defaults remain 1.2.1 (373). No post-install capture. The Bluetooth addendum remains pending.

## Roadmap addendum for Android 418

Add [Bluetooth device identification and independent battery meters](BLUETOOTH-418.md) to Playback. This is an additional parity task alongside the original ten roadmap items. Keep existing speaker transport support. Physical tests with an unfamiliar speaker are pending.

## Network folders on iOS

Settings → Streaming Server → Add Server now includes SMB and WebDAV after Jellyfin. Use `smb://host/share/Music` or a Windows UNC path with a username, or enter the full WebDAV folder URL. Leave both WebDAV fields blank for anonymous access. The app requests signed SMB 2.0.2 or 2.1. SMB3-only shares are outside this build. Use HTTPS for WebDAV. Private IPv4 HTTP requires confirmation.

Folders are read-only. Add or rebuild lists directories and uses filenames and adjacent covers, without fetching audio tags. Duration comes from playback. Remote playback uses scoped routes. Downloads, casting, offline pins and server playlist changes are unavailable for these folders. Brian confirmed the streaming services work on iPhone. Individual edge cases remain unverified.

[Network folder handoff](NETWORK-FOLDERS.md) implemented against c593d28 with the separate Bluetooth handoff retained. ServerViews owns setup. NetworkFolders lists and reads, RemoteLibraryStore commits scoped snapshots, and ServerMediaLoader serves AVFoundation ranges. Retain old IDs, caches and Keychain entries. Roll back by hiding SMB and WebDAV creation. SMBClient is pinned to 66eafaa and its MIT notice is bundled as SMBClient-LICENSE.txt.

Run `python3 Tools/FolderFixtures.py` with impacket, wsgidav and cheroot installed. The loopback servers use temporary synthetic WAV files. Tests passed for invalid credentials, unreachable endpoints, names with spaces and Unicode, duplicate filenames, artwork priority, targeted refresh and offset reads. The DAV harness redirects its constructed requests to loopback before sending. SMB passed AVFoundation decoding at three seconds then zero on macOS. Unit checks cover cancellation, route restoration from snapshots, rejected DAV links and legacy providers. Eight other focused suites passed. RegressionChecks still stops at the obsolete branch requirement in ProjectStateCheck.

Optimized device and simulator builds passed. Signed in-place Debug iPhone update verified at 1.2.3 (410), UUID 5131930A-432B-3FDB-8BD3-AEB471AB9017. Project defaults stay 1.2.1 (373). All five selected file listings matched before and after. Verified seven strings per language across five languages. No agent launch or personal share access. Still check individual seek, preload, queue restoration, cancellation mid-scan, reconnect, offline cache and disconnect scenarios.

## Add Server theme

Baseline cf71dd6 on detached main. ProjectStateCheck still requires the old branch. ServerViews owns the trigger, provider menu and submit button. Use the shared teal and white treatment, preserve action order and authentication, and verify both builds. Rollback is limited to ServerViews.

Brian confirmed Jellyfin works on iPhone on the preceding build. Individual seek, restart and disconnect scenarios have not been independently verified. Both device and simulator builds passed with the shared MeiKyoActionMenu and Add Server label. Signed in-place iPhone update verified at 1.2.3 (410), UUID 787D2E09-ECED-3E5F-B69E-85E8B54C2FC2. Defaults remain 1.2.1 (373). Visual check pending.

## Jellyfin and server settings

Settings → Streaming Server → Add Server now offers Navidrome, Plex and Jellyfin. The blue Add Server button opts out of the surrounding Settings button style. Server color uses the Appearance wheel, RGB fields and channel slider. OK saves to the server group only, and Cancel discards edits.

ServerViews handles authentication and music selection. ServerConnections identifies providers explicitly and preserves legacy IDs. ServerRoutes resolves scoped media and artwork with authorization headers. RemoteLibraryStore publishes nonempty Jellyfin snapshots and renews matching sibling grants. PlayerController binds memory hits and retries missing artwork on presentation or transition to playing. Jellyfin supports direct playback only. Downloads, casting and server writes remain unavailable.

Baseline 37864e2. Phone diagnostics already showed Plex browser authorization, server and library selection, and a saved Plex catalog. The public Jellyfin demo passed passwordless login, Music selection, metadata for five tracks and targeted refresh from the Mac. Tools/ServerChecks.sh covers synthetic provider identity, grant matching, page boundaries, cache round trip, disconnect and authenticated range construction. Nine focused suites passed. ProjectStateCheck and RegressionChecks stop at the legacy agent/alpha-3.7.4-source branch requirement on detached main.

Device and simulator builds passed. Verified six compiled translations per language across five languages. Signed in-place iPhone install verified at 1.2.3 (410), arm64 UUID 27F66C63-CE11-3FFC-8FB4-BBB1E0C7866E. Project defaults remain 1.2.1 (373). Five selected database/cache files remained present with the same reported sizes. The remote display cache timestamp changed. No app launch or screenshots by the agent.

Detailed checklist per [Jellyfin](JELLYFIN.md) — check Add Server and color editing, browse with existing connections, play, seek, advance, reopen while buffering, inspect artwork and rings, restart, refresh and remove only the demo. Confirm local and streaming preferences remain independent. Roll back by hiding Jellyfin setup while preserving all data and grants.

## Plex browser sign-in repair

Plex returned HTTP 201 on PIN creation. ServerTransport previously required 200, so the app failed before opening the browser. Accept 201 only on the HTTPS PIN creation POST. Keep redirect rejection and strict reads. Test builds log the sign-in stage, error type and numeric code without URLs, PINs or grants.

Device and simulator builds passed. Verified signed in-place 1.2.3 (410) installation. Project defaults remain 1.2.1 (373). Tools/ServerChecks.sh passed, including the opt-in MEIKYO_CHECK_PLEX_PIN=1 check against Plex for anonymous PIN creation and browser URL construction. No account authorization or library access was attempted. Verify the browser handoff and library picker on the phone. Legacy regression branch check remains blocked on detached main. Rollback source df81569.

## Multiple streaming servers and artwork rings

Implemented the [multi-server handoff](MULTI-SERVER.md). Settings → Streaming Server → Add Server adds Navidrome accounts or Plex music libraries to one Streaming Library. Open Connection settings on the primary card for the existing setup. Show server origin defaults off. Libraries on one Plex machine share a color. Local and streaming view options use separate preferences, initialized from the prior layout. No earlier single-Plex storage was present in this iOS baseline.

RemoteLibraryStore keeps primary IDs and publishes per-connection catalogs with scoped media and artwork routes. Credentials stay in Keychain. Extra Navidrome supports signed original downloads. Plex uses HTTPS, token headers and byte ranges for phone playback. Casting and downloads are unavailable for Plex. Automatic offline membership and server playlist changes remain primary only. Extra favorites and ratings stay on device. Disconnect removes that scoped cache and grant. Roll back presentation by turning off Show server origin. Source rollback e877880 retains the offline startup fix.

Device and simulator builds passed. Verified signed in-place install on the iPhone at 1.2.3 (410), with project defaults still 1.2.1 (373). Database, catalog and offline index sizes and timestamps matched before and after installation. Offline sync remained enabled with two pins. No Apple upload. Tools/ServerChecks.sh covers synthetic collisions, scoped IDs, Plex sibling colors, FLAC, request construction, byte-range boundaries, cache round trip and routing after removal. AlbumArtist, AlphabetStrip, OriginalAudio, SmartPlaylist, Offline, ArtistRadio, MixProvider and QueueGain fixtures passed. All 38 compiled labels matched the five translations. The old RegressionChecks branch requirement still rejects detached main.

Pending device checks include authentication against live Plex and Navidrome accounts, real seeks and playback, large catalogs, timeout and cancellation, card and ring visuals, and view retention through restart. The synthetic checks do not establish live provider behavior. Test only with owner credentials entered on the phone.

## Offline launch repair

Two device crash reports identified submission before registration on cold launch. OfflineStore registers once before restoring account choices, guards submission and retains foreground catch-up. Signed in-place 1.2.3 (410) launched with automatic downloads enabled and both pins present. Owner confirmed launch. Offline fixture passed. Historical branch check still rejects detached main. Rollback source b0c7518.

## Artist Radio stations

The [Artist Radio handoff](ARTIST-RADIO.md) is implemented for iOS. Tap Radio on a local or streaming artist to set up or start a saved station. Hold Radio to edit, or hold the player title to start a station. The artist cover retains metadata or download actions. Playlists → Personalized Mixes → Artist Radio opens the searchable picker. Settings → Playback includes Continuous Artist Radio (on) and Radio discovery (Balanced).

SmartPlaylistStore ranks indexed tracks and persists ordered artist choices by folded seed. Pinned stations resolve a finite batch through OfflineStore. PlayerController manages a transient rotation, protects manual queue entries during live edits and invalidates old refill work. Edit Radio and End Radio are in the playback queue. End Radio leaves existing tracks queued.

Signed device and simulator builds passed. Verified the in-place 1.2.3 (410) override on SaiyanDenwa. Project defaults remain 1.2.1 (373). No Apple upload or app launch. Rollback source a5a240a.

Run bash Tools/ArtistRadioChecks.sh for station persistence, genre overrides, finite playback, a one-song pool, six refills, history limits, duplicate manual entries, moving tracks, paused editing and ending a session with a silent transport. Offline, SmartPlaylist, MixProvider and QueueGain checks passed. All 27 labels matched the five compiled translations. Swift parsing and plist lint passed. Legacy RegressionChecks stops at its historical branch requirement. Physical playback, background transitions, live provider requests, crossfades and UI gestures still need device testing.


## Automatic offline downloads

Implemented the [Android 418 handoff](AUTOMATIC-OFFLINE-DOWNLOADS.md) in iOS. Settings → Streaming Server → Offline Downloads starts collapsed and off per account. The initial limit is 5 decimal GB with Wi-Fi only and cleanup enabled. Pin collections from their menus or select Streaming favorites in Manage offline collections. Playlists → Offline songs opens saved copies. Manual downloads remain independent.

RemoteDownloadManager owns OfflineStore. A sync resolves all memberships from the indexed library and targeted server requests before reconciling files. Only owned copies outside the selected union qualify for cleanup. Matching readable local files are borrowed. Disable to stop work and retain selections and copies. Background transfers and refresh requests target roughly six hours with foreground catch-up. iOS controls actual wake times.

Verified signed in-place installation on SaiyanDenwa with the existing 1.2.3 (410) override. Installed bundle location changed and the library database and three cache file sizes and timestamps stayed unchanged. Project defaults remain 1.2.1 (373). No launch, real downloads or Apple upload. Rollback source c18d198.

Device and simulator builds passed. Run bash Tools/OfflineChecks.sh with ffmpeg for the synthetic six-channel FLAC decode, original bytes and filename, account isolation, overlap, smart changes, repair, borrowing, pruning, cancellation, symlink and budget checks. OriginalAudio, SmartPlaylist, QueueGain and MixProvider fixtures passed. The legacy regression script requires agent/alpha-3.7.4-source and older project comments absent at baseline. Swift parsing, plist lint and the lyrics fixture passed separately. Still verify a small pin, disconnected playback, provider history, interruption recovery and background scheduling on a test device. Never select a full library for testing.


## Queue ReplayGain analysis

Settings → Playback → ReplayGain analysis → Analyze local music → Analyze current queue captures the full queue at selection. Confirmation shows the eligible file count. The background task measures track gain only, reuses prior results and leaves album gain and queue order intact. It skips duplicate paths and uses matching downloads by ID or compatible metadata. Streaming-only entries never trigger a transfer.

Baseline and rollback 0cc992b. QueueGainChecks passed. An isolated WAV and FLAC run measured two files, skipped a tagged file and skipped all three on repeat. Cancellation passed and checksums remained unchanged. Both Debug builds, Swift parsing, signatures and five compiled menu translations passed. Legacy regression gate rejected detached main. Verified signed iPhone update 1.2.3 (410) with unchanged database and cache sizes and timestamps. Project default remains 1.2.1 (373). Phone UI confirmation pending. No Apple upload.


## Local playback preference

Both libraries Smart Playlists and Personalized Mixes prefer an indexed local file by download UUID first, then by compatible metadata. The local track keeps its URL, tags and artwork. Combined Smart Playlists retain remote favorites and the latest play date and higher play count. An explicit local rating takes precedence there. Explicit Local and Streaming playlists keep their selected source. Refresh results to rebuild a list after downloading. Existing queues stay unchanged.

Baseline and rollback f88b38b. SmartPlaylistChecks passed all 14 reference orders plus changed tags, competing matches, separate discs, source selection and queue stability. Swift parsing and both Debug builds passed. The legacy regression gate still rejects detached main. Verified signed in-place installation of 1.2.3 (410) on iPhone with unchanged database and cache sizes and timestamps. Project default remains 1.2.1 (373). No Apple upload or phone playback test.


## Personalized Mixes and song ratings

Implemented the [Android 418 handoff](PERSONALIZED-MIXES.md). Both Personalized Mixes and Smart Playlists default to collapsed and remember separate choices. Seven mixes use the indexed local and streaming libraries on demand. Compatible recordings keep local playback and combine preferences. Artist Radio filters precomputed artist keys and preserves the selected seed on refresh. Ordinary smart rules and manual playlists remain separate. Missing-data reads require a user action. No automatic downloads.

Tap the player heart beside Cast for song favorite. Hold it or choose Rate song for the gold star picker. Ratings are independent of hearts. Remote changes are scoped to the account and retained locally on sync failure. Player ratings leave hidden playlists and the live queue alone.

Baseline and rollback dafcde5. SmartPlaylistChecks passed all 14 ordered Android comparisons plus search, persistence, source and cap checks. MixProviderChecks passed with an isolated offline client. AlbumArtistChecks and AlphabetStripChecks passed. The compiled device catalog matches the handoff in five languages. Swift parsing and signed simulator and device Debug builds passed using local overrides 1.2.3 (410). Project defaults remain 1.2.1 (373). The legacy regression script stopped at its detached branch guard. No installation or Apple upload in this pass. TestFlight 1.2.4 (410) predates these changes.

Pending device checks include long press versus tap, rating after a skip, keyboard and dock clearance, filtered radio selection, queue and album navigation, and live Navidrome sync. No live server preferences were changed.


## Streaming artist plus signs

The shared streaming name key preserves plus signs in Artists and Album Artists, including the final alphabet list. Queen and Queen+ now have distinct identities. Case and width differences still fold together. No file edits, local grouping changes or special cases for individual artists.

Baseline and rollback 23308f2. Verified both grouping modes and final list deduplication with synthetic credits. AlbumArtistChecks, AlphabetStripChecks, Swift parsing and both Debug builds passed. The legacy regression gate rejects detached main. This change has not been installed or uploaded.

Apple accepted the earlier 23308f2 internal TestFlight archive as 1.2.4 (410) with test diagnostics and the export declaration. The user took over site management during processing. Keep project defaults unchanged. The archive is backed up on SaiyanServer. Vendor symbols remain missing for Google Cast and five JieLi frameworks.


## Alphabet clearance

RootView measures the floating mini player and supplies its dock clearance in page coordinates. The shared alphabet picker in LibraryView fits letters, the selection bubble and touch handling below the header and outside either player position. Applies to local and streaming artists, albums and artist album lists on either edge. No changes to scrolling content or player placement.

Baseline and rollback b6edc0b. AlphabetStripChecks passed 540 layouts. Swift parsing, simulator and device builds and signing passed. Legacy regression gate still rejects detached main. Installed the signed 1.2.3 (410) update directly over the existing phone build. Project default remains 1.2.1 (373). On-device visual confirmation pending. Check A through C and the final keys while switching docks, then verify menu taps and dragging on both sides.


## Album artist parity

Track falls back to Artist for empty or exact Unknown Artist credits regardless of case or surrounding whitespace. RemoteLibraryStore assigns the Navidrome album list credit before filtering and keeps each song's performer. Album details supply missing credits. LibraryStore prefers parsed file tags on downloads and replacements, keeps stable IDs and manual edits, and uses catalog metadata if parsing fails. Old download markers remain readable for duplicate selection. Compilation and duplicate policies are unchanged.

For existing libraries run Scan Shared Music Folder and Check for Remote Changes once in Settings. No new startup scans. Compare Album Artists after both finish, including guest performances and previously downloaded albums. Android master available for comparison documented build 414. The explicit placeholder behavior follows the requested 417 rule.

Verified signed in-place iPhone install of 1.2.3 (410) and unchanged database and cache sizes and timestamps. Simulator and device builds, AlbumArtistChecks, SmartPlaylistChecks, Android415Checks, Swift parsing, plist lint and the lyrics fixture passed. Legacy regression gates still require a different branch and old Xcode project entries. Live cross-device comparison pending. Baseline and rollback 18207ac.


## Artwork service availability

MusicBrainz requests retry temporary network and server errors up to twice. The shared limiter rechecks spacing after sleep and respects server delays. Long cooldowns show an unavailable state instead of holding the screen open. The search distinguishes no matches, provider failure and images that could not load. Canceled cards are no longer counted as failed images. Keep successful partial results and avoid recording outages as missing covers.

Tools/ArtworkSearchFixture.swift exercises injected HTTP failures, Retry-After, pacing across concurrent calls, cancellation, empty results, 404, partial and sustained outages. Run the command in its second line. This test passed. A live artist-only service check returned 20 cover candidates. Both builds, signing and Swift parsing passed. The legacy checks stopped at their branch guard. No on-device UI or image loading verification. Rollback 08e8e23.

Installed Debug 1.2.3 (410) in place on iPhone 17 Pro after a wireless retry. CoreDevice confirmed a new installation URL and unchanged database and library cache sizes and timestamps.

## Local artist capitalization

Artists and Album Artists use the same trimmed lowercase identity for local grouping, detail membership and override lookup. Display the most common spelling in the indexed tracks, with a deterministic tie break. Preserve original tags, streaming behavior and compilation handling.

Parsing, device and simulator builds and signatures passed. A Swift harness ran the grouping and detail functions against the phone’s local display index. A 176+1 capitalization split produced one album artist with 177 tracks and unchanged tags. Separate collaborations and compilation handling passed. Legacy checks stopped at the branch guard. Visual verification remains open. Rollback a6a6f56.

Installed Debug 1.2.3 (410) in place on iPhone 17 Pro. CoreDevice confirmed a new installation URL and unchanged database and library cache sizes and timestamps.

## Library artist covers

Both Artists and Album Artists now use the artist detail fallback in the local library grid and compact and large lists. Visible cells without indexed artwork check the local album cache and listen for a matching cover. No additional provider requests, library scans or artwork writes. Custom images and indexed album art retain priority.

Swift parsing, device and simulator builds and signatures passed. A synthetic test exercised the library lookup against the disk cache, rejected a same-title cover from another artist, and picked up the matching cover on arrival. The legacy branch guard stopped ProjectStateCheck and RegressionChecks. Check the library and artist screen visually on hardware. Rollback e01c5ee.

Installed Debug 1.2.3 (410) on iPhone 17 Pro in place on retry. CoreDevice confirmed a new installation URL and unchanged database and cache sizes and timestamps.

## Artist module refresh

The local artist toolbar now has Refresh artist. Both hero layouts retain the edit pencil. Refresh rebuilds only this artist from the current indexed membership and reloads visible album art without scanning files, changing filters or starting provider searches. The hero and All Albums tile inherit the first available cached album image when custom and indexed artwork are absent. The fallback is never written as an artist override.

Debug 1.2.3 (410) installed in place on iPhone 17 Pro. CoreDevice confirmed a new installation URL and unchanged database and cache sizes and timestamps. Both builds, signatures, parsing, toolbar source checks and synthetic cache tests passed, including a missing first album cover and a subsequent refresh. The legacy branch guard stopped ProjectStateCheck and RegressionChecks. Check both layouts and the new button on hardware. Rollback 53a4bb6.

## Shared album artwork

Missing local covers use the album artist and title, then the performer and title for older cache entries. Album heroes share the track lookup. Artist album rows, album grids, queue, Smart Playlist results and player can reuse cached covers without launching new provider searches. Existing embedded images and explicit covers remain available. Concurrent thumbnail requests for the same key and size now share a decode.

Debug 1.2.3 (410) installed in place on iPhone 17 Pro. CoreDevice verified a new installation and unchanged database, display caches, catalog and sampled cover metadata. Source parsing, both builds and signatures passed. Synthetic disk cache checks covered a different performer and owner, owner preference and different artists sharing an album title. Three runs of 12 simultaneous same-size requests produced one decoded thumbnail per run. Legacy branch guard blocked ProjectStateCheck and RegressionChecks. No runtime launch. Confirm hero, artist album row and Now Playing on the phone. Rollback 6d494c9.

## MusicBrainz artist and album fields

Online artwork search uses editable Artist and Album fields. Prefill with album artist when available for an album, otherwise use the artist. Manual queries combine both fields or use the one supplied. Rank matches by relevance. Retry uses current inputs. Request identity protects against stale results. Editing search terms leaves tags unchanged.

Installed Debug 1.2.3 (410) in place on iPhone 17 Pro. CoreDevice verified the new installation and unchanged database and cache sizes and timestamps. Swift parsing, both builds, signatures, combined and single field queries, whitespace and escaping checks passed. Mock responses ranked Kolm’s Yūgen first. The legacy branch guard blocked ProjectStateCheck and RegressionChecks. Live provider and UI verification remain open. Rollback 1c4b91b.

## Mini-player border

The mini-player and its side handle use the resolved text color at full opacity. Border width, gestures and playback are unchanged.

Debug 1.2.3 (410) installed in place on iPhone 17 Pro. CoreDevice confirmed a new installation URL and unchanged database and cache sizes and timestamps. Swift parsing, both builds and signature checks passed. ProjectStateCheck and RegressionChecks stopped at the historical branch guard on detached main. Visual verification of theme changes remains open. Rollback 732b24d.

## Smart Playlist artwork

Smart Playlist results now use the queue’s cached thumbnail view on the left, at the selected library thumbnail size. Local rows prefer an explicit album cover then track artwork. Streaming rows use their supplied remote source. The existing music note is the loading and missing-art placeholder. No playback or playlist evaluation changes.

Debug 1.2.3 (410) installed in place on iPhone 17 Pro. CoreDevice confirmed a changed installation URL and unchanged database and cache sizes and timestamps. Project defaults unchanged. Swift parsing, SmartPlaylistChecks, both builds and signatures passed. The historical branch checks stopped on detached main. Visual verification of local and streaming artwork in Random 100 remains open. Rollback fa918d0.

## Smart Playlist Options correction

The open playlist, row menu and long press share Edit Smart Playlist, Duplicate Smart Playlist, then Restore Defaults for presets or Delete Smart Playlist for custom lists. Manual reads are under Missing library data. Editing or restoring refreshes the current results. Duplicating leaves them in place. No playback or storage changes.

Installed Debug 1.2.3 (410) in place on iPhone 17 Pro, verified by a changed installation URL. Project defaults unchanged. The database and caches retained their reported sizes. Only the streaming display cache timestamp advanced. Swift parsing, menu source checks, SmartPlaylistChecks, device and simulator builds and signatures passed. ProjectStateCheck and RegressionChecks stopped at the legacy branch guard. No runtime UI test. Verify Random 100 → Options, edit, duplicate, restore and custom deletion on hardware. Rollback point 9de7e41.

## Smart Playlists for iPhone · Android 417 parity

Based on [the Android 417 handoff](SMART-PLAYLISTS.md) at 6e845dd. Debug overrides retain 1.2.3 (410). Project defaults remain 1.2.1 (373). No Apple distribution changes.

Both playlist managers now show eight built-ins and editable custom lists. Rules and per-template overrides stay separate from manual playlists. Ratings use local or server/account IDs. Explicit Subsonic ratings attempt setRating and retain changes on failure. The device evaluates indexed tracks off the main actor, skipping temporary display-only URLs until the server provides playable entries. Missing header and track listing reads are manual. PlayerController defers new load history until playback advances and handles promoted decks independently.

Player dismissal preserves playlist state. Explicit Album resolves the current track against the full source catalog and sets the album artist. Verify partially scrolled covers, reversed drags, multitouch, returning from a mixed queue after a skip, and navigation from ordinary and server playlists.

Device and simulator Debug builds and signature checks passed. Run `bash Tools/SmartPlaylistChecks.sh` for synthetic coverage of all presets, date boundaries, tag and manual book exclusions, duplicate independence, persistence, source preference, rating scope and queue snapshots. The legacy ProjectStateCheck and RegressionChecks scripts stopped at their historical branch guard on detached main. No runtime launch, live server writes or gesture tests performed. Test those on hardware. Rollback source is 6e845dd. Existing caches decode absent fields as unknown.

Direct in-place install on iPhone 17 Pro succeeded on retry after a wireless disconnect. CoreDevice confirmed a new installation URL and 1.2.3 (410). The database, two display caches and streaming catalog retained their reported sizes and modification times.

## iPhone test port of Android 415

Source 5859dba on baseline 62aa8b6. Debug 1.2.3 (410) uses build overrides. Project defaults remain 1.2.1 (373). Device and simulator builds passed signature checks. After reconnecting, the direct in-place install succeeded on iPhone 17 Pro. CoreDevice confirmed a changed installation URL and 1.2.3 (410). The library database, both display caches and the streaming catalog retained their reported sizes and modification times. No app launch or physical feature testing performed. No App Store or TestFlight changes.

- **Playback** — d60d754 adds the 6,033-entry pinned catalog, MIT attribution, named local profiles, preview, import, and explicit Bluetooth UID assignments. Switching defaults off. The existing iOS Previous and remote skip controls still share the in-app transition path. Manual skips now respect album protection and nonstandard speed. Basic remains available.
- **Speakers** — a477230 verifies the primary EDR address and product before accepting Flip 7 reports. Missing identity falls back. The charge pulse affects the green fill only. No change to reported Xtreme levels.
- **Files** — ec7cc2c uses fresh Navidrome original requests and protects existing files with consent, staging and validation. Metadata can prevent re-download but only verified content and a separate confirmation allow duplicate removal under Music Library Storage. Existing queue records lacking original size validation are ineligible for direct commit.
- **Library** — 5859dba keeps server album IDs in new caches, with title, owner and year fallback for older rows. Refresh the streaming catalog to populate missing album IDs. Local album identity uses title and album artist or performer. Artwork is app-local and tag writing requires changed fields and opt-in. Filter choices persist independently.

### Validation and remaining tests

Run `bash Tools/Android415Checks.sh --online`, `bash Tools/OriginalAudioChecks.sh` (ffmpeg and ffprobe) and the command in Tools/AdvancedEQFixture.swift. All 12 Flip cases passed, along with Custom restoration, A → B → unassigned, controller recreation, deleting a linked profile and all three Live 770NC preamps. Two-deck EQ measured −6.00002 dB. An isolated SwiftUI measurement at 288 and 358 points passed in both themes and five locales. No screenshots or device launch.

Synthetic files verified equal six-channel FLAC bytes and exact Unicode leaf through the commit helper, response and length rejection, metadata preflight, hard links, changed target, missing keeper, cancellation, final-copy protection and album grouping. No user media used. ProjectStateCheck and RegressionChecks still stop at the old branch guard. The device build reports three existing ProjectM C++ warnings.

Hardware checks remain for stereo charging, reconnects, route switching, listening, VoiceOver, cold-start artwork, foreground and background transfers from a real server, and queue recovery. The file fixture exercises the production planner and commit helper offline. It does not simulate iOS background URLSession delivery.

## iOS port baseline 62aa8b6

Clean detached main. ProjectStateCheck --source-only stops at its historical branch guard. Preserve 1.2.1 (373) defaults and Debug 1.2.3 (410) overrides. Roll back by feature commit. PlaybackEqualizer maps route events to saved profiles for SettingsView, preserving manual EQ. HeadphoneBatteryMonitor validates the active route and supplies PlayerViews with verified meters. RemoteLibraryStore supplies original requests, RemoteDownloadService validates before atomic placement, LibraryStore reconciles confirmed copies. Keep navigation, gestures and existing libraries intact. Use Android 415 fixtures, disposable file checks, profile transitions and a signed build for validation.

## Android 415 porting queue

Read the [implementation handoff](ANDROID-415.md) and [exact localized copy](ANDROID-415-STRINGS.json) before porting. These are separate changes with separate acceptance tests. Preserve existing Mac work.

- [ ] HeadphoneBatteryMonitor → SpeakerBatteryBackdrop. Validate active Flip 7 identity, publish per-channel charge flags, animate the green mask. Run [12 synthetic cases](FLIP7-CASES.json) and a physical stereo test.
- [ ] RemoteLibraryStore → RemoteDownloadService. Separate original downloads from stream URLs in foreground, background and restored jobs. Confirm identical source bytes and protected replacement.
- [ ] LibraryStore → download preflight and Settings → Storage. Apply the metadata match rules before queueing. Require separate verified duplicate review before removing any copy.
- [ ] Check album collision fixtures, staged art, filters, ReplayGain labels and crossfade scope. Continue the existing AutoEq library task below. Record evidence separately for each port.

[AutoEq profile library handoff](AUTOEQ-LIBRARY.md) · Implemented for iOS testing. Search, preview, saved presets and optional Bluetooth assignments.

## Advanced EQ • Android 415 parity

Settings → Playback → Equalizer now offers Basic and Advanced before ReplayGain. Basic stays the default and retains User settings. Advanced stores one ten-band profile with shared preamp. AutoEq import stages a local file for confirmation. Only Replace commits. The engine applies the profile per deck during overlap and once on the single path. AVPlayer prefers the actual audio track and keeps ReplayGain on player volume until the tap prepares supported PCM. Cast and legacy AVAudioPlayer remain outside the DSP path.

Run the command at the top of Tools/AdvancedEQFixture.swift on macOS. All Android PCM targets passed within 0.08 dB. Two simultaneous decks measured −6.00002 dB. AVAssetReader with the real track ID measured −9.00000 dB for −3 dB ReplayGain and −6 dB EQ. A generic mix ID yielded unity on the same fixture. Verified isolation, live ramps, bypass, discontinuity, Nyquist, fine steps, profile persistence, malformed imports and Basic restoration.

Isolated probes exercised both cancel handlers and Replace, and measured the editor at 288 and 358 points in light and dark across five locales. Device and simulator Debug builds passed signature verification with existing 1.2.3 (410) overrides. Project defaults remain 1.2.1 (373). No install or release. Still check real network streams, physical routes, listening, Files presentation and spoken VoiceOver. Repository gates remain blocked by the historical branch requirement and a missing RemoteLibraryStore.swift in Sources text match in RegressionChecks.sh when run separately.

## Advanced EQ baseline

Advanced EQ baseline 1733fb1. PlaybackEqualizer owns the global profile, import validation and coefficients. PlayerController routes it to the engine and remote tap. SettingsView owns selection, cancellation and accessibility. Preserve Basic presets, master state, navigation, ReplayGain and crossfade. Compare rendered PCM to Docs/ADVANCED-EQ.md within 0.08 dB. Revert the feature commit for rollback. ProjectStateCheck --source-only rejects detached main because it requires agent/alpha-3.7.4-source. Project defaults 1.2.1 (373), test overrides 1.2.3 (410).

[Advanced EQ and AutoEq import — iOS implementation handoff](ADVANCED-EQ.md) · Android 415 controls, five locales, import fixture and audio checks. Implemented for iOS testing.

## Direct Pop Party request without advertising • 1.2.3 (410)

On the phone, switching albums was a requested retest. Battery loss predated that navigation. When the vendor request times out, Core Bluetooth retrieves the verified peripheral by UUID, checks the connected battery and vendor services and actively requests a connection even without a discovery callback. If connected, read 180F/2A19 when offered and request a fresh JieLi read when AE00 is present. Keep a single pending request until player visibility or output changes. No background monitoring. The user explicitly chose an empty meter until a live response arrives.

Physical LabSync test on this build. Verified active primary identity. At 14:40:27 UTC SDK status 4, retrieved=true, systemMatch=false and battery.pop.direct.requested. No connection or battery response before the player became inactive at 14:40:44. This is a connection attempt, not evidence of a completed read. No verified live iOS battery source while linked. See [JLab Pop Party](https://help.jlab.com/pages/how-to-use-labsync-with-pop-party) and [Apple connection behavior](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/connect%28_%3Aoptions%3A%29).

Signed Debug installed and checked against the receipt, same build and library file metadata. Device and simulator builds and offline identity, battery and charging fixtures passed. Revert this change to restore the prior discovery fallback.

## Renamed JLab Pop Party and LabSync • 1.2.3 (410)

iOS playback. Verified direct Debug installation and library file metadata. A renamed primary had an unclassified route. Discovery now checks exact radio matches with JieLi type 2 and product 0025 independently of the display name. A bounded scan and the SDK's local connection history let the app recognize previously verified devices across relaunches. Only the identity is used for reconnect. A missing or changed SDK cache falls back to live discovery. Generic Bluetooth routes can still use name hints. Never use a previous battery reading as a fresh one.

Physical phone evidence. Renamed primary alone returned 94% unplugged repeatedly. During the join, the iPhone switched audio to the other speaker (100% on power), then switched back to the primary. Verified identity lookup succeeded but its BLE connection timed out with JL_EntityM_StatusConnectTimeout (4). The standard service fallback returned no level. [JLab's Pop Party instructions](https://help.jlab.com/pages/how-to-use-labsync-with-pop-party) document app disconnection in LabSync. Live levels in LabSync remain unavailable on this setup. Do not assume the JLab app was the cause. No second meter without an independent reading.

Device and simulator compiled. Swift fixtures passed for renamed hardware, missing and mismatched identities, two identical aliases, charger flags and stereo ordering. Verify linked and standalone behavior separately. Revert this change to remove identity recovery.

## Per-device charging bolts • 1.2.3 (410)

iOS playback. User confirmed the JBL app shows the same percentages. Leave levels unchanged. For the original Xtreme only, the phone recorded 0xCB / 0x4B transitions at the same 75% in the cable test. Use the high bit as an external power indicator, independent of the percentage. Keep the yellow SF Symbol with its speaker after channel ordering. The bolt indicates reported power and cannot establish current flowing into the cell. JieLi speakers, earbuds and cases use explicit SDK flags. Standard level alone gives no bolt. No extra polls or layout changes.

Device and simulator builds passed. Swift fixtures covered all byte values, all four paired flag states with equal levels, stereo reversal, solo and full. Installed Debug in place and verified receipt, version and unchanged library metadata. Check bolt visibility on physical hardware. Revert this commit to restore the percentage-only UI.

## Xtreme battery byte test • 1.2.3 (410)

The previous phone log showed 10 paired exchanges at 75% for each speaker. This Debug update keeps the validated tag 0x44 byte in primaryBatteryByte and peerBatteryByte alongside the existing percentages. No raw packets, names or addresses. The high bit is unverified. Compare the same speaker before, during and after connecting power. Keep the player visible. Do not infer charging from the bit alone. No display or polling changes. Device and simulator builds passed, including a separate Swift fixture sweep of all 256 byte values with opposing high bits. Installed in place, verified receipt and unchanged library metadata. Revert this commit to remove the byte fields.

## Paired Xtreme percentage diagnostics • 1.2.3 (410)

Installed Debug in place and verified receipt, version and unchanged library metadata. The previous count=2 confirmed separate records but logged only the first meter's percentage on changes. Each battery.xtreme.result now reports primaryPercent and peerPercent for available validated records, plus leftMeterPercent and rightMeterPercent for pairs after stereo ordering. No meter, polling or transport changes. Device and simulator builds passed. Synthetic tests covered 75/100, reversed channels, two equal readings and missing data. Check fresh on-device results before diagnosing a charging or rendering issue. Revert this commit to remove the added fields.

## Vertical player spacing correction • 1.2.3 (410)

The requested spacing was between player control rows. Supersedes 0ed1d43. Restore the two meters to the outer thirds and keep their size. The original four flexible spacers now share free height again. The background reads the transport and secondary row bounds to place the speaker artwork independently. No Bluetooth changes. The physical log confirmed repeated paired responses before this UI edit. Device and simulator compiled. Check the playback buttons, secondary buttons, volume and bottom controls on the phone with both speakers connected. Revert this commit to recover the previous layout.

## Paired JBL spacing • 1.2.3 (410)

The owner confirmed two live Xtreme battery levels on e262995. The iPhone screenshot showed both meters near the outer edges. iOS playback now centers the pair under the two 15-second buttons. Meter size, single-speaker placement, controls and Bluetooth behavior stay unchanged. Device and simulator builds passed. Checked alignment and non-overlap at six widths in both artwork modes. Verify the updated spacing with both speakers linked. Revert this layout commit to restore outer-third placement.

## Xtreme discovery retry • 1.2.3 (410)

On the phone, 75d2df9 matched the Xtreme but lost the A2DP route before BLE connected. The restored route had no match in the first scan. iOS playback now retries discovery up to twice while the player is visible, skips nonconnectable advertisements and reuses a recent match only on the same route within 120 seconds. Check battery.xtreme.advertised, reconnect, retry, query and result in order as applicable. No live pair response verified yet. Device and simulator compiled, decoder fixtures passed. Revert this follow-up to return to single discovery.

## Original JBL Xtreme pair test • 1.2.3 (410)

iOS playback owner. The reconnect before this update showed a recognized Xtreme route but no reading. The earlier decoder had no live input. This test connects the JBL Connect information query to the matching BLE service on radio-hinted Xtreme routes and tries bounded reads if notifications fail. See [transport reference](https://github.com/NiceDayZc/openjbl/blob/main/docs/PROTOCOL.md). A single speaker uses twice the original artwork size. Two meters fit the outer thirds without shifting controls.

Device and simulator builds passed. Installed Debug in place and checked receipt, version and library file metadata. Fixture checks passed for duplicates, fragments, stereo order and single speakers. Physical verification pending. Check battery.xtreme.result for count 2 while linked, then 1 on departure, then 2 on rejoin. Do not assume BLE returns both records just because Android SPP does. Revert this commit for the previous single-meter behavior.

## JBL artwork follow-up • 1.2.3 (410)

The phone identified Pop Party correctly. Two JBL route events had the original Xtreme radio hint but no matching BLE service callback. The monitor now uses that hint immediately for artwork on otherwise unidentified routes, excluding known headphones. This heuristic can match other devices with the same prefix. Battery fill still requires a validated reading. Both builds and route fixtures passed. Direct installation verified against the new receipt and library file metadata. Pending live icon and charge verification.

## Renamed JBL routes • 1.2.3 (410)

Phone logs showed two A2DP connections that took the headset path. Both exposed Excelpoint, lacked standard battery service and failed notification setup with error 10. The revised monitor checks the original Xtreme radio hint in either byte order and requires a matching JBL service before switching an unidentified device to speaker artwork. Named headphones are excluded. No device identifiers are logged. This adds classification only. A live JBL Connect battery transport remains unverified.

Both builds and offline classification checks passed. Direct installation verified with unchanged library file metadata. Check battery.route.classification and battery.speaker.identified in the next live session.

## Speaker battery test • 1.2.3 (410)

Installed Debug directly on iPhone and verified the receipt and library file metadata. Active speaker routes use the shared artwork, localized VoiceOver labels, bounded discovery, adaptive polling and diagnostics. A verified Pop Party product can supply a single vendor level. Standard BLE readings require a matching route and readable or notifying battery service. Renamed devices may need a recognizable alias. No live Xtreme serial channel has been established. The JBL decoder and pair layout are for validation until an independent second reading can be obtained.

Both builds passed. Offline Mac and simulator fixtures passed for Xtreme framing, pairing, channel reversal, missing or invalid records, fill levels and 5/30 second cadence. Pre-install phone diagnostics showed JBL headphone events only. Pending physical tests include Now Playing layout, Pop Party, both original Xtremes, reconnection and headset regressions. Refer to Docs/SPEAKER-BATTERY.md for the test matrix.

## Speaker battery parity • 2026-12-30 • ready for iOS investigation

Read the [speaker battery implementation handoff](SPEAKER-BATTERY.md) and use the [shared transparent speaker artwork](SpeakerBattery.png). Start with a physical iPhone transport check in HeadphoneBatteryMonitor. Original JBL Xtreme can report both members over one Android control connection. JLab Pop Party reports one precise local percentage across three mirrored fields. Classify the speaker before broad JLab earbud matching. PlayerViews owns the meter layout. The handoff includes read-only queries, test packets, placement, timing, translations, fallback and hardware checks. iOS support remains unverified. No app build or release change.

## Crossfade test build • 1.2.3 (410)

Direct iPhone installation verified against the new receipt. Database and catalog cache sizes and timestamps matched. Project defaults remain 1.2.1 (373). Settings → Playback → Track Transitions defaults to crossfade off, five seconds, manual skips off and continuous album preservation on. The ReplayGain confirmation now handles song and album selections through the same themed sheet.

Two player nodes feed independent gain stages, a shared mixer, EQ and limiter. The existing clock triggers overlap and a dedicated 5 ms timer follows incoming player sample time. Timing is approximate. Remote playback uses the file cache and may wait for the first complete file. Mixed stereo and surround boundaries fall back to ordinary playback. Simulator renders exercised WAV, MP3, AAC, FLAC, different rates and six-channel FLAC, pause and restart, limiter and gapless scheduling after disabling. Five-second render events occurred at 2.505 and 5.005 seconds. Hardware listening, service interruptions, long queues, Navidrome, Bluetooth, vehicle metadata and battery measurements remain pending. No store upload.

## Manual ReplayGain analysis • 2026-12-30

Under Playback → ReplayGain Analysis, **Analyze Local Library** opens a teal and white menu in all five languages. **Analyze missing results in library** uses the unfiltered local catalog and reuses previous measurements. **Choose an album** and **Choose a song** open searchable pickers. Charging reminders appear before confirmation. The cancellable utility task decodes one file at a time and retains completed results across runs. No automatic scan, streaming download or music file edits. Keep MeiKyo open while analyzing. Playback still defaults to Off and embedded gain takes priority.

The new replay_gain table in resonance.sqlite uses the file path, size, inode and modification date. Track and album measurements use K weighting, gated 400 ms blocks, a −18 LUFS target and sample peak limits. A missing album value can require measuring tagged tracks to include the whole album. Completed measurements are reused. Mono, stereo and recognized 5.1 layouts are supported. Unsupported layouts and unreadable files count as errors.

Swift parse, Debug simulator and signed device builds passed. Isolated macOS and iPhone 17 simulator tests covered persistence, partial album reuse, embedded tags, repeat runs, silence, missing files, invalidation and cancellation. Synthetic stereo and surround checks matched the reference meter to 0.1 LU. The branch guard still blocks the regression script. UI, real-library battery use and audible playback remain unverified on hardware.

Direct Debug install verified on iPhone at 1.2.3 (410), with diagnostics and unchanged database and cache sizes and timestamps. No version edits or Apple upload. Project defaults remain 1.2.1 (373).

## Dropdown audit — 1.2.3 (410) • 2026-12-30

ReplayGain now uses the shared teal and white popover. The source audit found 14 themed selector sites, a sleep timer and five themed action menus. Seven native pickers are inline or segmented. System context menus and confirmation dialogs retain their native appearance.

Swift parsing, simulator and signed device builds passed. The branch guard blocked the regression script. Verified the new installation receipt on the iPhone and unchanged database and cache sizes and timestamps. Visual and interaction checks remain pending for ReplayGain, long genre lists, playlist and download actions, disc selection and the sleep timer.

For simple interface changes, continue direct in-place iPhone updates and verify each installation. Keep 1.2.3 (410) until the user requests a number change.

## Menu colors — 1.2.3 (410) • 2026-12-30

Local and streaming Library Options, playlist lists and pickers, playback queue and bookmarks, visualizer safety and presets, background crop and the Settings selection popover now share the metadata editor’s teal and white palette. Editable metadata retains its custom text color. Native system menus remain unchanged.

Swift parsing and the iPhone 17 simulator build passed. The branch guard blocked the regression script. Pending visual checks include Apply and Cancel on both libraries, active selections, playlist and queue editing, and preset selection. Installed the menu changes directly over 1.2.3 (410) on the iPhone. The installed bundle location matched the new receipt and the database and three cache files retained their reported sizes and timestamps.

## Build 410 installed on iPhone — 2026-12-30

The user resumed installation after the editor changes. Rebuilt Debug 1.2.3 (410) from 1eeacde with test diagnostics and CarPlay Audio verified. Updated 409 in place. The phone reported 410 and the library database and three catalog caches retained their sizes and modification times. App launch and on-device playback and visual checks remain with the user. TestFlight remains at 409.

## Metadata editor colors — 1.2.3 (410)

The artist, album and track editors use Project Watch's #006699 dialog color with white controls, captions and explanatory text. Only editable values, prompts and the insertion cursor follow the existing iOS text accent. Field backgrounds adapt for contrast. This follows the split in Project Watch's MainActivity.editorField, editorLabel and MeikyoUi.styleDialog while retaining native iOS sections and navigation. Swift parsing and the iPhone 17 simulator build passed. Visual verification of the top and scrolled artist form is pending. The subsequent device rebuild and installation are recorded above.


## ReplayGain — 1.2.3 (410), simulator only

Settings → Playback → ReplayGain defaults to Off. Track reads per-song gain. Album uses album gain with track fallback. Missing gain leaves audio unchanged. Boosts require peak metadata, are limited to headroom and capped at 12 dB. AVPlayer and compatibility playback additionally cap at full player volume. Cast receiver audio is outside this processing path.

PlayerController applies gain separately from the volume slider. MetadataReader reads local FLAC comments and MP3 ID3v2.3/v2.4 TXXX fields without reading picture frames. The gapless engine uses the EQ global gain before multichannel routing. Only the current file and an already preloaded local successor need tag lookups. RemoteLibraryStore carries server metadata in its cache and can request the selected song for older catalogs. Disabled mode does no extra song fetch or file tag lookup.

The iPhone 17 simulator on iOS 27.2 measured all 18 level checks within 0.001 dB of expected values, including stereo and six-channel FLAC, MP3, peak limiting, untagged bypass and switching off. Gapless playback advanced from a track-only −9 dB file to −3 dB album gain and reset on an untagged item. Three real streams played, including a six-channel source. Each returned empty ReplayGain metadata. A temporary −6 dB test value changed AVPlayer volume from 0.08 to 0.040095. No actual tagged stream or physical-device output was measured. Test harness removed, clean simulator build installed and launched, saved preference verified off. The old regression gate remains blocked by its branch check. Build 409 remains the latest TestFlight upload.


## TestFlight 1.2.3 (409) — 2026-12-30

Xcode uploaded source d96bae53 as an internal-only test build at 11:00 AM Arizona time. After processing, export compliance was saved using the previously confirmed “None of the algorithms mentioned above” answer. Verified 1.2.3 (409) marked **Testing** in the existing SaiyanTesters internal group, with two testers. Installation on the phone is unverified. Build 408 was Waiting for Review before this upload and was left alone.

For internal tests, use Xcode with automatic signing, the agreed marketing version, the next unused build number, RESONANCE_TEST_BUILD, testFlightInternalTestingOnly enabled and manageAppVersionAndBuildNumber disabled. The existing group uses automatic distribution for Xcode builds. Verify the build in the group's Builds tab after compliance. Do not change groups, credentials, public testing or App Review. Keep internal-only builds separate from any future release archive.

The archive passed signature checks. Confirmed CarPlay Audio, five UI and permission localizations, test logging, and a matching MeiKyo executable and dSYM UUID. Archive and logs retained on the project server. Google Cast and five JieLi binaries shipped without matching vendor dSYMs. Check for vendor symbols when updating SDKs.

## Implementation checkpoint — 2026-12-30

- Read all 215 translatable Project Watch mobile entries per language. Reused shared terms and added iOS labels. Both catalogs compiled and decoded into 392 UI entries and three permission strings per language. English is the development language. Some long instructions, service statuses, dynamic counts and errors still fall back to English. Review wording and truncation on-device.
- Release defaults to local logging off. Instrumented builds default to logging and verbose events on. Each stores separate preferences. Disabling keeps the 100 MiB file. Recent errors have their own Clear action. Save exports a copy through Files. The Cast SDK's optional discovery diagnostics are disabled independently.
- Swift sources passed iOS 17 arm64 type-checks with and without RESONANCE_TEST_BUILD using Xcode 27.2 and SDK 27.2. Isolated logger tests passed for defaults, verbose filtering, retention after disable, deletion and common credential redaction. Both privacy manifest variants passed plist and selection checks. Swift parsing and the lyrics fixture passed. The historical regression gate refuses the Mac branch and its first project assertion expects obsolete PBX comments and later build 354. The full suite has not passed. ProjectM OpenGL and vendor deprecations remain.
- Existing safe-area insets and alphabet spacing match across local and remote browse views. No changes to Settings navigation or system inset policy. Check the notch, home indicator, long labels, landscape, transparent headers and fading on devices. Test VoiceOver on playback, alphabet navigation, visualizer, artwork, crop actions, password concealment, Files export and hidden modules. Do not claim [accessibility support](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels/) before completing those tasks.
- Reduced duplicate grid construction, repeated crop image preparation and visualizer preset allocations. All image sets have source references. Capture device traces before claiming runtime gains. Preserve the distribution archive and dSYMs. No archive, install or submission in this pass.
- [Apple submission requirements](https://developer.apple.com/app-store/submitting/) are met for the SDK and deployment target, including the announced April 2027 floor. Both manifests now cover [user-selected file timestamps](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons). Validate localized [purpose strings](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-purpose-strings/) in real prompts.
- Before shipping, reconcile the public privacy policy and App Store answers with Cast and other SDKs, provider retention and local export. See [privacy review](APP-PRIVACY-QUESTIONNAIRE.md). Validate the signed archive, entitlement, SDK signatures, privacy report, age-rating responses and current App Review status. No changes to the live policy, App Store Connect, credentials or tester groups.

## Mac handoff — 2026-12-30

The last documented submission was MeiKyo 1.2.3 (408) on December 18, with CarPlay, audio interruption recovery and earbud battery fixes. Review status needs a fresh check. Repository defaults remain 1.2.1 (373). Do not infer the live version from source defaults or increment either number without instruction.

The current 1.x pass covers diagnostic controls, language resources, VoiceOver, password visibility and a layout and performance review. Keep existing iOS Settings navigation. No new release requested. The ten 2.0 items below remain planned.

Update this GitHub handoff at each implementation, validation and release milestone. Record the verified source, tests, remaining checks and any unpublished Mac changes. Preserve both platforms’ roadmap updates.

## MeiKyo 2.0 roadmap

These ten features are planned for Android (Project Watch) and iOS (Project Resonance). They are separate from the current 1.x release work. The phases are a proposed implementation order.

| Phase | Feature | What users should be able to do | Android effort | Difficulty |
| --- | --- | --- | --- | --- |
| 1. Playback | ReplayGain | Choose track or album gain for consistent volume. | 1–2 days | Low |
| 1. Playback | Crossfade | Blend consecutive songs while retaining gapless playback when disabled. | 3–5 days | High |
| 1. Playback | Parametric EQ and AutoEQ | Adjust filter frequency, gain and bandwidth, and load headphone profiles. | 4–7 days | High |
| 2. Library | Smart playlists | Save rules based on tags, ratings, dates and play history. Keep results current. | 2–4 days | Moderate |
| 2. Library | Personalized mixes | Rediscover music using favorites and listening history. | 2–4 days | Moderate |
| 2. Library | Automatic offline downloads | Keep selected favorites and playlists available offline as membership changes. | 2–4 days | Moderate |
| 3. Streaming | Multiple servers | Browse several sources together and retain the correct source for each track. | 3–5 days | High |
| 3. Streaming | Jellyfin | Connect, browse and stream a Jellyfin music library. | 3–5 days | Moderate |
| 3. Streaming | Plex | Authenticate with Plex, choose a server and play its music. | 4–7 days | High |
| 3. Streaming | SMB and WebDAV | Browse and play music from network folders over either protocol. | 4–7 days | High |

The preliminary Android estimate is 6–10 weeks of focused development and testing, assuming shared infrastructure. Estimate iOS separately after checking platform support and existing functionality. The main uncertainties are crossfade, Plex authentication and track identity across servers.

### Implementation and verification

- Start with a playback baseline for ReplayGain. Test tagged and untagged tracks and confirm that disabling processing preserves existing playback. Keep new audio processing optional.
- Reuse the catalog and listening history for playlists, statistics and mixes. Update affected entries incrementally. Avoid redundant scans and keep expensive work off the UI thread.
- Preserve layouts, swipe navigation, artwork transitions and responsiveness. Validate each feature independently before integration, then retest local and streaming playback, queue continuity, interruption recovery and existing car and watch integrations.
- Use the existing [verified project state](PROJECT-STATE.md) for release context. Check the active iOS checkout before starting. Preserve current CarPlay entitlement and distribution constraints.

## MeiKyo 1.2.1 (373) — 2026-12-14

Apple confirmed upload and began processing build 373. Check processing in App Store Connect before selecting the build for review. No review submission or public release was performed.

Local and streaming artist and album pages scroll artwork and actions together with the content. Fixed navigation stays transparent there and across Settings. The user confirmed detail navigation on iPhone 17 simulator build 371. Build 372 launched with the Settings change. Settings visual acceptance remains open.

- Source branch `agent/meikyo-121-373`, local code commit `98e18a4` based on GitHub main `e25b9c4`. Use updated GitHub main for future work.
- Release archive in Xcode Archives, 2026-12-14. As with 368, omit the CarPlay scene from the release plist and clear CODE_SIGN_ENTITLEMENTS and SWIFT_ACTIVE_COMPILATION_CONDITIONS for distribution. Keep RESONANCE_TEST_BUILD diagnostics on for feature testing only.
- Missing vendor dSYMs for GoogleCast and five JieLi frameworks limit symbolication. Upload succeeded.
- CarPlay startup changes are in source. Before enabling CarPlay, replace navigation-only CPSearchTemplate with A–Z artist browsing, obtain Audio entitlement and provisioning, and verify dashboard-first launch and playback. Cast hardware validation remains open.

## R-MEIKYO-1.2.0 — Continue the live-build feature port

- Source baseline: GitHub `main` at `9f3f9a1`, MeiKyo 1.1.1 build 354 (`com.briangarcia.meikyo`).
- Test build: 1.2.0/build 368, signed Debug build installed on the user's iPhone 17 Pro. The user confirmed the JBL Live 770NC battery percentage is visible. Keep existing app data during installation.
- Completed scope: audiobook support; genre metadata, Album Artist grouping, filters and sorting in both local and streaming libraries; library options; Android-matching player control rows and MilkDrop asset; Project Watch/JLab earbud battery UI; JBL Live 770NC battery via its Excelpoint BLE service; headset route recovery; and the 10-band equalizer. The user confirms these functions work, including audible EQ and the JBL battery meter. Do not relist them as missing.
- Remaining acceptance: Google Cast device validation and CarPlay entitlement/provisioning plus supported-host validation. Wear OS remains deferred until the user has an Apple Watch to test with.
- Preserve the live Lyrics module and artwork lyrics flow. Do not rework lyrics. Preserve existing gapless scheduling and use the existing cached music library on launch; do not add a startup scan.
- Test diagnostics are compiled on for Debug using `RESONANCE_TEST_BUILD`. Release/App Store builds omit that condition; when the tested issues are resolved, disable verbose debugging before submission.
- Build 356 restores the bottom mini-player position by translating the 58-point bar upward 29 points; its dimensions and layout reservation are unchanged.
- Build 357 matches Android's 10-band equalizer presentation, preset profiles, ±1500 mB user range, and 150 ms apply debounce. Millibels convert to decibels at 100 mB per dB.
- Build 358 adds a ten-band processing tap to AVPlayer stream playback and lets the User preset button toggle its sliders open or closed. EQ remains excluded from Cast, where receiver processing applies.
- Build 359 attempted to bind the stream processing tap to the loaded audio track; the device uses iOS 27, where Apple specifies a mix-wide tap for streaming output.
- Build 360 uses Apple's iOS 27 preferred-format processing tap on the mix-wide stream output and logs tap preparation and its first audio buffer to the Debug diagnostics file for device verification.
- Build 361 corrects the gain conversion to 100 mB = 1 dB (so Android's ±1500 mB slider is ±15 dB) and scales the graph to that range. It also moves underlying navigation pages off-screen while Settings is open and guards the return layer against re-entering Settings.
- Build 367 added bounded CoreBluetooth connection retries, strong retention of pending peripherals, and JBL GATT diagnostics. Device traces showed `0x06` was rejected; build 368 sends the JBL Excelpoint battery request `0x25`, and the user confirmed the Live 770NC meter now displays battery level. Build 367 route logs also verified automatic audio-engine recovery after headset reconnect.
- Next acceptance: complete Google Cast discovery, local/remote playback, receiver controls, disconnect restoration, and confirm AirPlay still works. Preserve existing gapless playback and lyric behavior. Keep test diagnostics enabled during feature testing; disable temporary debug instrumentation for App Store builds once issues are resolved.

## R-NOW-PLAYING-VERTICAL-RHYTHM

- Status: implemented and visually accepted by the user.

- Goal: use the visible gap above the seek bar to bring it closer to the metadata and distribute vertical space more evenly across transport, secondary controls, volume, and lower action rows.
- Owner: `PlayerViews.swift` owns the Now Playing VStack and `TrackScrubber` geometry.
- Invariants: preserve artwork size, button order, button dimensions, control actions, seek accuracy, gestures, and playback behavior. Do not change playback services.
- Behavior oracle: compare the iPhone 17 Pro screenshot at the same artwork focus setting; seek line should sit higher, while the four control rows have more even vertical gaps and remain visible above the bottom safe area.
- Rollback: revert only the conditional Now Playing stack spacing and scrubber geometry adjustments.

## R-CARPLAY-AUDIO-PORT — Add native CarPlay browsing over MeiKyo playback

- Goal: follow `IOS_CARPLAY_PORTING.md` to add Local Library and Streaming Library CarPlay surfaces backed by the existing stores and one existing `PlayerController`.
- Owners: a CarPlay scene delegate/coordinator owns template lifecycle and projection; `LibraryStore` and `RemoteLibraryStore` remain catalog authorities; `PlayerController` remains playback/queue/Now Playing authority; `AppSettings` supplies active sort/filter/group/theme choices.
- Invariants: no duplicate player/session, no full-library scan on connection or per screen, preserve phone queue and CarPlay/phone state sync, preserve existing audio session and gapless behavior, never expose credentials or full URLs, cap template lists, and do not change playback code solely for CarPlay.
- Smallest causal path: register a CarPlay template scene; introduce one coordinator that projects cached artists/albums/tracks and delegates selections/search to existing services; observe lifecycle and current player state without creating a second playback graph.
- Acceptance: launchable app with the required CarPlay audio entitlement; exactly two root choices; local and remote artist→album→track browse using active sort/filter; complete-album queue replacement starting at the selected track; native Now Playing and synchronized controls; search, artwork loading, reconnect/disconnect, and theme changes on a supported host.
- App Store distribution is not required for development testing, but Apple requires an approved `com.apple.developer.carplay-audio` entitlement in both the App ID and development provisioning profile. Signature inspection confirmed the installed build 368 lacks this entitlement, so the CarPlay surface is not yet available on the car.
- Rollback: remove the CarPlay scene registration, scene/coordinator code, and `CarPlay` framework references; leave existing phone catalog and playback paths untouched.


## R-SIMULATOR-LAUNCH-PARITY-354 — Continue runtime acceptance

- Status: build 354 installed and launched successfully on the booted iPhone 17 / iOS 26.5 simulator.
- Current screen: first-run Privacy Policy. Accept it before checking Settings, disc selectors, audiobook Genre grouping,
  download completion notice, and the conditional BLE battery UI.

## R-ANDROID-PARITY-NON-WEAROS — Complete non-WearOS parity pass

- Status: implemented in the current working tree; no physical-device acceptance yet.
- Added conditional standard BLE battery reporting, multi-disc selectors, Genre-based Audiobooks grouping, staged
  Library/Streaming options with Apply/Cancel, and a persisted completed-download notice.
- Validation: final strict simulator and generic-device preflight passed. `Tools/RegressionChecks.sh` remains blocked by
  its existing LRCLIB label assertion, unrelated to this pass.
- Manual acceptance: test a JLab that advertises Battery Service, a device with no exposed battery data, local/remote
  multi-disc albums, tagged audiobook files after refresh, Cancel versus Apply, and completion notice persistence.

## R-IPAD-COMPATIBILITY-FIRST-PASS — Complete iPad adaptation and acceptance

- Status: first pass implemented and launched on the iPad (A16) simulator. Target family, orientation defaults, and
  iPhone-specific wording are adapted; full iPad runtime acceptance remains open.
- Automated evidence: RegressionChecks, diff check, Debug iPad build, install, launch, and privacy-screen screenshot
  passed. No physical iPad test has been performed.
- Next: test portrait and landscape, split-screen/Stage Manager widths, Library, Streaming, Settings, Now Playing,
  lyrics, downloads, metadata editors, Files-folder access, and fullscreen projectM. Record any fixed-width or gesture
  ownership defects before preparing an iPad-capable App Store build.

## R-MEIKYO-1.1-BUILD351-SUBMISSION — Process and submit the production upload

- Status: uploaded to App Store Connect as MeiKyo version 1.1/build 351; Apple reported that the package is
  processing. It is not yet verified as processed, attached to the 1.1 submission, or submitted for review.
- Source: `RemoteDownloadService.swift` contains the build-351 move/access-mode and failure-diagnostic repair. The
  handoff, README, and this queue are updated with the exact provenance and remaining acceptance work.
- Automated evidence: archive, export, local signing checks, and authenticated upload passed. The physical phone was
  not launched or updated, and the download behavior has not been claimed as runtime-verified.
- Next: attach build 351 to version 1.1, finish export compliance and review metadata, submit for review, then test an
  all-caps PIERROT download and the resume flow on the phone.

## R-AUDIOBOOK-LRC-REPRESENTATION-MATCH — Match the phone's audio filename to its adjacent LRC

- Status: implemented, strictly validated, signed, and installed in place as MeiKyo 1.0/build 342; physical runtime
  acceptance remains user-run.
- Owner: `LibraryStore.swift` inventory matching through the pure `LyricsCompanionMatcher.swift` service helper.
- Proven baseline: build 334 enumerated 36 LRC files but cached zero companions. The copied phone database stores the
  first audio filename as `01 - Chapter 01_ An Unexpected Party.mp3`, while the adjacent file is named
  `Chapter 01 - An Unexpected Party.lrc`; exact stem matching therefore cannot pair them.
- Goal: pair representation-equivalent audio/LRC stems only when both files have the same normalized parent folder.
- Preserved invariants: direct exact sibling lookup remains first, files stay in their selected folder, no LRC is copied
  into MeiKyo's music folder, manual overrides retain priority, and unrelated folders cannot cross-match.
- Smallest causal lever: normalize importer-added leading numbers and punctuation in one production matcher used by the
  scan; do not change playback, import, folder authorization, or LRC parsing.
- Automated oracle: compile and execute `Tools/LyricsCompanionMatcherFixture.swift` with the production matcher. It must
  match the exact Chapter 01 device representation, Chapter 1/01 Prisoner representation, plus Chapters 02/04, reject
  another chapter, and reject another folder.
- Manual acceptance: after an in-place build install, run a library scan and play Chapters 2 and 4. Their Lyrics buttons
  must enable automatically in Now Playing and the visualizer. Chapter 3 remains excluded because it has a manual override.
- Rollback: remove `LyricsCompanionMatcher.swift` and restore exact match-key construction in `LibraryStore.swift`.

- Build 337 validation: the focused fixture, signed Release build, strict signature verification, and in-place install
  passed; standard no-scheme, AppIntents SSU, and vendored HLSL warnings remained non-blocking.

- Build 338 adds LRC header metadata matching for `[resonance-id]`, title, album, artist, track, and disc fields. The
  local sidecar must still be present on the phone; the filename is now only a fallback identity.
- Build 339 adds a selected-folder-wide coordinated metadata search for File Provider cases where immediate sibling
  enumeration returns no LRC files.
- Build 340 makes the rescan happen in the audiobook playback-load path, before lyric lookup, and replaces the
  one-shot enumerator fallback with an explicit coordinated directory walk so newly copied LRC files are checked.
- Build 340 manual acceptance: play Chapters 2 and 3 with their LRC files already beside the MP3s; each should load
  automatically without manual import. Do not treat the signed install as runtime acceptance.
- Build 342 fixes verified metadata decoding for BOM-less UTF-16LE LRC files and retains the exact MP3-parent-folder
  lookup. The focused fixture proves title/album/track matching from UTF-16LE metadata before device installation.

## R-REMOTE-DOWNLOAD-ORIGINAL-FILENAME — Preserve server filenames for future downloads

- Status: implemented, strictly validated, signed, and installed in place as MeiKyo 1.0/build 337; physical download
  acceptance remains user-run.
- Owner: `RemoteLibraryStore.swift` carries the original manifest/Subsonic path filename, and
  `RemoteDownloadService.swift` owns foreground/background destination naming.
- Proven baseline: the prior downloader generated `01 - Chapter 01_ An Unexpected Party.mp3` from track metadata and
  sanitized `:`, rather than retaining `Chapter 01 - An Unexpected Party.mp3`.
- Goal: preserve the remote catalog/path filename first; use HTTP `Content-Disposition`/suggested filename as a fallback,
  and use the generated metadata name only when neither original source provides a usable name.
- Preserved invariants: artist/album folder organization, supported-audio extension checks, duplicate replacement choices,
  atomic moves, background resume, indexing, artwork writing, and existing downloaded files remain unchanged.
- Manual acceptance: download a newly removed test track whose server filename differs from its metadata-generated name,
  then inspect Files and confirm the server filename is retained. Existing files are not automatically renamed.
- Build-336 warning record: the standard empty/no-scheme destination warning, AppIntents SSU archive warning, and
  existing vendored HLSL `format-extra-args`/deprecated `sprintf` warnings were observed and were non-blocking.
- Rollback: remove original filename propagation and restore the generated destination leaf while retaining the LRC matcher.

This is the lightweight execution record for the current phase. Each item names its owner, evidence, acceptance
oracle, and rollback point. Generated logs, diagnostics, screenshots, and build outputs remain outside Git.

### R-PROJECTM-TRANSPORT-AUDIOBOOK-LRC — Add fullscreen transport and reliable local audiobook lyrics

- Status: implemented in MeiKyo version 1.0/build 320 and installed in place; physical UI/audio acceptance remains user-run.
- Owners: `ProjectMFullscreenView.swift` owns the dismissible HUD layout and transport presentation; `PlayerController.swift`
  remains the sole owner of previous/next/seek playback mutations; `LyricsService.swift` owns local companion-file lookup
  and parsing.
- Goal: place Exit in the former play/pause position, place transport controls in the former Exit position, add previous/
  next buttons and a bottom seek bar, and automatically recognize same-basename local `.lrc` files for local playback.
- Invariants: all transport controls remain inside the existing dismissible HUD; playback queue, seek authority, imported
  lyric precedence, provider fallback, and local file parsing remain unchanged; no individual visualization assets change.
- Behavior oracle: reveal the visualizer HUD, verify Exit, previous, play/pause, next, and seek all occupy the intended HUD;
  mark an album as an audiobook, start a track with an adjacent same-basename `.lrc`, and verify lyrics load without import.
- Automated acceptance: `git diff --check`, source contracts, strict simulator/generic-device preflight, signed arm64
  Release build, deep signature verification, and in-place device install passed. Physical-device interaction remains user-run.
- Rollback: revert the HUD transport view and the local sibling lookup change; no data migration is required.

Follow-up: build 321 also makes the fullscreen visualizer refresh `LyricsStore` on presentation so the local scan does not
depend on the parent Now Playing task winning a lifecycle race.

Correction: build 323 removes the build-322 copy behavior. The selected library folder remains authoritative; lyrics are
read in place beside the actual audio file through coordinated external-file access.

Build 324 adds common audiobook LRC encoding fallbacks and privacy-safe lookup diagnostics. Acceptance requires playing
the reported Hobbit chapters on the selected external folder and confirming both Now Playing and the visualizer load the
adjacent files without import or copying.

Build 325 fixes the confirmed stale cached managed-folder URL: cached/database tracks are rebased into the selected
external library folder before playback, restoring sibling LRC visibility without copying sidecars.

Build 326 adds the same relative-path translation directly in LyricsService as a cache-independent fallback.

Build 327 makes directory selection itself authoritative and in-place, eliminating the copied-audio URL that caused the
companion lookup failure.

Build 328 adds a recursive exact-basename search under the selected library bookmark as a cache-independent fallback.

Correction: the physical device database proved that all Hobbit tracks already use external Files URLs. Build 329 removes
the remaining invalid assumption: finding a provider URL and reading it later is not sufficient. It coordinates the actual
audio item, inspects its parent directory, and reads the matching LRC before leaving that coordinated access window, with the selected-folder
security scope active and all directory work off the main thread. Manual acceptance should use Chapters 2 and 4 because
Chapter 3 has an imported override.

Build 331 makes the exact same-basename LRC URL the primary read while the audio URL's security scope is active, then
retains the audio-item coordination fallback. Physical acceptance remains the
Chapter 2/4 test above.

Build 332 adds the selected-folder path as the authority for the companion read: the scan bookmarks the exact matching
LRC, and playback first derives the same-relative-path LRC under the selected folder's security scope. The scan logs
the companion count, separating discovery failure from provider-read failure. Build 331's no-change user result is
recorded as failed runtime evidence.

Correction: build 332 also produced no behavior change. Its fresh device diagnostics showed that playback-time sibling
access still returned no bytes and that no post-upgrade companion scan had occurred. Build 333 removes per-file bookmark
rediscovery: the authorized library scan reads exact adjacent LRC contents into a replaceable private cache, and existing
cached libraries automatically run that scan once after upgrade. Playback uses the cached bytes through the normal parser.

Correction: build 333's private companion cache remained empty after the user waited and manually scanned. Build 334
tries both `<stem>.lrc` and `<full audio filename>.lrc` directly for every audio URL before relying on File Provider
enumeration, forces a v2 upgrade scan, and always logs aggregate candidate/read counts.

### R-SETTINGS-CATEGORY-NAVIGATION — Push Settings categories into dedicated pages

- Status: implemented and corrected for single-tap activation in MeiKyo version 1.0/build 316 and installed in place;
  physical UI acceptance remains user-run.
- Owner: `SettingsView.swift` owns the category hub, category-page presentation, settings controls, and transient
  navigation interaction. No service or persisted-state boundary changes are required.
- Goal: replace the old inline expandable Settings sections with a modern category hub. Selecting a category must push
  its complete controls page from right to left above the hub; the native back action must pop it from left to right and
  reveal the unchanged parent Settings page.
- Invariants: preserve all existing settings bindings, AppStorage/Keychain behavior, QR/file/photo pickers, diagnostics,
  theme rendering, keyboard dismissal, accessibility labels, tab/layer entry points, and the current custom themed
  surfaces. The root Settings edge gesture must not intercept a child page's interactive back gesture.
- Behavior oracle: open Settings from both the layered Settings entry and the Settings tab, confirm the hub shows every
  category without its controls, open each category, confirm the full controls page slides in, use the visible back
  control and an edge swipe to return, and verify a changed toggle/picker persists after returning and relaunching.
- Automated acceptance: `Tools/RegressionChecks.sh`, Swift parsing, `git diff --check`, strict simulator/generic-device
  preflight, signed arm64 Release compilation, deep signature verification, and in-place install on `SaiyanDenawa`
  passed for build 316. Codex did not launch the physical app.
- Rollback: restore `SettingsCategory` to its `DisclosureGroup` implementation and restore the removed root Settings
  edge-drag dismiss gesture; no migration or service rollback is required.

### R-VISUALIZER-ENTRY-EXIT-CONTROLS — Add explicit Playing and fullscreen visualizer controls

- Status: implemented and corrected so Exit belongs to the dismissible visualizer HUD in MeiKyo version 1.0/build 316 and
  installed in place; physical UI acceptance remains user-run.
- Owner: `PlayerViews.swift` owns the Playing-screen entry button and existing photosensitivity gate; `ProjectMFullscreenView.swift`
  owns the fullscreen Exit control and existing `dismiss` boundary. No playback, renderer, preset, or persistence logic changes.
- Goal: expose a clear Visualizer button on the Playing screen and an Exit button inside the same dismissible fullscreen
  visualizer HUD as the other visualizer actions.
- Invariants: the existing first-use photosensitivity warning remains mandatory, the renderer still owns fullscreen
  orientation/lifecycle, double-tap dismissal remains available, and the button actions do not alter presets, playback,
  lyrics, downloads, or visualizer settings.
- Behavior oracle: tap Playing → Visualizer, confirm the existing safety notice appears when unacknowledged, continue into
  the renderer, and tap Exit both before and after revealing visualizer controls; the fullscreen cover must dismiss cleanly.
- Automated acceptance: regression contracts, Swift parsing, strict simulator/generic-device preflight, signed arm64
  Release compilation, deep signature verification, and in-place install on `SaiyanDenawa` passed for build 316; Codex
  did not launch the physical app.
- Rollback: remove the `openVisualizer` callback/button and the fullscreen Exit overlay; retain the existing artwork-tap
  visualizer entry and double-tap dismissal.

### R-NOW-PLAYING-LYRICS-PERSISTENCE — Keep the artwork lyrics panel open during playback controls

- Status: implemented in MeiKyo version 1.0/build 316 and installed in place; physical playback/UI acceptance remains
  user-run.
- Owner: `PlayerViews.swift` owns the artwork lyrics panel state and explicit dismiss actions; `LyricsStore` continues
  to own document refreshes and playback synchronization.
- Goal: seeking, pausing, and resuming must not dismiss the lyrics panel when a transient document refresh publishes an
  empty or replacement value. The panel remains until its X is pressed, apart from intentional track changes and the
  existing fullscreen/import transitions.
- Automated acceptance: regression contracts, Swift parsing, strict simulator/generic-device preflight, signed arm64
  Release compilation, deep signature verification, and in-place install on `SaiyanDenawa` passed for build 316. Codex
  did not launch the physical app.
- Rollback: restore only the document-change dismissal handler in `NowPlayingView`; retain the lyrics store refresh path.

### R-NOW-PLAYING-LYRICS-LOCAL-RESCAN — Re-read sibling LRC files when playback restarts

- Status: implemented in MeiKyo version 1.0/build 313; signed in-place install completed; physical playback
  acceptance remains user-run.
- Owner: `PlayerController.swift` owns the playback-restart event; `LyricsStore` and `NowPlayingView` own the
  local-lyrics refresh boundary. `LyricsService.localDocument` remains the off-main file reader and parser.
- Goal: when a local track starts or restarts playback—including a seek that rebuilds the local gapless backend—re-read
  the current app-private override and eligible sibling `.lrc` file instead of retaining the previously displayed
  document for the same track identity.
- Invariants: local reads remain detached from the main actor; imported overrides retain precedence; provider lookup,
  remote lyric caching, active-line timestamp selection, playback timing, and visualizer lyric consumption remain
  unchanged. Duplicate layered Now Playing views must not start duplicate restart reloads for one playback event.
- Behavior oracle: replace an audiobook's sibling `.lrc` with different timestamps, restart or seek playback without
  changing tracks, and confirm the new timestamps are used. Repeat after pause/resume and verify a non-local remote
  track does not trigger a local file scan.
- Automated acceptance: regression contracts, `git diff --check`, Swift 6 parsing/preflight, signed Release build,
  deep signature verification, and in-place install passed for build 313. The physical device was updated but not
  launched; playback acceptance remains user-run.
- Rollback: revert the playback restart token, the `LyricsStore.reloadForPlayback` entry point, and its Now Playing
  change handler; normal track-change lyrics loading remains intact.

### R-NOW-PLAYING-LYRICS-GEOMETRY — Keep the lyrics panel centered and dismissible

- Status: implemented in MeiKyo version 1.0/build 312 and installed in place; physical UI acceptance remains user-run.
- Owner: `PlayerViews.swift` owns the Now Playing artwork pager, lyrics overlay geometry, and transient control
  hit-testing; no lyrics service, playback, or durable state change is required.
- Seek invariant: `NowPlayingLyricsBubble` observes the shared `PlaybackProgress` publisher directly; it must not use a
  separate timer snapshot for active-line selection after a seek.
- Audiobook invariant: the gapless playback clock must multiply wall-time advancement by the effective time-pitch rate
  and re-anchor when the user changes speed, so synced lyrics track media time rather than elapsed wall time.
- Goal: keep the lyrics panel fully inside the artwork region, center it on every iPhone width, and keep its close,
  maximize, and restore controls above adjacent Now Playing controls.
- Invariants: preserve the 90% opaque panel, active-line centering, LRC import, fullscreen promotion, track changes,
  visualizer lyrics, playback, and tab/navigation gestures. The animation may use a bounded scale/fade transition;
  the unstable matched-geometry path is intentionally removed.
- Behavior oracle: open lyrics from the Now Playing Lyrics button, verify the panel is centered over artwork, tap
  maximize and restore, close it from both states, and confirm the transport controls remain separate and usable.
- Automated acceptance: `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator/generic-device Swift 6
  preflight, signed arm64 Release compilation, deep signature verification, and in-place installation passed. The
  physical app was not launched automatically.
- Rollback: revert only the lyrics overlay geometry/stacking/transition changes while retaining the shared lyrics store
  and importer behavior.

### R-FLAC-METADATA-VENDOR-LENGTH — Prevent rebranded FLAC tags from corrupting

- Status: implemented and installed in MeiKyo version 1.0/build 312; manual file round-trip acceptance remains
  user-run.
- Owner: `MetadataReader.swift` owns FLAC Vorbis-comment serialization; `Tools/RegressionChecks.sh` owns the source
  contract that prevents a stale vendor-length constant.
- Root cause: the vendor text changed from `Resonance` (9 bytes) to `MeiKyo` (6 bytes), but the serialized vendor
  length remained 9. This shifted every later Vorbis-comment field by three bytes after a metadata save.
- Behavior oracle: edit only the track number of a restored `10,000 Days` FLAC and confirm the title, `Tool` artist,
  `10,000 Days` album, and new track number remain unchanged in MeiKyo and an external tag reader.
- Automated acceptance: source-contract regression checks, `git diff --check`, strict simulator/generic-device
  preflight, signed arm64 Release compilation, deep signature verification, and in-place install passed. The physical
  app was not launched.
- Important recovery note: files already written with the malformed block must be restored or re-downloaded; their
  original metadata cannot be safely reconstructed from the corrupted tags.
- Rollback: restore the prior `makeVorbisComments` implementation only if a verified known-good build demonstrates a
  regression; do not roll back to the stale fixed-length vendor field.

### R-NOW-PLAYING-LYRICS-BUBBLE — Show available lyrics over Now Playing artwork

- Status: implemented in the MeiKyo 1.0/build 312 source; regression checks, strict preflight, signed Release
  validation, deep signature verification, and in-place installation passed. Physical UI acceptance remains user-run.
- Owners: `LyricsStore` remains the shared provider/cache/local-override owner; `NowPlayingView` and
  `NowPlayingLyricsControl` own button availability, popover presentation, and long-press import; `NowPlayingLyricsBubble`
  owns scrollable rendering, low-rate active-line highlighting, and full-screen promotion; `NowPlayingArtworkPager`
  owns the artwork-positioned panel and matched-geometry destination; `ProjectMLyricsFeedHost` consumes the shared
  store without starting a second lookup.
- Goal: show a grey disabled Lyrics control when the configured provider has no readable plain or synced lyrics, and a
  gold control plus opaque album-art bubble when lyrics are available.
- Invariants: imported lyrics are stored only in the app-private Application Support override directory; provider
  configuration, HTTPS validation, timing, visualizer rendering, audio, presets, transitions, and fullscreen lifecycle
  remain unchanged; no high-frequency playback observation is added to the visualizer or the Now Playing root.
- Behavior oracle: a no-match track has an unavailable grey button; a synced track has a gold button, opens a 90%
  opaque panel that animates from the Lyrics button back over the album artwork, highlights and centers the active
  timestamped line, and continues to feed the visualizer from the same cached document. The maximize control opens a
  full-screen lyrics view; restore returns to the artwork panel. A long hold opens the `.lrc` importer; an imported file is immediately
  usable and survives relaunch. A local audiobook checks its parent folder for a case-insensitive same-basename `.lrc`
  before remote lookup; missing or invalid sibling files fall back without crashing. First and final lines can also
  be centered, and a plain-lyrics track displays scrollable text without timestamp highlighting.
- Automated acceptance: source-contract regression checks, Swift parsing, `git diff --check`, strict simulator and
  generic-device preflight, signed arm64 Release compilation, deep signature verification, and in-place installation
  passed for beta build 312. The physical phone was updated but not launched; runtime acceptance remains user-run.
- Rollback: revert the local sibling search, app-private override storage, importer modifier, popover presentation, and
  related `LyricsStore` state while retaining the shared provider/cache and existing visualizer lyric feed.

### R-PROJECTM-LYRICS-THREE-LINE-WIDTH — Expand long synced lyrics to an 80%-wide band

- Status: implemented; regression checks, strict preflight, signed Release validation, and in-place installation
  completed as MeiKyo version 1.0/build 309; physical long-verse acceptance remains user-run.
- Owner: `MilkdropText.cpp` owns the native lyric mesh width; `ResonanceProjectMBridge.mm` retains the existing
  1536×256 rasterization and three-row font fitting.
- Goal: allow long synced lyric lines to display up to three complete wrapped rows across approximately 80% of the
  fullscreen visualization width.
- Invariants: preserve lyric text, provider lookup, timing, font fitting, full-text vertical sampling, entry scale,
  fade/feedback animation, audio, presets, transitions, controls, and renderer lifecycle.
- Behavior oracle: use the previously failing long-verse screenshots and confirm the rightmost words remain visible
  in a three-row lyric texture while controls and preset transitions remain responsive.
- Automated acceptance: focused lyric contract, `git diff --check`, Swift parsing, strict preflight, signed Release
  compilation, deep signature verification, and in-place device installation without launching the physical app.
- Rollback: restore the native lyric mesh width from `0.80` to `0.68`; no persisted-data migration is required.

### R-LIBRARY-METADATA-DOWNLOAD-RACE — Preserve local tag edits and prevent stale scan publication

- Status: source implementation complete in the current dirty 1.0/build-313 checkout; automated validation passed;
  physical runtime acceptance remains user-run.
- Owner: `LibraryStore.swift` owns scan publication and targeted metadata refresh; `RemoteDownloadService.swift`
  owns replacement destination selection; `MetadataWriteBatch.swift` owns file-tag writes.
- Change: `LibraryStore` now captures a mutation generation when a scan begins, invalidates it before targeted
  download/metadata refreshes and removals, and discards the scan before or after its database write when newer local
  state exists. The discard is recorded as `library.scan.discarded` without names, paths, credentials, or audio data.
- Evidence: build-311 diagnostics record successful FLAC album/track writes, explicit file deletions, replacement
  downloads, and a full forced scan overlapping metadata saves. The scan can publish a stale `tracks` snapshot after
  targeted saves; replacement downloads also derive their folder and fresh file from remote album metadata.
- Invariants: never delete or move user files during metadata editing; preserve explicit Delete from iPhone behavior;
  replacement downloads must remain deterministic; local library grouping must reflect the current file tags after a
  successful save; external edits must be reread only through an explicit or safely coordinated scan.
- Behavior oracle: edit a downloaded FLAC album to `Yugen`, verify every file’s tag and the Library album after save,
  run a concurrent scan, then replace the download and verify the documented remote-metadata behavior without stale
  library rows or unintended deletion.
- Automated acceptance: source-contract regression checks, `Tools/ProjectStateCheck.sh --source-only`,
  `git diff --check`, and strict simulator/generic-device Swift 6 preflight passed. The preflight emitted only the
  known no-scheme destination, vendored hlslparser, and AppIntents SSU archive warnings. No device install or launch
  was performed for this source change.
- Rollback: revert the eventual scan-generation/metadata-refresh coordination change and any replacement-policy change
  as one isolated commit.

### R-LYRICS-LRCLIB-SEARCH-FALLBACK — Recover lyrics when exact metadata lookup misses

- Status: search-first fix implemented, strictly validated, signed as build 311, and installed in place; physical
  runtime acceptance remains user-run.
- Owner: `LyricsService.swift` owns the opt-in provider-specific fallback; `LyricsStore` continues to own
  cancellation and in-memory result caching.
- Goal: query the corresponding user-configured `/api/search` path first for LRCLIB-compatible profiles and select
  only a candidate matching title, artist, optional album, and duration tolerance; retain bounded ±5-second `/get`
  attempts when search does not produce a match.
- Invariants: no built-in endpoint is enabled or added; the fallback is available only for a provider named LRCLIB
  using a GET endpoint whose final path component is `get`; unrelated providers, POST profiles, authorization, parsing,
  and current-track-only behavior remain unchanged.
- Behavior oracle: the live Kolm / Yugen / Mycelia search record must be selected even when `/api/get` returns 404
  for the app’s duration, while a same-title result for another artist or album must be rejected.
- Automated acceptance: source-contract regression checks, Swift parsing, `git diff --check`, project-state checks,
  and strict preflight passed. Signed legacy-bundle compatibility build 2.1/build 311 passed deep strict
  code-signature verification and was installed in place on SaiyanDenawa without uninstalling or launching. Runtime
  acceptance of Mycelia remains user-run.
- Rollback: revert the LRCLIB search-candidate model, derived search request, and matching path in `LyricsService.swift`.

### R-LYRICS-DURATION-TOLERANCE — Accept lyrics matches within ±5 seconds

- Status: source implementation, strict preflight, signed compatibility build, and in-place device installation
  completed; the uploaded App Store build 308 does not contain this follow-up.
- Owner: `LyricsService.swift` owns the current-track provider request and bounded duration fallback; `LyricsStore`
  continues to own cancellation and in-memory result caching.
- Goal: preserve the exact-duration lookup while allowing a configured LRCLIB-compatible provider to return lyrics
  when its stored duration differs from the track metadata by up to five seconds.
- Invariants: title, artist, album, provider configuration, authorization, response parsing, cancellation, and cache
  behavior remain unchanged; nearby retries are attempted only after a response contains no usable lyrics and never
  run concurrently.
- Behavior oracle: the known `Kolm` / `Yugen` / `Mycelia` record is found when the app track duration is 529 seconds
  even though LRCLIB's exact `/api/get` request currently returns 404 and a nearby duration returns the record.
- Automated acceptance: source-contract regression checks, Swift parsing, `git diff --check`, ProjectStateCheck, and
  the configured simulator/generic-device preflight passed. A signed legacy-bundle compatibility build 2.1/build 309
  passed code-signature verification and was installed in place on SaiyanDenawa without uninstalling or launching.
  Manual acceptance remains: play a previously failing Kolm track and verify synced lyrics appear without changing the
  provider profile.
- Rollback: revert the duration-candidate helper and request loop in `LyricsService.swift`; no persisted settings or
  provider profiles require migration.

### R-MEIKYO-FULL-RELEASE-1.0 — Complete processing and submit the full release

- Status: version 1.0/build 308 was exported, signed, and uploaded successfully to App Store Connect on 2026-08-09;
  Apple reports the package is processing. No physical-device installation or launch was performed.
- Evidence: Settings source-contract checks passed; strict simulator/generic-device preflight passed;
  `/Users/brian/Downloads/MeiKyo-1.0-build-308-AppStore.xcarchive` reports the MeiKyo bundle, version 1.0/build 308,
  `CFBundlePackageType = APPL`, and passed deep strict code-signature verification; Xcode reported `Upload succeeded`.
  The first archive attempt hit the existing generated-projectM path-length limit and succeeded after using a short
  explicit DerivedData path.
- Next: wait for processing, confirm 1.0/build 308 is selectable, resolve export-compliance questions, complete the
  required App Store metadata, screenshots, privacy answers, and review information, then submit the release.

## Active baseline

### R-MEIKYO-BRAND-AND-BUNDLE — Rebrand the public app while retaining Project Resonance

- Status: source implementation, regression validation, strict preflight, and unsigned source archive completed.
  Public app identity is MeiKyo 鳴響, bundle `com.briangarcia.meikyo`, version 1.0/build 308.
- Owner: `Info.plist` and Xcode build settings own the product identity; SwiftUI/App Intents own visible wording;
  Project Resonance source names, compatibility keys, storage filenames, protocol paths, and historical documents remain
  stable intentionally.
- Invariant: the new bundle is a distinct app identity. Do not claim that a MeiKyo install upgrades the old
  `com.briangarcia.Resonance.saiyandenwa` test app in place. Existing persistent Files-folder content is not deleted,
  but credentials and app-container state may need to be configured again.
- Acceptance: compiled bundle reports `com.briangarcia.meikyo`, product/display name shows MeiKyo 鳴響, visible app
  strings and App Intents use MeiKyo, the GitHub project URL and technical Resonance protocol identifiers remain valid,
  and source/build validation passes.
- Evidence: `git diff --check`, source-contract regression checks, strict simulator/generic-device preflight, signed
  archives, and App Store Connect upload passed. The final archive reports `com.briangarcia.meikyo`, `MeiKyo`,
  `MeiKyo 鳴響`, version 2.1/build 307, `CFBundlePackageType = APPL`, an empty telemetry token, and no
  collected-performance-data declaration. App Store Connect accepted the corrected package and is processing it.
- Rollback: restore the prior bundle/product/display identity and build number if the public release must continue from
  the existing installed Resonance test app.

### R-APP-PRIVACY-CONSENT-AND-RELEASE-BUILD — Require first-use privacy consent and separate telemetry testing

- Status: implementation, source validation, build/archive validation, and in-place telemetry-test installation
  completed. Build 305 is installed on SaiyanDenawa; build 306 is the saved no-telemetry public-preparation archive.
- Owner: `AppSettings.swift` owns the persisted consent and About expansion state; `RootView.swift` owns the
  non-dismissible first-launch presentation; `SettingsView.swift` owns About and the internal-build telemetry
  disclosure; `VisualizerTelemetryService.swift` owns the compile-time telemetry capability boundary.
- Invariants: the user must check the privacy-policy acknowledgment before the app begins its active refresh work;
  the consent remains available in Settings through the About section; public builds compile without telemetry and
  cannot submit events merely because a persisted toggle exists; internal telemetry builds require the private build
  configuration and bearer token.
- Acceptance: fresh launch shows the policy sheet with a disabled Continue button until the checkbox is selected;
  the full policy opens; accepting dismisses it and allows refresh; later launches do not repeat it; Settings → About
  remains at the bottom and opens the same HTTPS policy; the internal telemetry build exposes its opt-in control while
  the App Store build does not; both builds pass static and signed validation.
- Evidence: `git diff --check`, source-contract regression checks, Swift 6 simulator/generic-device preflight, signed
  Release archives, and deep strict code-signature verification passed. Build 305 was installed in place and verified
  on the phone as version 2.1/build 305. The public build 306 archive contains no telemetry compilation condition,
  no bearer token, and the public no-collected-performance-data privacy manifest. The known AppIntents SSU archive
  message and vendored hlslparser warnings were non-blocking.
- Rollback: remove the consent sheet, About category, metadata constants, and compile-time telemetry guard together;
  restore the previous settings presentation and token-gated runtime-only telemetry behavior.

Exact continuation point: wait for App Store Connect to finish processing build 307, select it for TestFlight, and
complete the metadata/review checklist. Install MeiKyo as a new app identity only when explicitly requested, then
manually verify MeiKyo branding, first-use consent, About, local Files-folder setup, QR configuration, playback,
downloads, lyrics, artwork, visualizer safety, and visualizer exit. Do not uninstall the old Resonance test app during
current-build testing.

### R-PERSISTENT-LIBRARY-FOLDER — Keep the local music tree outside the app container

- Status: coordinated-access implementation, build-304 URL-scope fix, strict preflight, signed Release/build-304
  validation, deep code-signature verification, and in-place installation completed. The physical phone is on build
  304; user-run external-provider/reinstall acceptance remains.
- Owner: `LibraryStore.swift` owns the active root, migration copy, scan scope, and external-folder access;
  `PersistentMusicFolderBookmarkStore.swift` owns the opaque Keychain bookmark; `SettingsView.swift` owns the picker
  and user-facing warning. `RemoteDownloadService.swift` continues to target `LibraryStore.sharedMusicFolderURL`.
- Invariant: choosing a Files folder never deletes or overwrites existing library files; the current folder tree is
  copied into the selected root, and all subsequent local-library operations use that root. The legacy Finder folder
  remains visibly identified as app-container storage that iOS removes with the app.
- Acceptance: choose an `On My iPhone` Files folder, confirm existing nested music folders are copied, scan and play
  from the selected root, download a track, edit metadata/artwork, test Remove from Library versus Delete from iPhone,
  delete/reinstall Resonance, reconnect the folder if prompted, and confirm the complete folder tree and audio remain.
  Also test iCloud Drive as a separate availability case; do not automatically delete the app during routine build
  validation.
- Rollback: restore `LibraryStore.sharedMusicFolderURL` to the app-container `Resonance Music` path and remove the
  storage section/bookmark service; no migrated external files are modified by rollback.

### R-LYRICS-PROVIDER-QR — Populate the complete lyrics provider profile from QR

- Status: source implementation and signed Release validation completed; build 301 is not installed; physical runtime
  acceptance remains user-run.
- Owner: `SettingsView.swift` owns the scanner, versioned JSON schema, HTTPS validation, field mapping, and error UI;
  `AppSettings.swift` and `LyricsService.swift` remain the storage/request owners.
- Invariant: a scan can only apply a recognized HTTPS `resonance.lyrics.provider` version-1 profile; provider tokens use
  the existing Keychain-backed setting and are never logged; no playback, visualizer, or remote-server behavior changes.
- Acceptance: Settings → Visualizer → Lyrics Provider shows the QR button even when the provider is disabled; scanning
  the LRCLIB profile fills every field, enables the provider, and reports a ready configuration. Invalid types, versions,
  HTTP endpoints, enum values, response paths, or authorization fields are rejected without applying partial settings.
- Validation: focused source assertions pass through the existing unrelated `preservingArtworkOverride` assertion;
  `git diff --check`, plist validation, strict simulator and generic-device preflight, signed arm64 Release build 2.1/
  build 301, and deep strict code-signature verification passed. No physical installation was requested.
- Rollback: remove the lyrics QR state, scanner sheet, profile parser, regression assertions, and documentation entry;
  manual provider configuration remains unchanged.

### R-VISUALIZER-EXIT-CRASH — Prevent FPS state mutation during fullscreen teardown

- Status: source fix, signed validation, and build-300 installation completed; physical runtime acceptance remains
  user-run.
- Evidence: Swift `SIGABRT` exclusivity failure on the main thread in the FPS callback during
  `UIViewRepresentable.dismantleUIView`, after `Coordinator.stop()` calls `resetFPSCounter(notify: true)`.
- Invariant: exiting fullscreen must not mutate SwiftUI `@State` from native-view dismantling; renderer, audio,
  lyrics, safety gate, FPS display while active, and telemetry behavior must remain unchanged.
- Acceptance: repeatedly exit fullscreen with the FPS counter both enabled and disabled, confirm no crash, verify the
  native stop/destroy diagnostics remain ordered, and confirm the counter still updates once per second while active.
- Validation: focused source assertions pass through the existing unrelated `preservingArtworkOverride` assertion;
  `git diff --check`, plist validation, strict simulator and generic-device preflight, signed arm64 Release build 2.1/
  build 300, deep strict code-signature verification, and in-place installation passed. The app was not launched.
- Rollback: revert only the teardown callback/lifecycle guard if the active counter or renderer lifecycle regresses.

### R-VISUALIZER-FPS-COUNTER — Optional once-per-second fullscreen FPS readout

- Status: source implementation and token-provisioned build 299 validation/install are complete; physical runtime
  acceptance remains user-run.
- Owner: `ProjectMFullscreenView.swift` owns the renderer frame window and borderless overlay; `AppSettings.swift`
  owns the persisted opt-in; `SettingsView.swift` owns the toggle and explanation.
- Invariant: the setting defaults off. When enabled, only one rounded FPS number is published once per second; no
  per-frame SwiftUI update, frame, response-time metric, or hit-test surface is added. Disabling it removes the number.
- Acceptance: Settings → Visualizer shows **Show FPS counter**; fullscreen ProjectM displays only a plain number in the
  upper-right corner after the first one-second window, updates once per second, disappears when disabled, and does not
  change controls, transitions, banishment, lyrics, audio, or rendering workload.
- Rollback: remove the persisted setting, toggle/copy, coordinator FPS window, and overlay together.

### R-VISUALIZER-SAFETY-GATE — First-use photosensitivity acknowledgment

- Status: source implementation and token-provisioned build 299 validation/install are complete; physical runtime
  acceptance remains user-run.
- Owner: `PlayerViews.swift` owns the first-use gate, checkbox, persisted acknowledgment, and Continue/Cancel behavior.
- Invariant: fullscreen ProjectM cannot start until the user checks the acknowledgment and taps Continue. Cancel keeps
  the visualizer closed; the acknowledgment persists after Continue; no medical diagnosis or user health data is stored.
- Acceptance: the first artwork tap shows the warning and unchecked square, Continue is disabled until checked, Cancel
  dismisses without opening ProjectM, Continue opens ProjectM, and later artwork taps skip the warning.
- Rollback: remove the safety state, notice view, and gate while leaving the visualizer controls unchanged.

### R-VISUALIZER-ANONYMOUS-TELEMETRY — Opt-in low-framerate banishment reports

- Status: source implementation and token-provisioned build 299 validation/install are complete; live submission still
  requires the user opt-in and an automatic low-FPS banishment.
- Owner: `VisualizerTelemetryService.swift` owns the bounded HTTPS submission queue and payload contract;
  `AppSettings.swift` owns the persisted opt-in; `SettingsView.swift` owns disclosure and presentation;
  `ProjectMFullscreenView.swift` emits one event after an automatic low-framerate banishment.
- Endpoint contract: the app posts one JSON event at a time to
  `https://music.koolkidz.us/resonance/telemetry/events`. Caddy strips the prefix and the API accepts `POST /events`
  only with `Authorization: Bearer <private build token>`, `Content-Type: application/json`, and the exact fields
  `eventId`, `presetId`, `visualization`, `banishmentReason`, `fps`, `frameGapMilliseconds`, `appBuild`, `osMajor`,
  and `occurredAt`; it returns 202 after persistence. The token is supplied with the private
  `VISUALIZER_TELEMETRY_BEARER_TOKEN` build setting and is never committed, logged, or shown in Settings.
- Privacy invariant: the toggle defaults off. The app sends only a stable event ID, bundled preset ID, ProjectM label,
  low-framerate reason and measurements, app build, iOS major version, and event time; it sends no track names, lyrics,
  credentials, configured server URLs, account/device identifiers, or audio. The app does not log the telemetry request
  or response body. The service keeps a bounded in-memory queue and submits off the renderer/main display path. The
  server agent reports that it stores no IP address, forwarded headers, account ID, track data, lyrics, URLs, or
  credentials.
- Acceptance: with the toggle off, no telemetry request is created; with it on, one automatic low-framerate event is
  submitted without changing banishment, preset selection, frame timing, or controls. Failed requests do
  not block playback or rendering. Settings clearly identifies the destination and contents of the opt-in.
- Validation: focused source assertions pass through the existing unrelated `preservingArtworkOverride` regression
  assertion; Swift 6 parsing, `git diff --check`, ProjectStateCheck, plist validation, strict simulator and
  generic-device preflight, signed arm64 Release build 2.1/build 298, PrivacyInfo inspection, bundle identity, and
  deep strict code-signature verification passed for build 298. Xcode emitted only the known vendored hlslparser
  warnings and non-blocking AppIntents SSU archive warning. Build 299 was built with the user-supplied bearer token only
  in the private build environment; the token is not stored in source, logs, or documentation. Build 299 was installed
  in place on SaiyanDenawa and the app was not launched. Live POST acceptance remains user-run.
- Rollback: remove the service, setting, Settings disclosure, ProjectM enqueue call, project registration, and
  documentation entry together; local diagnostics and existing manual/automatic banishment behavior remain intact.

- Build target: 2.1/build 299. Build 299 is installed in place on the physical phone and was not launched by Codex.

### R-BYO-LYRICS-VISUALIZER-SETTINGS — Remove the built-in lyrics provider and expose visualizer controls

- Status: source implementation and signed Release validation completed; build 294 installed in place on SaiyanDenwa;
  physical runtime acceptance remains pending.
- Owners: `AppSettings.swift` owns persisted visualizer and user-configured lyrics-provider settings; `LyricsService.swift`
  owns the generic HTTPS GET/LRC-or-JSON provider boundary; `ProjectMFullscreenView.swift` consumes the visualizer
  settings; `SettingsView.swift` owns the Visualizer section and Prototype Status presentation.
- User-visible goal: ship no bundled/default lyrics service, let users configure a documented HTTPS lyrics endpoint with
  request/auth/response mappings, place Visualizer between Finder File Sharing and Reported Errors, and document the
  current ProjectM/MilkDrop feature set in Prototype Status.
- Invariants: no lyrics request occurs while the provider is disabled or incomplete; provider tokens remain in the
  Keychain and never enter diagnostics; only HTTPS endpoints are accepted; renderer/audio/playlist/download behavior and
  existing visualizer persistence remain unchanged; Settings remains presentation-only.
- Acceptance: a fresh install has no active lyrics provider; a configured provider can receive title/artist/album/duration,
  parse plain or synchronized LRC/JSON responses, and use no/bearer/custom-header/query-token authentication; the new
  Visualizer section appears exactly between Finder File Sharing and Reported Errors; Prototype Status lists the staged
  full catalog, one-at-a-time loading, lyrics, favorites, banish/manual and low-FPS auto-banish, and diagnostics features.
- Validation: focused source assertions, Swift 6 parsing, `git diff --check`, ProjectStateCheck, strict simulator and
  generic-device preflight, signed arm64 Release build 2.1/build 294, bundle inspection, active-endpoint inspection,
  and deep strict code-signature verification passed. The full regression script still stops at its unrelated
  existing `preservingArtworkOverride` assertion. Build 294 installed in place on SaiyanDenwa; the app was not
  launched.
- Named source oracle: `LyricsService.fetch(for:configuration:)` performs no work for a missing configuration and never
  contains a built-in LRCLIB endpoint. Manual validation remains required for a user-supplied provider and Settings order.
- Rollback: revert the provider abstraction, AppSettings fields, Settings section, ProjectM bindings, build increment, and
  documentation entry as one change; existing visualizer renderer code remains untouched.

### R-MUSICBRAINZ-FIRST-USE-NOTICE — Disclose artwork-provider terms before manual search

- Status: source implementation and signed Release validation completed; physical installation remains explicitly
  unrequested.
- Owners: `AppSettings.swift` owns the persisted acknowledgment; `OnlineArtworkSearchView.swift` owns the first-use
  alert and manual-search gate; `ArtworkSearchService.swift` remains the provider/request owner.
- Invariant: no MusicBrainz or Cover Art Archive request starts from the manual artwork picker before the user sees and
  dismisses the notice; after one OK acknowledgment, existing search, thumbnail fetch, apply, and save behavior is
  unchanged. Automatic remote artwork fallback remains non-interactive and unchanged.
- Acceptance: first manual Online Artwork Search shows one OK-only notice explaining MusicBrainz metadata, Cover Art
  Archive images, meaningful User-Agent, one-request-per-second limit, core/supplementary licenses, commercial-use
  caveat, network disclosure, and user responsibility for artwork rights; subsequent searches skip it.
- Validation: focused source assertions, Swift parsing, `git diff --check`, strict simulator/generic-device preflight,
  signed Release build 2.1/293, embedded-string inspection, and deep strict code-signature verification passed. The
  full regression script still stops at its unrelated existing `preservingArtworkOverride` assertion at line 221.
  No physical installation was requested.
- Rollback: remove the acknowledgment setting, notice, and manual-search gate; restore build 292.

### R-STREAMING-PRIVATE-USE-WARNING — Disclose intended private, non-commercial streaming use

- Status: source implementation and signed Release validation completed; physical installation remains explicitly
  unrequested.
- Owner: `Resonance/Views/SettingsView.swift`; the warning is presentation-only and does not alter remote-server,
  playback, download, credential, or catalog behavior.
- Invariant: Streaming remains available for the existing HTTPS Manifest and Subsonic/Navidrome configurations;
  users retain responsibility for rights and lawful use of their server and its content.
- Acceptance: Settings → Streaming Library visibly states private, non-commercial intended use; lawful acquisition and
  entitlement to access/play/stream; user responsibility for licenses and permissions; and prohibition on unauthorized,
  infringing, public, or commercial use.
- Validation: focused source assertions, Swift parsing, `git diff --check`, strict simulator/generic-device preflight,
  signed Release build 2.1/292, embedded-string inspection, and deep strict code-signature verification passed. The
  full regression script still stops at its unrelated existing `preservingArtworkOverride` assertion at line 220.
  No physical installation was requested.
- Rollback: remove the warning block and restore build 291 if legal review rejects the proposed copy.

### R-APP-STORE-HTTPS-ONLY — Require encrypted remote-server connections

- Status: source implementation and signed Release validation completed; user-reported physical HTTPS acceptance passed.
- Owners: `RemoteURLSupport.swift`, `RemoteLibraryStore.swift`, `RemoteDownloadService.swift`, `SettingsView.swift`,
  `Track.swift`, `PlayerController.swift`, and `Resonance/Info.plist`.
- Invariant: local files, Finder sharing, audio playback, lyrics providers, artwork providers, and server credentials
  remain unchanged; only configured remote-server transport is restricted to HTTPS.
- Behavior: bare hostnames use HTTPS; typed or QR-provided `http://` addresses are rejected; manifest stream/artwork,
  Subsonic API/stream/artwork, playback, cached manifest, and download URLs cannot use HTTP.
- Acceptance: `music.koolkidz.us` connects over HTTPS; an explicit `http://` address produces an actionable error;
  malformed/non-HTTPS server URLs fail before network access; cached insecure manifest links are discarded or sanitized.
- Validation: focused HTTPS contract passed; `git diff --check`, strict simulator/generic-device preflight, signed
  Release build 2.1/291, compiled ATS inspection, and deep code-signature verification passed. The phone remains on
  an unverified installed build; the user reports that `http://` is rejected and `music.koolkidz.us` works over HTTPS.
- Rollback: restore the ATS exceptions and the prior HTTP-capable URL construction only if HTTPS-only deployment is
  rejected for a documented local-server requirement.

### R-PROJECTM-LYRICS-LAST-WORD — Preserve the complete rasterized lyric line

- Status: source fix and validation completed; physical-device acceptance remains user-run.
- Owner: `Resonance/ThirdParty/ProjectM/vendor/projectm/libprojectM-4.1.7/src/libprojectM/Renderer/MilkdropText.cpp`
  owns the native lyric mesh and vertical texture coverage; `ResonanceProjectMBridge.mm` owns rasterization.
- Invariant: lyric text returned by the existing LRCLIB parser and the existing fade/feedback animation remain
  unchanged; only the native mesh's visible texture region may change.
- Baseline oracle: the supplied phone screenshots show “Liar, lawyer; mirror / show me, what's the” and
  “Kangaroo done hung / the guilty with the” while the final words are present in the lyric line but outside the
  mesh's sampled vertical range. The baseline source uses `VerticalClip = 0.75f`.
- Acceptance: the full rasterized lyric texture is sampled, including a third wrapped line when required; the two
  supplied examples display `difference.` and `innocent`; no lyric-service, timing, playback, or ProjectM preset
  behavior changes.
- Validation: focused lyric-render contract passed; equivalent before/after workload manifests matched; `git diff
  --check`, strict simulator/generic-device preflight, and signed Release compilation passed. The full regression script
  still stops at its unrelated pre-existing `preservingArtworkOverride` assertion at embedded Python line 219.
- Rollback: restore `VerticalClip` to `0.75f` and its prior comment without changing lyric parsing or rasterization.

### R-ARTWORK-LYRICS-PROVIDER-TERMS — Remove iTunes and document provider compliance

- Status: completed in source and documentation; physical-device artwork/lyrics acceptance remains user-run; playback,
  lyrics parsing, download behavior, and local artwork overrides are
  unchanged.
- Owners: `ArtworkSearchService.swift` for provider requests and ranking; `SettingsView.swift` and release documents
  for provider disclosure; `LyricsService.swift` requires a compliant LRCLIB User-Agent and rate-limit behavior.
- Invariants: MusicBrainz/Cover Art Archive remains the only online artwork-search path; no provider credentials or
  copyrighted media are bundled; local/server artwork paths remain available; all requests remain cancellable.
- Acceptance: no active iTunes endpoint, provider label, model, or positive provider assertion remains; negative
  regression guards may mention the retired provider; MusicBrainz uses a meaningful User-Agent and no more than one API
  call per second; LRCLIB identifies Resonance and honors 429/Retry-After; provider terms and commercial-use status are
  recorded in the handoff.
- Validation: provider-specific regression assertions passed before the pre-existing unrelated
  `preservingArtworkOverride` assertion stopped `Tools/RegressionChecks.sh`; `git diff --check`, project-state checks,
  privacy-manifest lint, and the simulator Debug build passed. No physical-device install or launch was requested.
- Rollback: restore the iTunes provider implementation and provider disclosure text without changing artwork storage
  or local/server artwork behavior.

### R-APP-STORE-READINESS-DOCUMENTATION — Prepare privacy and review materials

- Status: completed for the documentation/manifest scope; no ATS or storage-policy behavior change in this pass.
- Owners: `Resonance/PrivacyInfo.xcprivacy` for required-reason API declarations; `Docs/PRIVACY-POLICY.md` for the
  public policy draft; `Docs/APP-PRIVACY-QUESTIONNAIRE.md` for App Store Connect answers; and
  `Docs/APP-REVIEW-SERVER-SETUP.md` for the review backend procedure.
- Invariants: local music remains in the app container, credentials remain in the Keychain, no credentials or
  authenticated URLs enter source or documentation, and the current ProjectM/audio behavior is untouched.
- Acceptance: `PrivacyInfo.xcprivacy` passed `plutil -lint`, is registered in the app Resources phase, and was found
  in the built simulator app. The three release documents contain no credentials or authenticated URLs; the project
  parsed and built successfully. Provider-retention, provider terms, and content-rights decisions remain explicitly
  marked where evidence is still required.
- Validation: simulator Debug build succeeded at `/tmp/resonance-privacy-manifest-build`; the build emitted the
  existing empty supported-platforms destination warning and vendored hlslparser format/deprecation warnings. No
  device install or launch was performed.
- Rollback: remove the new manifest resource and documentation-only files; no user data migration is involved.

### R-PROJECTM-BANISH-TELEMETRY — Recover manual versus low-FPS removals

- Status: planned; no behavior change in build 290.
- Current evidence: manual removal emits `projectm.preset.banished`; automatic removal emits
  `projectm.preset.auto_banished` with measured FPS and duration, but both currently persist in the same banished
  set and diagnostics identify the preset only with process-randomized `hashValue` output.
- Required design: add a stable bundled preset identifier plus `reason=manual|low_fps`, FPS/duration when applicable,
  and a privacy-safe timestamp/event record so later logs can identify candidates for optimization without storing
  credentials, URLs, private media, or authenticated paths.
- Acceptance: collect a substantial automatic-rotation sample, recover the stable preset IDs and low-FPS metrics from
  the diagnostic log, and verify manually banished entries remain distinguishable.

### R-PROJECTM-LYRICS-HORIZONTAL-FIT — Keep long synced lyric lines on-screen

- Status: source implemented; build 290 strictly compiled and signed; physical runtime acceptance pending.
- Owner: `ResonanceProjectMBridge.mm` lyric rasterizer and vendored `MilkdropText.cpp` mesh.
- Failure evidence: build 289 rasterized lyrics into a 1024×256 canvas and used an uncapped MilkDrop title-entry
  scale. The user reported final words disappearing from many verses.
- Lever: use a 1536px lyric canvas, a bounded `0.68` native display band, and a `1.0` maximum entry scale. Lyric
  timing, text identity, feedback burn, preset rotation, audio, and catalog behavior remain unchanged.
- Automated acceptance: ProjectM source contracts passed, strict preflight passed, signed Release build 2.1/290
  passed, and deep signature verification passed. Physical acceptance remains user-run.
- Manual oracle: with a long synced lyric track, verify the first second of at least ten lyric lines, especially the
  rightmost word; then reveal/hide controls and change presets while lyrics remain enabled.
- Rollback: revert the focused lyric-layout patch and rebuild the retained build-289 artifact.

### R-PROJECTM-FULL-CATALOG-STAGED-ROTATION — Cycle the complete archive without live catalog pressure

- Status: implemented, strictly compiled, signed, installed in place as build 289; physical runtime acceptance pending.
- Owner: `ProjectMPresetCatalogStore` and `ProjectMFullscreenView` active-preset boundary.
- Failure evidence: the first build-289 implementation kept all 9,795 archive entries in fullscreen state; the user
  reported the old lock returned, and its device log contains repeated 100–190 ms gaps around transitions and controls.
- Lever: the actor owns the complete index; fullscreen state retains only the focused startup list and one active
  archive item. Timer/swipe advances select one catalog entry at a time, with archive hard cuts and no full-array view
  invalidation.
- Preserved invariants: focused startup IDs/order, renderer/audio/lyrics/download paths, favorites, banishment,
  persistence, bundled resources, and Browse search. Automatic rotation now includes all 9,795 bundled presets.
- Presentation: native lyric mesh width is half-size (`0.44`); browser names remain compact and multi-line.
- Automated acceptance: Swift parse, strict preflight, signed Release build, deep signature verification, in-place
  install, and `devicectl` version check for `2.1/289` passed. The full regression script remains blocked by its
  unrelated `preservingArtworkOverride` assertion.
- Manual oracle: leave auto-cycle running until an archive preset appears, then reveal/hide controls, Favorite, swipe,
  verify lyric size, open Browse/search, and confirm no lock or sustained stalls. Pull fresh diagnostics afterward.
- Rollback: restore the focused-only build-288 source if full-catalog rotation fails the named workload.

### R-PROJECTM-MATCH-STANDALONE-FOCUSED-CATALOG — Match ProjectMD's smooth live workload

- Status: implemented, strictly validated, signed, and installed as build 288; physical runtime acceptance pending.
- Owner: `ProjectMFullscreenView.loadPresets` live ProjectM catalog boundary.
- Evidence: fresh build-287 SaiyanDenawa diagnostics contain Cream of the Crop preset paths during normal rotation and
  record 84 `projectm.frame.stall` events with 183.4 ms p50 and 445.4 ms p95 gaps. Standalone ProjectMD build 42 is
  user-confirmed flawless after its live catalog was narrowed to the ten focused fixtures.
- Lever: return the focused ten-entry fixture list from Resonance's detached preset loader and stop enumerating the
  9,795 additional Cream of the Crop files for ordinary fullscreen rotation.
- Preserved invariants: focused preset IDs/order, rendering, transitions, lyrics, controls, favorites, banishment,
  shuffle behavior over the available set, playback, downloads, persistence, and bundled resources.
- Named workload: `evidence/projectm-focused-catalog-round-08`, five warm physical repetitions with downloads stopped,
  music paused, fullscreen controls and five preset transitions.
- Automated acceptance: focused source contracts, Swift 6 strict simulator/generic-device preflight, `git diff --check`,
  signed Release build, deep signature verification, in-place device installation, and `devicectl` verification of
  Resonance `2.1/288` alongside ProjectMD `0.2.0/42`.
- Manual oracle: the active list remains the focused ten, controls reveal/hide immediately, and five transitions stay
  fluid with no new 100 ms frame stalls. Retrieve a fresh credential-free diagnostics log after the run.
- Rollback: revert the single `return focusedPresets` catalog-scope change in `ProjectMFullscreenView.swift`.

### R-PROJECTM-BOUND-MAIN-THREAD-RENDER — Bound synchronous ProjectM work during interaction

- Status: implemented, signed, and installed as build 287; physical validation pending.
- Owner: `ProjectMFullscreenGLView.Coordinator` render budget and preset lifecycle.
- Evidence: build-286 diagnostics disproved the stale-FBO theory: the post-test log had no new GL error or incomplete
  framebuffer events and the user reported no behavior change. The same log measured 23–26 ms frames at 0.75 scale;
  earlier pathological presets blocked the main run loop for 183–400 ms. The renderer is synchronous on the main
  `CADisplayLink`, so SwiftUI controls and transitions cannot run during those calls.
- Lever: use a fixed 0.5 drawable scale and keep the existing GLKView/bridge alive when auto-banishing a slow preset,
  instead of tearing down and recreating the renderer during interaction.
- Preserved invariants: audio playback, PCM handoff, lyrics content/timing, preset catalog and selection, downloads,
  favorites, app data, and in-place installation behavior.
- Automated result: strict Swift 6 simulator and generic-device preflight, signed arm64 Release compilation, deep
  strict signature verification, in-place installation, and device version verification passed. The full regression
  script still stops at its unrelated existing Streaming alphabet assertion.
- Manual oracle: with downloads stopped and music paused, reveal/hide controls repeatedly, tap Favorite, switch presets,
  use Banish, and dismiss/reopen fullscreen. Compare control latency, visualization continuity, and fresh diagnostics
  against build 286.
- Rollback: restore the 0.75 drawable scale and the prior auto-banish renderer-generation toggle.

### R-PROJECTM-BOUND-PCM-VISUALIZATION-WINDOW — Match ProjectMD's bounded audio feed

- Status: implemented, signed, and installed as build 286; physical validation pending.
- Owner: `ResonanceProjectMBridge.mm` PCM staging boundary.
- Evidence: the build-286 no-download reproduction froze immediately after controls appeared; prior logs also showed
  high heat and 2–5 FPS after ProjectM integration. Resonance drained all pending PCM scalars per render, whereas
  ProjectMD submits a fixed 480-frame window.
- Lever: before `projectm_pcm_add_float`, discard stale backlog and cap each visualization submission at 480 frames,
  matching ProjectMD. Playback continues through the existing audio graph and only visualization history is dropped.
- Preserved invariants: audio playback, channel order, preset selection, lyrics, renderer lifecycle, download transfer,
  queue state, and the current ProjectM display surface.
- Manual oracle: with downloads stopped, run ProjectM for five minutes, reveal/hide controls repeatedly, switch presets,
  and dismiss/reopen fullscreen. Confirm no heat spike, no interaction lock, continuous visualization, and uninterrupted
  audio. Retrieve diagnostics and compare frame windows and PCM submitted/consumed counts.
- Rollback: restore the prior full-backlog `Drain` behavior and renderer scratch capacity.

### R-PROJECTM-SUSPEND-HIGH-FREQUENCY-LYRICS-OBSERVATION — Keep no-download fullscreen controls responsive

- Status: implemented in source; strict simulator and generic-device preflight passed; physical runtime pending.
- Owner: `ProjectMLyricsFeedHost` in `ProjectMFullscreenView.swift`.
- Evidence: the latest no-download device session recorded 120-frame ProjectM windows with approximately 6–18 ms
  render times and no sustained frame gaps while presets and controls changed. Resonance uniquely observed the
  120 ms `PlaybackProgress` publisher from a zero-size SwiftUI host inside the fullscreen hierarchy.
- Lever: replace that high-frequency observation with 250 ms elapsed anchors from `PlayerController`; lyric progress
  remains smooth through `ProjectMLyricsFeed` interpolation, while control and preset state no longer reconciles at
  the playback timer cadence.
- Preserved invariants: playback state, audio graph, PCM handoff, ProjectM render path, preset transitions, lyrics
  content, download transfers, and queue behavior.
- Manual oracle: with downloads stopped, verify control reveal/hide, lyrics toggle, playback toggle, favorite/banish,
  preset switches, automatic cycling, and fullscreen dismissal remain responsive while visualization stays fluid.
- Rollback: restore the `PlaybackProgress` environment object and 120 ms publisher subscription in the lyrics host.

### R-PROJECTM-SUSPEND-DOWNLOAD-PROGRESS — Suspend presentation-only progress during fullscreen ProjectM

- Status: implementation in progress; motivated by the build-286 device reproduction.
- Owner: `RemoteDownloadService.swift` progress-delivery boundary.
- Goal: keep fullscreen ProjectM's main display path free of download progress UI publications while preserving
  transfer, completion, failure, queue, persistence, and cancellation behavior.
- Evidence: the latest Resonance log records 2–5 FPS behavior without a completed performance window; the earlier
  failed slice measured 10.29 ms average native render time but 394.8–481.6 ms display gaps. Standalone ProjectMD
  has no corresponding download-progress publisher. Build 286 still posts background progress to the main actor and
  updates `RemoteDownloadLiveProgress` while ProjectM is active.
- Smallest causal lever: suppress only foreground/background byte-progress notifications and live-progress updates
  while `ProjectMActivityCoordinator` reports fullscreen active. Track completion/failure callbacks remain enabled.
- Preserved invariants: network transfer bytes, throughput, completion/failure finalization, queue IDs/order/state,
  cancellation, resume, replacement behavior, persistence, library refresh, playback, and ProjectM renderer code.
- Behavior oracle: while a large download batch runs, fullscreen ProjectM should remain near its normal frame cadence;
  after dismissal, the download overlay resumes progress and all completed files remain indexed exactly once.
- Rollback: remove the three fullscreen-active progress guards and reinstall the prior build if required.

### R-PROJECTM-DOWNLOAD-PROGRESS-ISOLATION — Keep byte progress off the full queue publisher

- Status: implemented, strictly validated, signed, and installed as build 286; physical runtime acceptance pending.
- Owner: `RemoteDownloadManager` live byte-progress publication and `RemoteDownloadBanner` presentation.
- Evidence: the build-285 SaiyanDenawa log records 23 ProjectM display-link stalls in the latest reproduction with a
  403.8 ms median gap (394.8–481.6 ms) while ProjectM render and lyric-upload work remained only a few milliseconds.
  Background progress is correctly reduced to a 400 ms cadence, but every accepted event still changes several
  `@Published` scalars and rewrites the full `itemProgress` dictionary and `downloadQueue` array on the main actor.
- Lever: publish byte progress through one small active-transfer object; mutate and publish the full queue only when a
  track starts, completes, fails, is cancelled, or is requeued.
- Preserved invariants: network requests and bytes, one-file background concurrency, queue order and IDs, cancellation,
  resume, replacement choices, persisted queue semantics, completion finalization, metadata parsing, library refresh,
  playback, ProjectM rendering quality, and the 400 ms visible progress cadence.
- Manual oracle: with the same large local-LAN download batch active, open ProjectM for at least 20 seconds and confirm
  normal interaction and near-60 FPS behavior rather than a repeated 400 ms cadence. Expand the queue separately and
  confirm the active row and compact byte counter continue to advance; test cancel and requeue.
- Rollback: restore live progress to the manager's scalar/full-collection publishers, or reinstall build 285 in place
  without uninstalling.
- Automated result: focused contracts, Swift parsing, `git diff --check`, workload equivalence, strict simulator and
  generic-device preflight, signed arm64 Release compilation, deep strict signature verification, in-place installation,
  and device build verification passed. The full regression script reaches the unrelated Streaming alphabet assertion
  at line 196.

### R-BACKGROUND-DOWNLOAD-ENERGY — Coalesce background progress before main-actor publication

- Status: implemented, validated, signed, and installed as build 285; physical thermal acceptance remains user-run.
- Owner: `RemoteBackgroundDownloadSession` progress delivery in `RemoteDownloadService.swift`.
- Evidence: SaiyanDenawa has `experimentalBackgroundDownloads=true`. The background delegate handled every network
  callback by decoding its persisted record and publishing through NotificationCenter/main actor/SwiftUI, while the
  foreground path already used a 400 ms cadence.
- Lever: throttle background progress to one publication per 400 ms plus the final update, use the task description for
  track identity, and emit one privacy-safe callback/publication summary per completed or failed file.
- Preserved invariants: transfer speed, one-file background concurrency, cancellation, resume, duplicate behavior,
  queue ordering, completion finalization, metadata parsing, library indexing, playback, and ProjectM quality.
- Automated result: focused contracts, Swift parse, `git diff --check`, strict simulator/generic-device preflight,
  signed Release build, strict signature verification, in-place install, and device version verification passed. The
  full regression script reaches the unrelated existing Streaming alphabet assertion at line 196.
- Manual oracle: after cooldown, download several uncached tracks with background downloads enabled. Confirm normal
  speed and queue progress with materially less heat and responsive navigation. If stable, repeat while ProjectM is
  active and confirm progress/completion no longer causes a visualizer lock. Retrieve the diagnostics log and verify
  `download.background_progress.summary` has far fewer publications than callbacks.
- Rollback: restore per-callback `record(for:)` lookup and NotificationCenter publication, or reinstall build 284 in
  place without uninstalling.

### R-PROJECTM-PCM-ENERGY — Remove Resonance-only PCM allocation and lock contention

- Status: build 284 remains included, but physical thermal acceptance failed; build 285 addresses the independently
  confirmed download-side energy path.
- Owner: `ResonanceProjectMBridge.mm` at the audio-to-ProjectM staging boundary. `GaplessAudioEngine.swift`, the
  playback graph, and the ProjectM renderer remain unchanged.
- Goal: replace the Resonance-only mutex plus grow/swap/destroy `std::vector` handoff with the bounded, preallocated,
  single-producer/single-consumer PCM ring already proven by standalone ProjectMD.
- Preserved invariants: PCM is accepted only while the native fullscreen renderer exists; input channel count and
  sample order are unchanged; the existing ProjectM PCM submission API is unchanged; playback, explicit 5.1
  routing, meter calculation, preset selection, lyrics, 60 FPS target, drawable scale, and transition behavior remain
  unchanged.
- Named workload: `projectm-pcm-staging`; play one local stereo track, open the same light preset for five minutes,
  dismiss fullscreen for one minute, then repeat with one heavy preset after the phone cools.
- Behavior oracle: the visualization continues reacting to audio; playback remains uninterrupted; fullscreen teardown
  stops PCM acceptance; no samples are allocated, copied through a growable container, or protected by a mutex on the
  audio/render hot path.
- Automated acceptance: focused source contracts, `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator
  and generic-device preflight, signed Release compilation, strict signature verification, and in-place installation.
- Automated result: focused PCM contracts, equivalent workload manifests, `git diff --check`, strict simulator and
  generic-device preflight, signed Release compilation, strict signature verification, in-place installation, and
  device version verification passed. The full regression script reaches its unrelated existing Streaming alphabet
  assertion at line 196 after the new PCM checks pass.
- Manual acceptance: run build 284 on SaiyanDenawa for heat and battery drain under the named workload, then inspect
  privacy-safe PCM and renderer summaries. No standalone ProjectMD comparison is required. Physical thermal improvement
  is not inferred from compilation or installation.
- Rollback: restore the build-283 `gAudioMutex`/`gPendingPCM` implementation or reinstall build 283 in place without
  uninstalling.

### R-STREAMING-FLAC-LEFT-HAND — Repair Streaming FLAC alert cache activation and left-handed artist albums

- Status: implemented; automated validation, physical-device installation, simulator installation, and public build-268 publication passed; physical runtime acceptance remains user-run.
- Owners: `RemoteLibraryStore.swift` for cached remote format metadata; `StreamingLibraryView.swift` for remote browse layout.
- Goal: show the enabled gold FLAC border in Streaming even when the catalog was cached before file extensions were persisted, and keep Streaming artist album content clear of the left alphabet strip.
- Preserved invariants: cached browsing remains available, remote refresh remains explicit except for this one-time format migration, right-handed geometry is unchanged, and the alphabet strip remains in its existing hit region.
- Smallest causal levers: one conditional Subsonic cache-refresh predicate, the existing local-library left-handed padding values applied to the Streaming artist album grid, and a 32-point alphabet gesture column that does not overlap browse content.
- Manual oracle: enable Flac Alert and inspect Streaming album grids/lists and album detail; enable left-handed mode and confirm artist album artwork/cards begin to the right of the alphabet while right-handed mode is unchanged.
- Rollback: revert this queue entry and the focused `RemoteLibraryStore.swift` and `StreamingLibraryView.swift` changes.

- Runtime baseline: signed Beta v2.0/build 268 installed on Sarah's iPhone and Chase's iPhone; physical runtime acceptance remains user-run.
- Source baseline: GitHub-synchronized commit `baef8bc` on `agent/alpha-3.7.4-source`.
- Physical devices: installed but not launched by Codex; user runtime acceptance remains pending. Chase's installation uses the separate bundle `com.chaseatron.Resonance` because the original bundle is owned by another team.
- Full state record: `Docs/PROJECT-STATE.md`.

### R-ALPHABET-TOUCH-TRACE — Capture left-handed alphabet gesture delivery

- Status: diagnostic trace implemented, validated, and installed on `SaiyanDenawa`; user reproduction pending.
- Owner: `LibraryView.swift` `VerticalArtistIndex` gesture boundary.
- Scope: extend the existing Debugging Mode log with opt-in touch begin/end coordinates and layout geometry for local
  artists, Streaming artists, Streaming albums, and Streaming artist-album indexes; give left-handed Streaming indexes
  a 48-point edge hit strip while preserving the 32-point visible column and local Library behavior.
- Privacy boundary: no track names, URLs, credentials, file paths, or audio data are recorded.
- Evidence: commits `981e839`, `3be137f`, and `7da4ed2`; `Tools/RegressionChecks.sh`, `git diff --check`, signed Release compilation, strict
  code-signature verification, and in-place `devicectl` installation passed. The app was not launched by Codex.
- Manual oracle: enable Debugging Mode, enable Left-handed alphabet, reproduce touches directly on the visible letters
  and then just to their right in each affected Streaming surface, and copy `Documents/Resonance-Diagnostics.log`.
- Continuation: retrieve the log before disabling Debugging Mode; compare whether `alphabet.touch.begin/end` appear for
  the visible-letter touches and record their `x`, `width`, `hitWidth`, and `columnWidth` values.

### R-BETA-2.0-BUILD-268 — Publish the latest Beta 2.0 build

- Status: implemented, validated, installed in place, pushed, and published publicly.
- Scope: gold FLAC-only artwork borders across Streaming and local album presentations; Siri/App Intents for song,
  album, artist, and audiobook playback; remote FLAC cache migration; and left-handed Streaming layout correction.
- Source: `agent/alpha-3.7.4-source` at commit `baef8bc`.
- Release: https://github.com/thnikkaman/Resonance/releases/tag/Resonance-Beta-v2.0-build268
- Validation: regression checks, diff check, strict preflight, signed Release compilation, deep signature verification,
  Sarah/Chase in-place installations, and iPhone 17 Pro simulator installation passed.
- Manual oracle: enable Flac Alert in local and Streaming libraries, inspect grid/list/artist-detail/album-detail artwork,
  test Siri/App Intents, enable left-handed alphabet mode, and verify scrolling and album positioning.
- Physical devices were not launched by Codex; playback and full runtime acceptance remain user-run.

## Completed release work

### R-BETA-2.0 — Audiobook playback and bookmark history

- Status: implemented, validated, installed in place, committed, and published as a GitHub prerelease.
- Scope: mark local and personal Streaming albums as audiobooks; resume the newest saved position; expose audiobook-only
  speed controls; retain five pause/stop positions per audiobook album; save one position when an active audiobook exits
  the foreground; keep manual bookmarks separate; and scope the viewer to the active audiobook with album/book and track titles.
- Preserved invariants: normal-music controls, explicit 5.1 routing, existing library geometry, in-place app data, and
  manual bookmark storage.
- Validation: source parsing, `git diff --check`, signed Release compilation, strict signature verification, and device install.
- Manual oracle: mark multiple albums, pause/stop several tracks in each, verify five positions per album, reopen the app
  while an audiobook is playing, and confirm the active audiobook’s positions appear above manual Saved Positions.
- Rollback: reinstall the prior signed beta without uninstalling.
- Release: https://github.com/thnikkaman/Resonance/releases/tag/Resonance-Beta-v2.0; branch commit `088c291`.

### R-BETA-1.0.9 — Safe multi-disc album metadata editing

- Status: source corrected, signed, installed in place, committed, and published as a GitHub prerelease.
- Scope: keep the album-wide Disc Number for Every Track override blank by default so unrelated metadata saves preserve
  existing multi-disc assignments.
- Validation: `Tools/RegressionChecks.sh`, `git diff --check`, and strict simulator compilation passed.
- Release: https://github.com/thnikkaman/Resonance/releases/tag/Resonance-Beta-v1.0.9; device artifact `1.0.9/261`.
- Manual oracle: open a multi-disc album, confirm the field is blank, save an unrelated title change, and verify disc 1
  and disc 2 assignments remain intact; enter a value separately to verify intentional album-wide replacement.
- Rollback: revert the default-value correction and release identity bump.

### R-BETA-1.0.8 — Metadata editing and artwork-search polish

- Status: implemented, signed, installed in place, and published as a GitHub prerelease.
- Scope: stage artwork-search choices until metadata-editor Save; expose Artist and Album Artist in all metadata forms;
  place read-only album/artist information below artwork; add artwork-search keyboard dismissal.
- Source: `OnlineArtworkSearchView.swift`, `SmartLibraryViews.swift`, `LibraryStore.swift`, `AlbumDetailView.swift`;
  tag: `Resonance-Beta-v1.0.8`.
- Validation: `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator compilation, signed Release build,
  deep code-signature verification, and `devicectl` in-place install passed.
- Manual oracle: launch Beta v1.0.8, test artwork Save versus Cancel, edit both Artist fields in every form, verify
  read-only content follows artwork, and dismiss the artwork-search keyboard.
- Rollback: reinstall Beta v1.0.7/build 259 without uninstalling.

### R-TOOLBAR-ACTIONS — Preserve stacked Browse Files and Download actions

- Status: implemented and included in Beta v1.0.7.
- Owner: Library/Streaming toolbar presentation.
- Preserved invariants: centered hierarchy navigation, leading controls, existing importer/download actions, and no hit regions.
- Evidence: regression checks, strict preflight, signed Release build, and in-place device installation passed.
- Manual oracle: user taps Browse Files, Download, and centered navigation on the installed beta.
- Rollback: revert the toolbar portion of the prior source commit.

### R-SETTINGS-HEX-KEYBOARD — Keep keyboard activation on the hex fields

- Status: implemented and included in Beta v1.0.7.
- Owner: `SettingsView.swift` RGB hex editor.
- Causal lever: remove the slider’s `onBeginEditing` callback; retain the callback on `HexChannelTextField`.
- Preserved invariants: slider value mapping, RGB editing, appearance layout, and keyboard behavior for actual fields.
- Evidence: regression checks, strict preflight, signed Release build, code-signature verification, and device install passed.
- Manual oracle: slider touches never summon the keyboard; actual hex-field touches do.
- Rollback: revert the focused `HexChannelSlider` callback removal.

### R-BETA-1.0.7 — Publish the completed beta

- Status: installed and pushed; user runtime acceptance pending.
- Artifact: `com.example.ResonancePrototype`, version `1.0.7`, build `259`.
- Source: commit `6aa68ae`; GitHub tag `Resonance-Beta-v1.0.7` and prerelease are published.
- Release: https://github.com/thnikkaman/Resonance/releases/tag/Resonance-Beta-v1.0.7
- Pull request: not created because `agent/alpha-3.7.4-source` has no common history with the ZIP-history `main` branch.
- Validation: `Tools/RegressionChecks.sh`, `Tools/PreflightBuild.sh`, signed Release build, deep signature verification, and `devicectl` install/info passed.
- Rollback: reinstall the preceding signed build without uninstalling.

## Ongoing safeguards

- R-PERF: profile before any new performance change; require a named reproduced workload and before/after evidence.
- R-DEVICE: physical playback, explicit 5.1 routing, background suspension, thermal, and long-idle acceptance require a user-launched device test.
- R-VIEWPORT: title, toolbar, and mini-player fixes must preserve the accepted browse viewport geometry; do not change content padding, offsets, safe-area insets, or scroll clearance without explicit user instruction.

## Active feature work

### R-PROJECTM-NATIVE-LYRICS — Port MilkDrop song-title feedback into ProjectM

- Status: implemented, strictly built, signed, and installed in place in build 280; physical runtime acceptance pending.
  Build 279's custom SwiftUI dissolve is rejected.
- Goal: display the current timestamped LRCLIB line at the center using MilkDrop 2's original song-title mesh, then
  inject the completed line into the preset feedback buffer so the active visualization manipulates it on later frames.
- Owners: `LyricsService.swift` keeps LRCLIB/LRC data; `ProjectMFullscreenView.swift` forwards only the current lyric
  identity and timing; `ResonanceProjectMBridge.mm` rasterizes text at line changes; vendored ProjectM owns the OpenGL
  texture, original 16-by-8 mesh animation, and feedback injection stage.
- Cross-boundary transition: a lightweight main-actor lyric feed transfers current line/timing to the GL coordinator;
  a detached preparation task rasterizes only the changed line, and the current GL context uploads it and supplies
  progress without making SwiftUI draw text.
- Preserved invariants: audio routing and playback controls, preset catalog/order, shuffle/favorite/banish semantics,
  fullscreen rotation, app-private ProjectMD assets, renderer teardown while inactive, and existing LRCLIB lookup/cache.
- Named workload: `projectm-controls-lyrics-transitions`, one warmup and five repetitions of show controls, enable lyrics,
  hide controls, and change preset while audio plays.
- Behavior oracle: one centered current lyric line; no previous/next overlay; at the next timestamp the completed line is
  visible in the ProjectM feedback and is subsequently warped by the preset; audio and preset advance remain correct.
- Automated acceptance: Swift parse, focused native lyric/performance source contracts, strict simulator/device
  preflight, signed Release build, signature verification, and in-place install passed. A clean strict simulator build
  also passed with the generated ProjectM framework absent. The full regression script still reaches an unrelated,
  pre-existing stale Streaming alphabet assertion; no ProjectM contract failed.
- Manual acceptance: user runs the named workload on SaiyanDenawa and confirms the feedback behavior, no control/lyric
  hitch, smooth transitions, orientation, audio response, and acceptable temperature. Physical runtime is not inferred
  from build/install evidence.
- Rollback: restore build 279 sources or reinstall its signed artifact without uninstalling.

### R-PROJECTM-STALLS — Remove measured renderer contention without reducing preset behavior

- Status: build-280 implementation complete; evidence round 01 physical after-sample pending.
- Owner: ProjectM GL coordinator, native bridge, and vendored ProjectM integration only.
- Applied levers: ignore unchanged texture search paths; remove synchronous native-render GL state/pixel probes;
  stop transition-driven drawable-scale oscillation; move lyric glyph rasterization outside the GL display callback.
- Performance oracle: equivalent workload and preset sequence, fewer long frame intervals and render-target resizes,
  unchanged 60 FPS target, unchanged 0.75 drawable scale, and no black/slanted/partial transition regression.
- Rollback: revert each isolated lever independently.

### R-AUDIOBOOK-RESUME — Persist audiobook flags, resume positions, and speed controls

- Status: implemented, validated, and installed in place in Beta 2.0; physical runtime acceptance remains user-run.
- Goal: let users mark local and personal Streaming albums as audiobooks, resume the album from the most recent
  pause/stop position, retain the five most recent audiobook pause bookmarks per audiobook album, and expose playback
  speed only for the active audiobook. There is no global limit on the number of audiobook albums.
- Owners: `PlayerController.swift` and `GaplessAudioEngine.swift` own durable playback state and backend rate
  application; `AlbumDetailView.swift`, `LibraryView.swift`, and `StreamingLibraryView.swift` expose matching album
  context actions; `PlayerViews.swift` exposes the audiobook-only speed/history controls.
- Preserved invariants: explicit 5.1 routing, existing manual per-track bookmarks, normal-music controls and speed,
  local/remote album ordering, existing navigation geometry, and in-place app data.
- Smallest causal lever: one normalized album identity and one PlayerController resume API used by both local and
  remote album Play actions; no duplicate album-specific playback logic.
- Behavior oracle: mark an album, pause/stop in a later track, play the album’s main Play action, and return to that
  track/position after switching tracks and relaunching; recent history remains capped at five; explicit track taps
  still start that track normally; speed controls are absent for normal music.
- Automated acceptance: regression contracts, `git diff --check`, strict simulator/generic-device preflight, signed
  Release build, code-signature verification, and in-place `devicectl` install.
- Manual acceptance: user launches the installed build and tests local plus Streaming albums, pause/stop recovery,
  five-entry-per-album history across multiple audiobook albums, speed changes, normal music controls, and persistence
  after relaunch.
- Rollback: revert the focused audiobook commits without uninstalling the prior app, preserving existing UserDefaults
  and library data.
- Evidence: source build `2.0/267`; source parsing, `git diff --check`, signed Release,
  deep signature verification, and `devicectl` install/info all passed on 2026-07-31. The phone was not launched.

## Active interface-polish work

### R-ALBUM-DISC-NUMBER — Edit album disc number in one operation

- Status: implemented and simulator-compiled; the follow-up default-value correction is complete. Physical runtime acceptance remains pending.
- Owner: `SmartLibraryViews.swift` album editor and `LibraryStore.swift` album metadata save boundary.
- Goal: expose one editable Disc Number field and apply it to every track in the selected album.
- Preserved invariants: track titles, track numbers, Artist, Album Artist, artwork behavior, targeted refresh, and
  disc-first/track-second ordering in album and All Albums lists.
- Manual oracle: enter a disc number in an album editor, Save, and confirm every affected file has that disc number;
  Cancel must leave all files unchanged.
- Rollback: revert the album-save signature and editor field changes.
- Evidence: `Tools/RegressionChecks.sh`, `git diff --check`, and the strict simulator build passed.
- Follow-up correction: the field now always opens blank. It no longer copies the first track’s disc number, so saving an
  unrelated album title change cannot rewrite a multi-disc album as disc 1. A blank value continues to preserve each
  track’s existing disc number.

### R-MINI-PLAYER-TOP-POSITION — Align top-docked mini-player below module headers

- Status: implemented and installed in the simulator; active-track visual confirmation remains pending.
- Owner: shared layered mini-player overlay in `RootView.swift`.
- Goal: place the top-docked mini-player directly below the common navigation/header controls at the same vertical position on every module.
- Acceptance oracle: the top-docked player clears the module label and Browse/Download controls without covering content or changing bottom/side docking.
- Rollback: revert the shared top inset change.
- Evidence: shared layered overlay inset changed from 176 to 100, then corrected to 158 and 145 points after user visual feedback. `git diff --check`, regression checks, simulator build, and in-place install passed.

### R-DETAIL-TITLE-HERO — Unify detail titles and top-player hero clearance

- Status: implemented and simulator-validated for the updated detail layout.
- Owner: shared detail-header presentation in `RootView.swift`, consumed by local/remote artist and album detail views.
- Goal: show artist and album titles above the top-docked mini-player using the same heading treatment as the local Library, then place artwork and hero actions below the player clearance.
- Preserved invariants: existing artwork, hero actions, hierarchy navigation, track lists, gestures, and bottom/side mini-player docking.
- Smallest causal lever: one shared detail-header container with conditional clearance only when the top mini-player is active.
- Acceptance oracle: local and Streaming artist/album detail screens use the same title size/style and hero vertical placement; no module-specific positioning workaround.
- Rollback: revert the shared detail-header component and its four call sites.
- Evidence: `git diff --check`, `Tools/RegressionChecks.sh`, `Tools/ProjectStateCheck.sh --source-only`, strict simulator build, in-place simulator install, and a launched simulator screenshot of the updated album detail passed. The screenshot used bottom-docked playback; top-docked playback was not manually reproduced in this run.

### R-DETAIL-BROWSE-CLEARANCE — Keep artist album rows below the top mini-player

- Status: reverted after visual regression; the structural inset caused the album cutoff to move lower.
- Owner: shared top-player content clearance in `RootView.swift`, consumed by local/remote artist and album browse surfaces.
- Goal: prevent Streaming and Library album content from reaching behind the top-docked mini-player.
- Preserved invariants: normal scrolling, alphabet indexes, detail hero layout, and bottom/side mini-player docking.
- Smallest causal lever: one conditional safe-area content inset shared by the affected browse surfaces.
- Acceptance oracle: the first album/artist rows remain fully visible below the top player when it is docked at the top, with no extra gap when it is docked elsewhere.
- Rollback: revert the shared modifier and its browse-surface call sites.
- Evidence: the shared structural inset was removed. Regression checks, simulator build, in-place install, and relaunch passed after rollback.
- Follow-up: removed the remaining conditional 70-point hero offset so title restoration cannot move the browse viewport.

### R-LOCAL-ALBUMS-HEADING — Restore the local Albums page heading

- Status: implemented as a non-layout overlay.
- Owner: shared Library browse heading in `LibraryView.swift`.
- Goal: make the local Albums page visibly match the restored Artists and Album Artists page structure.
- Preserved invariants: local album grid/list ordering, selection, navigation, and shared mini-player clearance.
- Acceptance oracle: local Library → Albums shows an “Albums” heading above the album content with the same themed typography and spacing as the artist pages.
- Rollback: revert the focused heading condition/text change.
- Evidence: the heading wrapper was removed and the label restored as an overlay over the existing top clearance; final simulator rebuild is pending.

### R-BROWSE-TITLES — Restore Artists and Album Artists page headings

- Status: implemented and validated through source checks and strict simulator preflight.
- Owner: `LibraryView.swift` root artist and album-artist browse presentation.
- Goal: restore visible page headings below the navigation bar while preserving the centered hierarchy control.
- Acceptance oracle: Artists and Album Artists show their headings above the existing grid/list, with normal scrolling and navigation unchanged.
- Rollback: revert the focused heading presentation change.
- Evidence: `git diff --check`, `Tools/RegressionChecks.sh`, and `Tools/PreflightBuild.sh` passed. The preflight retained only the known no-scheme destination and AppIntents metadata-skip warnings.

### R-HIERARCHY-ARTIST-TRIGGER — Match album-to-artist navigation trigger

- Status: implemented and validated through source checks and simulator compilation.
- Owner: `AlbumDetailView.swift` and `StreamingLibraryView.swift` hierarchy toolbar actions.
- Goal: make the album detail “Artist, move up” action use the same immediate parent-layer trigger as the other detail modules.
- Preserved invariants: local/remote parent selection, layered navigation state, standard 350 ms hierarchy animation, and fallback behavior for top-level album entries.
- Smallest causal lever: use the already-held parent artist immediately; retain catalog lookup only when no parent is present.
- Acceptance oracle: artist → album → Artist returns without a catalog-scan delay in local and Streaming album detail; top-level album entry still returns to its resolved artist.
- Rollback: revert the focused toolbar-action changes.
- Evidence: `git diff --check`, `Tools/RegressionChecks.sh`, `Tools/PreflightBuild.sh`, and the configured iPhone 17 Pro simulator build passed. Runtime interaction remains a manual simulator check.

## Definition of done

An implementation item is complete only when its source revision, artifact identity, owning module, preserved invariants,
automated gates, and manual acceptance status are documented. Credentials, private data, and generated outputs stay outside commits.

### R-ALPHABET-FIRST-TOUCH — Make alphabet jumps reliable on the first attempt

- Status: implemented and installed in place on `SaiyanDenwa`; physical runtime acceptance remains user-run.
- Owner: `LibraryView.swift` `VerticalArtistIndex`, shared by local and Streaming alphabetized surfaces.
- Goal: prevent intermittent jumps and stale gesture state from making the first touch after a prior alphabet gesture appear ineffective.
- Smallest causal lever: synchronously reset gesture state at release, apply the release target immediately, and guard the deferred repeat with a gesture generation.
- Preserved invariants: left-handed 48-point Streaming hit strip, visible 32-point alphabet column, normal browse scrolling outside the strip, selection bubble, haptics, and section-jump behavior.
- Automated evidence: `git diff --check`, strict Swift 6 simulator/generic-device preflight, signed arm64 Release build, deep signature verification, and in-place `devicectl` installation passed. `Tools/RegressionChecks.sh` is currently blocked by its unrelated stale `confirmed file artwork` assertion.
- Manual acceptance: with Debugging Mode enabled, test repeated first-touch jumps and quick successive gestures in Streaming Artists, Streaming Albums, Streaming artist albums, and local Library; then copy the diagnostics log if any attempt still fails.

### R-ALPHABET-TOUCH-PROBE — Identify touches lost before the alphabet gesture

- Status: diagnostic probe installed in place on `SaiyanDenwa`; awaiting user reproduction.
- Owner: `StreamingLibraryView.swift` root simultaneous gesture observer.
- Evidence target: compare `streaming.alphabetProbe.begin/end` with `alphabet.touch.begin/end` to identify touches received by Streaming but not claimed by `VerticalArtistIndex`.
- Manual acceptance: enable Debugging Mode, reproduce failed and successful left-handed Streaming alphabet attempts in Artists and Albums, then retrieve `Documents/Resonance-Diagnostics.log`.

### R-ALPHABET-STREAM-DISPATCH — Match local direct section jumps

- Status: implemented and installed in place on `SaiyanDenwa`; physical runtime acceptance remains user-run.
- Owner: `StreamingLibraryView.swift` Streaming Artists, Albums, and artist-album alphabet callbacks.
- Change: removed per-update `withAnimation` wrappers so Streaming uses the same direct `ScrollViewProxy.scrollTo` dispatch as local Library.
- Preserved invariants: 48-point left-handed Streaming hit strip, section IDs, selection bubble, haptics, and ordinary content scrolling.
- Automated evidence: `git diff --check`, Swift 6 strict simulator/generic-device preflight, signed arm64 Release build, deep signature verification, and in-place device installation passed.

### R-ALPHABET-EDGE-GEOMETRY — Anchor Streaming index to the screen edge

- Status: implemented and installed in place on `SaiyanDenwa`; physical runtime acceptance remains user-run.
- Owner: `StreamingLibraryView.swift` Streaming Artists, Albums, and artist-album alphabet ZStacks.
- Change: explicitly expand each index container to available width and align it to the active handedness edge.
- Evidence: device diagnostics measured the previous left-handed frame at global x `-7...41`; signed 2.0/268 installation passed after the geometry change.
- Manual acceptance: verify the visible letters and their hit area share the same left-edge origin in Streaming Artists, Albums, and artist-album views; repeat right-handed mode afterward.

### R-ALPHABET-BACK-SWIPE-ARBITRATION — Remove the Streaming left-edge gesture conflict

- Status: implemented and installed in place on `SaiyanDenawa`; physical runtime acceptance remains user-run.
- Owner: `StreamingLibraryView.swift` root back-swipe overlay and shared `VerticalArtistIndex` gesture arbitration.
- Root cause: a full-height 24-point leading overlay sat above the Streaming alphabet, blocking its leftmost hit area.
- Change: use simultaneous gesture recognition for the overlay so vertical alphabet touches reach the high-priority index
  while horizontal drags greater than 70 points retain root back navigation.
- Automated evidence: signed arm64 Release build, strict deep code-signature verification, and in-place version
  `2.0`/build `268` installation passed. The app was not launched by Codex.
- Manual acceptance: test far-left alphabet taps and vertical drags in Streaming Artists, Albums, and artist-album views;
  test root horizontal back swipe, ordinary scrolling, and right-handed mode.

### R-ALPHABET-COPY-LOCAL-SHELL — Use the known-good Local browse layout for Streaming

- Status: implemented and installed in place on `SaiyanDenawa`; physical runtime acceptance remains user-run.
- Owner: `StreamingLibraryView.swift` remote artist, album, and artist-album browse containers.
- Change: copied the Local alphabet container behavior by removing Streaming-only hit-width overrides, full-size frames,
  and the leading overlay that participated in hit testing. Remote-specific content and navigation remain intact.
- Automated evidence: `git diff --check`, signed arm64 Release build, strict deep signature verification, and in-place
  version `2.0`/build `268` installation passed. The app was not launched by Codex.
- Manual acceptance: compare Local and Streaming alphabet taps/drags at the far-left edge in every browse mode, then
  verify ordinary scrolling, navigation, and right-handed mode.

### R-MINIMAL-TRANSPARENT-ICON-LINE — Remove underline from Minimal Transparent toolbar icons

- Status: implemented and installed on the iPhone 17 Pro simulator; physical runtime acceptance remains user-run.
- Owner: shared `ResonanceToolbarIconButton` and `ResonanceToolbarIconLabel` components in `RootView.swift`.
- Change: removed only the Minimal Transparent bottom capsule from icon buttons and passive icon labels; text and hero
  button treatments remain unchanged.
- Automated evidence: `git diff --check`, signed arm64 Release build, simulator Debug build, and simulator install passed.
- Manual acceptance: inspect all Minimal Transparent toolbar icon locations and verify other themes and non-icon buttons.

### R-MINIMAL-TRANSPARENT-ALL-BUTTONS — Remove remaining Minimal Transparent underlines

- Status: implemented and installed on the iPhone 17 Pro simulator; physical runtime acceptance remains user-run.
- Owner: shared button renderers in `RootView.swift` and `ResonanceHeroButtonStyle` description in `AppSettings.swift`.
- Change: removed Minimal Transparent underline capsules from hierarchy, hero action, hero menu, and text buttons in
  addition to toolbar icon buttons.
- Automated evidence: `git diff --check`, simulator Debug build, and simulator install passed.
- Manual acceptance: inspect every Minimal Transparent button surface and confirm no underline remains; verify other
  visual styles are unchanged.

### R-WATERFALL-CUSTOM-CROP — Save selected Waterfall background region

- Status: implemented; final signed 2.0/build 268 installed in place on `SaiyanDenawa`; physical runtime acceptance
  remains user-run.
- Owner: `SettingsView.swift` crop presentation and `AppSettings.swift` Waterfall background persistence, with the
  existing page-level backdrop in `RootView.swift`.
- Change: Waterfall Meadow accepts images at least 1206 × 2622 pixels, supports pan/pinch selection, normalizes image
  orientation, and saves the selected result as a new 1206 × 2622 JPEG without changing layout or other themes.
- Invariants: the selected background remains private to the device, existing app data is preserved, and Restore
  Waterfall Meadow removes the override.
- Evidence: `git diff --check`, signed arm64 Release build, deep strict code-signature verification, and in-place
  `devicectl` installation passed. The app was not launched by Codex.
- Manual acceptance: import an image, place a distinctive feature inside the crop frame, tap Use This Crop, verify the
  saved background matches the selection and fills the canvas without distortion, then test Restore Waterfall Meadow.

### R-BRUSHED-METAL-SINGLE-SURFACE — Remove decorative hardware from Brushed Metal

- Status: implemented; signed device build pending installation on `SaiyanDenawa`.
- Owner: `Resonance/Assets.xcassets/ThemeBrushedMetal.imageset/brushed-metal.png` only.
- Change: replace the hardware-panel illustration with a single continuous 1206 × 2622 brushed-metal surface.
- Invariants: preserve the existing theme identifier, palette, layout, controls, navigation, and all other theme assets.
- Acceptance oracle: asset dimensions remain 1206 × 2622 and visual inspection shows only uninterrupted brushed metal.
- Automated acceptance: `git diff --check`, `Tools/RegressionChecks.sh`, strict preflight, signed Release build, and
  deep code-signature verification; install in place without launching the physical app.
- Rollback: revert the single asset commit.

### R-PSYCHEDELIC-DIM-LAYER — Restore the prior Psychedelic readability veil

- Status: implemented and installed on the configured iPhone 17 Pro simulator.
- Owner: `Resonance/Views/RootView.swift`, `ResonanceThemeBackdrop`.
- Change: restore the historical `0.42` artwork opacity and `0.12` themed-gradient veil for Psychedelic only.
- Invariants: preserve the Psychedelic artwork, layout, controls, navigation, and all other theme appearance.
- Acceptance oracle: Psychedelic is visibly dimmer and more readable; Waterfall, Brushed Metal, Electronic, and
  Classic Wood render as before.
- Automated acceptance: `git diff --check`, simulator Debug build, and simulator install. The repository regression
  script remains blocked by its unrelated existing `LibraryStore.swift` assertion at line 172.
- Rollback: revert the single backdrop conditional.

### R-AQUA-THEME-BACKGROUNDS — Replace Gallery Light and Nocturne Glass artwork

- Status: implemented and installed on the configured iPhone 17 Pro simulator.
- Owner: `AppSettings.swift` theme image mapping and the two new image assets in `Assets.xcassets`.
- Change: Gallery Light uses the approved pale Aqua glass background; Nocturne Glass uses its dark Aqua companion.
- Invariants: preserve the existing theme names, palettes, appearance recommendations, layout, controls, and all
  other theme assets.
- Acceptance oracle: both assets remain 1206 × 2622; Gallery Light is bright/light Aqua, Nocturne Glass is dark
  navy/cyan Aqua, and no other theme changes.
- Automated acceptance: `git diff --check`, simulator Debug build, and simulator install. The repository regression
  script remains blocked by its unrelated existing `LibraryStore.swift` assertion at line 172.
- Rollback: restore `backgroundImageName` to `nil` for these two cases and remove the two image sets.

### R-LEFT-HANDED-MODE-LABEL — Clarify alphabet setting and default

- Status: implemented; simulator validation pending.
- Owner: `SettingsView.swift`, with the existing `AppSettings.leftHandedAlphabet` persisted setting.
- Change: rename the toggle to **Left Handed Mode**; retain the existing `false` default for new installations.
- Invariants: preserve existing users' saved preference and all alphabet geometry/gesture behavior.
- Acceptance oracle: Settings shows “Left Handed Mode,” a fresh default is off, and enabling it still moves the index.
- Automated acceptance: `git diff --check`, `Tools/RegressionChecks.sh`, simulator build, and simulator install.
- Rollback: restore the prior label and contract assertion.

### R-ELECTRONIC-MINIMAL-CIRCUIT — Replace busy Electronic artwork

- Status: implemented and installed on Sarah's iPhone; Chase installation pending device reachability.
- Owner: `Resonance/Assets.xcassets/ThemeElectronic.imageset/electronic.png` only.
- Change: replace the dial-heavy artwork with a minimal dark circuit board and sparse fluorescent paths.
- Invariants: preserve the Electronic theme name, palette, layout, controls, navigation, and all other themes.
- Acceptance oracle: asset dimensions remain 1206 × 2622 and visual inspection shows no dials or dense hardware.
- Automated acceptance: `git diff --check`, signed Release build with Sarah's team, deep signature verification, and
  in-place install on Sarah's paired phone. A Chase-specific artifact was manually signed with the valid Chase
  profile; CoreDevice reported Chase's phone unavailable during its install attempt. Do not launch automatically.
- Rollback: revert the single asset commit.

### R-RESONANCE-PROJECTMD-FULLSCREEN — Replace broken projectM proof of concept

- Status: partially implemented and installed; physical rendering remains unresolved.
- Goal: replace the black, diagnostics-only projectM proof of concept with the ProjectMD fullscreen visualization module. Tapping the current Playing-page album artwork opens fullscreen visualizations with ProjectMD’s single-tap controls, double-tap exit, swipe navigation, weighted favorites, persistent banish exclusions, and one-second transitions. The regular ProjectMD options/diagnostics shell is not imported.
- Owners: `PlayerViews.swift` owns the album-art entry point and fullscreen presentation; new Resonance visualization view owns transient fullscreen gestures and controls; `ResonanceProjectMBridge.mm` owns the GL framebuffer/render/audio boundary; bundled preset resources own catalog discovery; `PlayerController`/`GaplessAudioEngine` remain playback owners.
- Preserved invariants: playback, queue, Now Playing hierarchy, orientation policy, local/remote audio routing, credentials, and app data remain unchanged; visualization PCM input is a non-blocking projection of the existing audio tap.
- Baseline: the old idle-preset proof of concept rendered black and reported `GL_INVALID_FRAMEBUFFER_OPERATION`; the replacement now renders to the active GLKView framebuffer through projectM’s FBO API. The renderer uses the actual drawable size and the projectM library’s default mesh while the framebuffer path is stabilized. Presets and texture dependencies are namespaced under the app bundle’s `ProjectMD/` directory.
- Validation: Swift 6 strict simulator and generic-device preflight, signed arm64 Release build, deep code-signature verification, and repeated in-place installation on `SaiyanDenawa` passed for version `2.0`/build `268`. Physical testing confirms preset loading but still shows black output.
- Exact next step: retrieve device diagnostics after reproducing black output, then compare and repair Resonance’s active framebuffer/viewport/render-call sequence against `ProjectMDNativeVisualizerView.swift`. Physical visual acceptance is not complete.
- Rollback: revert the focused ProjectMD bridge/view/resource/project-file changes and restore the prior proof-of-concept entry point.
### R-FOCUS-ALBUM-ART — Full-width artwork appearance option

- Status: implemented; simulator compilation passed; runtime visual validation pending.
- Change: add persisted Appearance → Focus Album Art, default off. Enabled mode expands album/artist hero artwork,
  places text-only hero actions in one row below it, enlarges album track-row artwork, and expands Now Playing art
  to the available page width. Now Playing also tightens stack spacing, metadata gaps, control padding, transport
  sizing, and lower-control button sizing while this option is enabled. Existing hero and Playing layouts remain
  unchanged when disabled.
- Invariants: no version/build increment, icon change, playback-engine change, or physical-device install/launch.
- Validation: `git diff --check` and unsigned iPhone 17 Pro simulator build passed.
- Manual checklist: enable the option in Settings; inspect local and Streaming artist/album heroes, long action labels,
  local/remote track rows, Now Playing artwork, lyrics overlay, rotation/compact heights, and Dynamic Type; disable it
  and confirm the prior side-button layout returns.
