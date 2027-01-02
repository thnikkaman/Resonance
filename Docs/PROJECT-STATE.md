# Resonance verified project state

## Cloud roadmap planning

Documentation only against 0e4f166. The source check rejected detached main with Unexpected branch. No iOS code or build changes. See [the planned milestones](../ROADMAP.md).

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

## Bluetooth accessory follow-up

Android 418 parity request against c593d28. Documentation only. The source check still rejects detached main (Unexpected branch). No iOS build, version change or device verification. See [the acceptance criteria](BLUETOOTH-418.md).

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

## Android 415 handoff only

Baseline main 99806dc, clean before documentation changes. [Porting details](ANDROID-415.md). All 12 synthetic Bluetooth cases passed the Android 415 release parser and all 122 label keys include five locales. Git Bash source-only ProjectStateCheck and RegressionChecks stopped at the existing branch guard on main. No bypass. No iOS code, build settings or installed artifacts changed. Mac-only handoff and iOS runtime remain for the Mac agent to check.

## Advanced EQ • Android 415 parity

Settings → Playback → Equalizer now offers Basic and Advanced before ReplayGain. Basic stays the default and retains User settings. Advanced stores one ten-band profile with shared preamp. AutoEq import stages a local file for confirmation. Only Replace commits. The engine applies the profile per deck during overlap and once on the single path. AVPlayer prefers the actual audio track and keeps ReplayGain on player volume until the tap prepares supported PCM. Cast and legacy AVAudioPlayer remain outside the DSP path.

Run the command at the top of Tools/AdvancedEQFixture.swift on macOS. All Android PCM targets passed within 0.08 dB. Two simultaneous decks measured −6.00002 dB. AVAssetReader with the real track ID measured −9.00000 dB for −3 dB ReplayGain and −6 dB EQ. A generic mix ID yielded unity on the same fixture. Verified isolation, live ramps, bypass, discontinuity, Nyquist, fine steps, profile persistence, malformed imports and Basic restoration.

Isolated probes exercised both cancel handlers and Replace, and measured the editor at 288 and 358 points in light and dark across five locales. Device and simulator Debug builds passed signature verification with existing 1.2.3 (410) overrides. Project defaults remain 1.2.1 (373). No install or release. Still check real network streams, physical routes, listening, Files presentation and spoken VoiceOver. Repository gates remain blocked by the historical branch requirement and a missing RemoteLibraryStore.swift in Sources text match in RegressionChecks.sh when run separately.

## Advanced EQ baseline

Advanced EQ baseline 1733fb1. PlaybackEqualizer owns the global profile, import validation and coefficients. PlayerController routes it to the engine and remote tap. SettingsView owns selection, cancellation and accessibility. Preserve Basic presets, master state, navigation, ReplayGain and crossfade. Compare rendered PCM to Docs/ADVANCED-EQ.md within 0.08 dB. Revert the feature commit for rollback. ProjectStateCheck --source-only rejects detached main because it requires agent/alpha-3.7.4-source. Project defaults 1.2.1 (373), test overrides 1.2.3 (410).

## Linked JBL Xtreme battery readings

The owner observed that two linked original JBL Xtremes report charge in steps of 25%, 50%, 75% and 100%. During playback on external power, 100% rarely appears, if ever. Phone logs confirmed two separate 75% readings and a changing power flag. The thresholds between steps have not been verified. Preserve the reported percentages and show external power independently. A 75% reading alone does not establish a battery fault or justify rescaling.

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

## Menu colors — 1.2.3 (410) • 2026-12-30

Local and streaming Library Options, playlist lists and pickers, playback queue and bookmarks, visualizer safety and presets, background crop and the Settings selection popover now share the metadata editor’s teal and white palette. Editable metadata retains its custom text color. Native system menus remain unchanged.

Swift parsing and the iPhone 17 simulator build passed. The branch guard blocked the regression script. Pending visual checks include Apply and Cancel on both libraries, active selections, playlist and queue editing, and preset selection. Installed the menu changes directly over 1.2.3 (410) on the iPhone. The installed bundle location matched the new receipt and the database and three cache files retained their reported sizes and timestamps.

## Metadata editor colors — 1.2.3 (410)

The artist, album and track editors use Project Watch's #006699 dialog color with white controls, captions and explanatory text. Only editable values, prompts and the insertion cursor follow the existing iOS text accent. Field backgrounds adapt for contrast. This follows the split in Project Watch's MainActivity.editorField, editorLabel and MeikyoUi.styleDialog while retaining native iOS sections and navigation. Swift parsing and the iPhone 17 simulator build passed. Visual verification of the top and scrolled artist form is pending. Phone installation remains paused. Rebuild the device binary before installing.


## ReplayGain — 1.2.3 (410), simulator only

Settings → Playback → ReplayGain defaults to Off. Track reads per-song gain. Album uses album gain with track fallback. Missing gain leaves audio unchanged. Boosts require peak metadata, are limited to headroom and capped at 12 dB. AVPlayer and compatibility playback additionally cap at full player volume. Cast receiver audio is outside this processing path.

PlayerController applies gain separately from the volume slider. MetadataReader reads local FLAC comments and MP3 ID3v2.3/v2.4 TXXX fields without reading picture frames. The gapless engine uses the EQ global gain before multichannel routing. Only the current file and an already preloaded local successor need tag lookups. RemoteLibraryStore carries server metadata in its cache and can request the selected song for older catalogs. Disabled mode does no extra song fetch or file tag lookup.

The iPhone 17 simulator on iOS 27.2 measured all 18 level checks within 0.001 dB of expected values, including stereo and six-channel FLAC, MP3, peak limiting, untagged bypass and switching off. Gapless playback advanced from a track-only −9 dB file to −3 dB album gain and reset on an untagged item. Three real streams played, including a six-channel source. Each returned empty ReplayGain metadata. A temporary −6 dB test value changed AVPlayer volume from 0.08 to 0.040095. No actual tagged stream or physical-device output was measured. Test harness removed, clean simulator build installed and launched, saved preference verified off. The old regression gate remains blocked by its branch check. Build 409 remains the latest TestFlight upload.


## 1.x validation and Apple review — 2026-12-30

- Read all 215 translatable Project Watch mobile entries per language. Reused shared terms and added iOS labels. Both catalogs compiled and decoded into 392 UI entries and three permission strings per language. English is the development language. Some long instructions, service statuses, dynamic counts and errors still fall back to English. Review wording and truncation on-device.
- Release defaults to local logging off. Instrumented builds default to logging and verbose events on. Each stores separate preferences. Disabling keeps the 100 MiB file. Recent errors have their own Clear action. Save exports a copy through Files. The Cast SDK's optional discovery diagnostics are disabled independently.
- Swift sources passed iOS 17 arm64 type-checks with and without RESONANCE_TEST_BUILD using Xcode 27.2 and SDK 27.2. Isolated logger tests passed for defaults, verbose filtering, retention after disable, deletion and common credential redaction. Both privacy manifest variants passed plist and selection checks. Swift parsing and the lyrics fixture passed. The historical regression gate refuses the Mac branch and its first project assertion expects obsolete PBX comments and later build 354. The full suite has not passed. ProjectM OpenGL and vendor deprecations remain.
- Existing safe-area insets and alphabet spacing match across local and remote browse views. No changes to Settings navigation or system inset policy. Check the notch, home indicator, long labels, landscape, transparent headers and fading on devices. Test VoiceOver on playback, alphabet navigation, visualizer, artwork, crop actions, password concealment, Files export and hidden modules. Do not claim [accessibility support](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels/) before completing those tasks.
- Reduced duplicate grid construction, repeated crop image preparation and visualizer preset allocations. All image sets have source references. Capture device traces before claiming runtime gains. Preserve the distribution archive and dSYMs. No archive, install or submission in this pass.
- [Apple submission requirements](https://developer.apple.com/app-store/submitting/) are met for the SDK and deployment target, including the announced April 2027 floor. Both manifests now cover [user-selected file timestamps](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons). Validate localized [purpose strings](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-purpose-strings/) in real prompts.
- Before shipping, reconcile the public privacy policy and App Store answers with Cast and other SDKs, provider retention and local export. See [privacy review](APP-PRIVACY-QUESTIONNAIRE.md). Validate the signed archive, entitlement, SDK signatures, privacy report, age-rating responses and current App Review status. No changes to the live policy, App Store Connect, credentials or tester groups.

Last verified: 2026-12-14

## MeiKyo 1.2.1 (373) — 2026-12-14

Apple confirmed upload and began processing build 373. Check processing in App Store Connect before selecting the build for review. No review submission or public release was performed.

Local and streaming artist and album pages scroll artwork and actions together with the content. Fixed navigation stays transparent there and across Settings. The user confirmed detail navigation on iPhone 17 simulator build 371. Build 372 launched with the Settings change. Settings visual acceptance remains open.

- Source branch `agent/meikyo-121-373`, local code commit `98e18a4` based on GitHub main `e25b9c4`. Use updated GitHub main for future work.
- Release archive in Xcode Archives, 2026-12-14. As with 368, omit the CarPlay scene from the release plist and clear CODE_SIGN_ENTITLEMENTS and SWIFT_ACTIVE_COMPILATION_CONDITIONS for distribution. Keep RESONANCE_TEST_BUILD diagnostics on for feature testing only.
- Missing vendor dSYMs for GoogleCast and five JieLi frameworks limit symbolication. Upload succeeded.
- CarPlay startup changes are in source. Before enabling CarPlay, replace navigation-only CPSearchTemplate with A–Z artist browsing, obtain Audio entitlement and provisioning, and verify dashboard-first launch and playback. Cast hardware validation remains open.

## Previous handoff — MeiKyo 1.2.0 feature port — 2026-12-13

- Source checkout: `agent/meikyo-build354-port`, rebased onto GitHub `main` at `5b42bc5`; it contains the 1.2.0 feature port and current build 368 fixes from the live MeiKyo 1.1.1/build 354 baseline.
- Test artifact: MeiKyo 1.2.0/build 368 is installed on the user's iPhone 17 Pro. The user confirms the JBL Live 770NC battery percentage is now visible.
- JBL battery evidence: iOS connected to `JBL Live 770NC-LE`, discovered the Excelpoint service, and received `AA EE 02 06 00` when the earlier incorrect command was sent. Build 368 uses the JBL battery request (`0x25`); the user confirmed the meter now displays a level. Build 367 logs also verified automatic playback recovery after headset reconnect (`engineRunning=true`, `nodePlaying=true`, `resumed=true`).
- User-confirmed working: audiobook support; genre, sorting, content filters, and Album Artist grouping in both libraries; library options; Android-matching player controls and MilkDrop icon; earbud/headphone battery display; and audible 10-band equalizer changes. Preserve the live Lyrics module, cached library startup, and existing gapless playback.
- CarPlay source/scene work is included. App Store distribution is not required for development testing, but Apple approval must enable the CarPlay Audio entitlement in the App ID and development provisioning profile. Inspection confirmed build 368 lacks it, so the car surface is not yet available. Google Cast device acceptance remains outstanding. Wear OS is deferred until the user has an Apple Watch to test with.
- Test-build diagnostics remain enabled for new feature testing. Disable temporary verbose debugging for App Store builds after issues are resolved.
- `Tools/ProjectStateCheck.sh --source-only` was run, but its hard-coded branch guard accepts only `agent/alpha-3.7.4-source`; it refuses the active `agent/meikyo-build354-port` branch. The referenced Downloads handoff DOCX is absent, so this repository handoff is authoritative for this update.

## Simulator launch — parity build 354 — 2026-09-14

- Built the current checkout for the booted iPhone 17 / iOS 26.5 simulator, installed it in place, and launched bundle
  `com.briangarcia.meikyo` successfully. The installed bundle reports MeiKyo build 354.
- The visible post-launch screen is the first-run Privacy Policy screen. The simulator has not accepted the policy, so
  Library, Settings, Bluetooth permission, and runtime feature checks remain pending.

## Android parity pass — non-WearOS features — 2026-09-14

- Added a public CoreBluetooth Battery Service reader for compatible accessories. The UI is conditional: it shows a
  percentage only after reading standard Battery Service `180F` / Battery Level `2A19`; routes such as AirPods or
  headsets that expose no readable percentage produce no battery row.
- Added All Discs/Disc selection to local and Streaming album detail screens, Genre-based Audiobooks Library grouping,
  staged Apply/Cancel behavior to both Library options sheets, and a persisted download-completion notice with Close.
- Automated evidence: `git diff --check` passed and the final simulator/device Swift 6 strict preflight completed with
  `BUILD SUCCEEDED`. The regression script still stops at its pre-existing LRCLIB label assertion. No simulator runtime,
  physical-device install, or physical-device runtime acceptance was performed.
- A JLab device will show a battery percentage only if its firmware advertises the standard BLE Battery Service and
  permits this read. Proprietary/vendor-only battery data and AirPods battery percentages remain unavailable to this app.

## iPad compatibility first pass — MeiKyo Debug build 335 — 2026-08-19

- The target now declares both iPhone and iPad support with `TARGETED_DEVICE_FAMILY = "1,2"`.
- The orientation coordinator keeps iPhone portrait behavior, permits normal iPad rotation, and retains landscape-only
  behavior for the fullscreen projectM visualizer.
- User-facing storage and deletion labels now say device rather than iPhone, including the privacy screen, Files-folder
  guidance, and local removal actions.
- Automated evidence: `Tools/RegressionChecks.sh`, `git diff --check`, and an Xcode Debug simulator build succeeded
  for iPad (A16), iOS 26.5. The app installed and launched on simulator `D6A03C58-8EFC-4B6E-8C0F-162FD0B74CAA`,
  and the privacy screen was visually inspected at 1640×2360.
- This is not full iPad acceptance yet. The browse layouts, split-screen/size-class behavior, playback and lyrics,
  downloads, metadata editing, Files access, rotation, and fullscreen visualizer still require interactive iPad tests.

## MeiKyo App Store Connect distribution upload — version 1.1/build 351 — 2026-08-19

- Build 351 was archived as MeiKyo version 1.1/build 351 with bundle identifier `com.briangarcia.meikyo` and
  uploaded through Xcode's authenticated App Store Connect workflow. Apple reported `Upload succeeded` and
  `Uploaded package is processing`; processing and attachment to the 1.1 submission remain to be confirmed.
- Compared with the clean build-346 source snapshot, the only source-file difference is `RemoteDownloadService.swift`.
  It fixes the URLSession temporary-file move and final destination move for Files/File Provider storage, keeps
  duplicate/resume checks in the same access mode, and records privacy-safe failure diagnostics. This targets the
  verified all-caps PIERROT failure where the previous move was rejected by the external Documents provider.
- Archive/export/upload succeeded. The initial archive hit macOS's `File name too long` error from the default
  DerivedData path; rerunning with a short `/tmp` DerivedData path succeeded. Standard non-blocking warnings remain
  the empty/no-scheme destination metadata, AppIntents SSU archive, and vendored HLSL warnings.
- Local archive verification confirmed Apple Distribution signing for Team `98CWMFS26R`, `get-task-allow=false`,
  version 1.1, and build 351. The physical phone was not launched or updated, so the download repair still needs
  user runtime acceptance.
- Exact continuation: confirm build 351 finishes processing in App Store Connect, attach it to version 1.1, complete
  export-compliance/review metadata, and submit for review. Then retest a formerly failing all-caps PIERROT album and
  confirm the repeated resume prompt is gone.

## MeiKyo App Store Connect test upload — version 1.0/build 346 — 2026-08-16

- Build 346 prevents an invalid short LRC timeline from auto-highlighting and scrolling to its final line. The
  Chapter 2 file has valid metadata but timestamps ending at 2.1 seconds for a 21-minute audio track; the app now
  opens that timeline at the top without claiming false synchronization.
- Regression checks, full preflight, signed Release archive, and deep strict code-signature verification passed.
- Xcode exported and uploaded `com.briangarcia.meikyo` version 1.0/build 346 to App Store Connect. Apple reported
  `Upload succeeded` and `Uploaded package is processing`. The build was not installed or launched on the phone.
- Standard non-blocking warnings remain: empty/no-scheme destination metadata, AppIntents SSU archive, and vendored
  HLSL `format-extra-args`/deprecated `sprintf` warnings.
- Next manual check: install build 346 through TestFlight after processing, then open Chapter 2 and confirm it starts
  at the top rather than jumping to the final lyric line. Properly timed LRC files should continue highlighting.

## UTF-16 LRC metadata decoding — version 1.0/build 342 — 2026-08-16

- Device verification showed the selected-folder scan could read LRC files, but chapters without filename matches
  still failed metadata lookup. The production metadata parser accepted malformed UTF-8-with-NUL or generic UTF-16
  decoding before trying UTF-16LE, so BOM-less Windows-exported LRC metadata was not decoded correctly.
- Build 342 rejects NUL-contaminated UTF-8, tries UTF-16LE/BE metadata text with marker validation, and keeps the
  playback lookup scoped to the playing MP3's parent folder. The focused fixture now verifies a BOM-less UTF-16LE LRC
  containing title, album, and track metadata.
- Regression checks, signed arm64 Release archive, deep strict signature verification, and in-place installation passed.
  `devicectl` verified MeiKyo version 1.0/build 342 on `SaiyanDenawa`; the app was not launched.
- Standard non-blocking warnings remained: empty/no-scheme destination metadata, AppIntents SSU archive, and vendored
  HLSL `format-extra-args`/deprecated `sprintf` warnings.
- Manual acceptance: play the Chamber of Secrets chapters whose LRC files are beside the MP3s and confirm lyrics load
  without playback delay or manual import.

## Playback-triggered fresh audiobook LRC rescan — version 1.0/build 340 — 2026-08-16

- Build 339 still left the one-time companion-cache behavior in place, so LRC files copied into the selected Files
  folder after indexing were not guaranteed to be checked when a later audiobook track started.
- Build 340 rescans the selected library folder from the Now Playing playback-load path for audiobook tracks before
  local lyric lookup. The lookup now walks coordinated directories explicitly, reads newly visible LRC files, and then
  applies their metadata match; it no longer relies on the old one-time cache or one enumerator snapshot.
- Regression checks, signed arm64 Release archive, deep strict signature verification, and in-place installation passed.
  `devicectl` verified MeiKyo version 1.0/build 340 on `SaiyanDenawa`; the app was not launched.
- Standard non-blocking warnings remained: empty/no-scheme destination metadata, AppIntents SSU archive, and vendored
  HLSL `format-extra-args`/deprecated `sprintf` warnings.
- Manual acceptance: start Chapters 2 and 3 after their LRC files are already beside the MP3s; verify each loads
  automatically without manual import. This is a physical-device runtime check and has not been performed by Codex.

## Selected-folder-wide metadata LRC fallback — version 1.0/build 339 — 2026-08-16

- Build-338 diagnostics after the Chamber of Secrets test showed `audioExists=true`, an active selected-folder bookmark,
  and `siblingCandidate=false`; the File Provider did not expose the LRC beside the audio during immediate-parent lookup.
- Build 339 adds a final coordinated scan of the entire authorized selected library folder. It reads LRC metadata and
  selects a title/album/artist/track match even when the sidecar is hidden from the audio directory listing. Exact-name
  lookup remains the fallback when metadata is absent.
- Regression checks, signed arm64 Release archive, deep strict signature verification, and in-place installation passed.
  `devicectl` verified MeiKyo version 1.0/build 339 on `SaiyanDenawa`; the app was not launched.
- Standard non-blocking warnings remained: empty/no-scheme destination metadata, AppIntents SSU archive, and vendored
  HLSL `format-extra-args`/deprecated `sprintf` warnings.

## Metadata-aware LRC companion matching — version 1.0/build 338 — 2026-08-16

- Build 338 parses optional LRC headers `[resonance-id]`/`[id]`, `[ti]`, `[al]`, `[ar]`/`[au]`, `[tr]`, and `[di]`.
- Local sibling lookup now prefers LRC metadata: stable ID when available, then title plus album/track identity, then
  album and track identity, with the normalized filename matcher as a fallback. This removes the audio filename from
  the primary lyric identity and handles `Chapter 1` versus `Chapter 01`.
- The LRC bytes still must exist on the phone beside the audio or in the selected library folder; metadata identifies a
  local sidecar but does not download one from Navidrome.
- The metadata fixture, regression checks, signed arm64 Release archive, deep strict signature verification, and
  in-place installation passed. `devicectl` verified MeiKyo version 1.0/build 338 on `SaiyanDenawa`; the app was not
  launched.
- Standard non-blocking warnings remained: empty/no-scheme destination metadata, AppIntents SSU archive, and vendored
  HLSL `format-extra-args`/deprecated `sprintf` warnings.

## Audiobook LRC chapter-number normalization — version 1.0/build 337 — 2026-08-16

- Build-336 diagnostics showed 8,071 audio files and 36 LRC files but zero companion matches. The downloaded Prisoner
  representation uses `Chapter 1`, while common sidecars use `Chapter 01`; punctuation normalization alone rejected
  the pair.
- Build 337 canonicalizes leading zeroes in chapter numbers, so `Chapter 1: “Owl Post”` matches `Chapter 01 - Owl Post`
  within the same folder. The focused fixture covers that exact representation and the existing Hobbit cases.
- The server is being updated to expose the actual source filename. Once exposed, the existing downloader precedence
  preserves it; generated `01 - …` naming remains only a final fallback. Existing local files are not renamed.
- Regression checks, signed arm64 Release archive, deep strict signature verification, and in-place installation passed.
  `devicectl` verified MeiKyo `com.briangarcia.meikyo`, version 1.0/build 337 on `SaiyanDenawa`. The app was not launched.
- Standard non-blocking warnings remained: empty/no-scheme destination metadata, the AppIntents SSU archive warning,
  and existing vendored HLSL `format-extra-args`/deprecated `sprintf` warnings.

## Audiobook download filename precedence correction — version 1.0/build 336 — 2026-08-16

- Build 335 still allowed the HTTP response's suggested filename to override the remote catalog/path filename. That
  response can be a metadata-generated name such as `01 - Chapter 01_ An Unexpected Party.mp3`, so the intended
  preservation change did not work for the user's audiobook.
- Build 336 corrects the precedence in `RemoteDownloadService`: the original catalog/path filename wins, the HTTP
  suggested filename is a fallback, and the generated metadata filename remains the final fallback. Foreground and
  background downloads use the same destination logic. Existing files are intentionally not renamed.
- `git diff --check`, source-contract regression checks, signed arm64 Release archive, deep strict signature
  verification, and in-place installation passed. `devicectl` verified MeiKyo `com.briangarcia.meikyo`, version 1.0/build
  336 on `SaiyanDenawa`. The app was not launched; physical redownload acceptance remains user-run.
- The production handoff/source commit is `5133d6c` (`Preserve original audiobook download filenames`).
- Standard non-blocking warnings remained: Xcode's `IDERunDestination: Supported platforms for the buildables in the
  current scheme is empty`, the no-scheme generic-destination warning from preflight, the AppIntents SSU archive warning
  because this target has no AppIntents dependency, and existing vendored HLSL `format-extra-args`/deprecated `sprintf`
  warnings. None prevented compilation, signing, installation, or device verification.

## Audiobook filename reconciliation and download filename preservation — version 1.0/build 335 — 2026-08-16

- Build 334 was user-tested with no behavior change. Its always-on inventory event reported 8,071 audio files, 36 LRC
  files, zero direct candidates, zero enumerated matches, and zero cached companions.
- The copied build-334 phone database proves the first Hobbit audio URL ends in
  `01 - Chapter 01_ An Unexpected Party.mp3`; the user-provided adjacent LRC is
  `Chapter 01 - An Unexpected Party.lrc`. The former exactly matches `RemoteDownloadService`'s prior generated naming
  rule: two-digit track number, metadata title, and replacement of `:` with `_`.
- `LyricsCompanionMatcher.swift` is now the single production representation matcher for scan-time caching and direct
  playback sibling enumeration. It keeps parent-folder identity in every key, normalizes the proven prefix/punctuation
  difference, and does not move or copy either file. Build 335 uses a v3 one-time scan key.
- `Tools/LyricsCompanionMatcherFixture.swift` compiles with that production source and passes the exact Chapter 01 pair,
  Chapters 02/04, a different-chapter rejection, and a different-folder rejection.
- Future remote downloads preserve a usable server response/catalog filename; generated metadata filenames are fallback
  only. Existing downloaded files are deliberately not renamed.
- Current validation state: source-contract regression checks, the focused executable matcher fixture, Swift 6 strict
  simulator and generic-device preflight, signed arm64 Release archive, deep strict signature verification, and
  in-place installation passed. The archive was built from checkout commit `0a34c86` with the intentional working-tree
  changes present. `devicectl` verified MeiKyo `com.briangarcia.meikyo`, version 1.0/build 335 on `SaiyanDenawa`.
  The app was not launched; physical audiobook runtime acceptance remains user-run.
- The authoritative DOCX at `/Users/brian/Downloads/Resonance Alpha — Codex Development Handoff.docx` is currently
  inaccessible to this process because macOS returns `Operation not permitted` for Downloads. These repository handoff
  documents contain the pending synchronized entry; the DOCX still requires Downloads Folder or Full Disk Access.

## Direct dual-name LRC scan — version 1.0/build 334 — 2026-08-16

- The user waited for build 333 and ran the manual library scan, but automatic lyrics still failed. The copied private
  companion cache was a valid empty plist, proving zero LRC bytes were captured.
- Missing `library.scan` lines did not prove the scan was skipped: those older events use optional verbose diagnostics.
  The Settings and Library scan controls both call `scanSharedMusicFolder` correctly.
- Build 334 directly tries `<audio stem>.lrc` and `<complete audio filename>.lrc` for every scanned audio URL while the
  selected folder is coordinated, then falls back to case-insensitive enumerated matches. Aggregate inventory counts are
  now always recorded. A v2 migration key forces one new scan after upgrade.
- Source-state validation, regression contracts, signed arm64 Release compilation, strict deep signature verification,
  and in-place installation passed. `devicectl` verified MeiKyo 1.0/build 334. The app was not launched automatically.

## Scan and cache adjacent LRC contents — version 1.0/build 333 — 2026-08-16

- Build 332 was user-tested with no behavior change. Its fresh diagnostics showed a valid audio URL and selected-folder
  bookmark but no bytes from any automatic sibling candidate; no build-332 `library.scan.inventory` event occurred.
- Build 333 removes the per-LRC bookmark approach. The authorized selected-library scan reads exact same-folder,
  same-basename LRC bytes and atomically replaces a private Application Support cache. Playback parses those cached
  bytes through the existing LRC parser. No file is copied into the user-visible MeiKyo music folder.
- Existing cached libraries schedule one automatic companion scan after the build-333 upgrade. The completion key is
  set only after that scan returns, and `library.scan.inventory companionCount` reports the number captured.
- Source-state validation, regression contracts, signed arm64 Release compilation, strict deep signature verification,
  and in-place installation passed. `devicectl` verified `com.briangarcia.meikyo` version 1.0/build 333. The physical
  app was not launched automatically. Runtime audiobook acceptance remains user-run.

## Selected-folder exact-basename LRC read — version 1.0/build 332 — 2026-08-16

- Build 331 was installed and user-tested on Hobbit Chapters 2 and 4 with no behavior change. It is not considered
  runtime validation.
- Build 332 retains a security-scoped bookmark for each exact same-basename `.lrc` found while scanning the selected
  library. Playback derives the companion URL from the selected folder and reads it under that folder scope before
  trying item-based fallbacks. No file is copied into MeiKyo.
- `library.scan.inventory` now records `companionCount`, and `lyrics.local.lookup.result` identifies the successful
  source, so the next device test can show whether discovery or read access is failing.
- Source contracts, diff validation, signed arm64 Release compilation, strict deep code-signature verification, and
  in-place installation passed. `devicectl` verified `com.briangarcia.meikyo` version 1.0/build 332. The app was not
  launched automatically. Xcode emitted only the known no-scheme destination warning and harmless AppIntents SSU
  archive warning.

## Direct exact-basename LRC read — version 1.0/build 331 — 2026-08-16

- A read-only copy of the physical device's build-328 SQLite library showed 8,072 external file URLs and zero managed
  file URLs; all 19 Hobbit tracks were external. This disproves the stale-managed-path theory behind earlier attempts.
- Build 331 attempts a direct read of the exact `<audio basename>.lrc` URL first while the audio URL's security scope is
  active. If that fails, sibling discovery and data reading continue while the actual audio item is the `NSFileCoordinator` anchor;
  it then inspects that item's parent directory before leaving the coordinated access while the persisted selected-folder
  security scope is active. The exact `<audio basename>.lrc` is preferred, followed by a
  case-insensitive extension/name match. The recursive selected-folder fallback is also coordinated, is reached only
  after the direct lookup fails, and all of this work runs on a utility task rather than the main actor.
- No audio or lyric files are copied, moved, renamed, or written. Imported lyric overrides remain first in precedence.
- `git diff --check`, source-state validation, regression checks, ordinary dual-architecture simulator compilation,
  signed arm64 Release compilation, and strict deep signature verification passed. Build 330 installed in place on
  `SaiyanDenawa`; `devicectl` verified `com.briangarcia.meikyo` version 1.0/build 331. The physical app was not launched.
- Exact continuation point: manually play Hobbit Chapters 2 and 4 and open Lyrics in Now Playing and the visualizer.
  Do not use Chapter 3 as the primary test because it has a manually imported override. If a direct match still fails,
  retrieve the diagnostics log; build 329 records whether the selected bookmark resolved and which lookup route supplied
  bytes without recording filenames or paths.

## Search selected library for exact LRC basename — version 1.0/build 328 — 2026-08-16

- Build 328 recursively searches the selected library folder for an exact same-basename LRC, independent of stale cached
  audio paths. No file copying is involved.

## Use selected audiobook folder in place — version 1.0/build 327 — 2026-08-16

- Build 327 fixes the workflow mismatch: selecting a directory now stores its security-scoped bookmark and scans it in
  place rather than copying audio into MeiKyo’s managed folder. Adjacent LRC files remain at their original URLs.

## Resolve companion LRCs from selected folder — version 1.0/build 326 — 2026-08-16

- Build 326 adds a direct LyricsService fallback from stale managed-folder audio URLs to the persisted selected-folder
  bookmark, so lookup does not depend on cache rehydration timing.

## Rebase cached tracks into selected library folder — version 1.0/build 325 — 2026-08-16

- Build 325 addresses the confirmed diagnostics result: the audio URL existed, but no sibling LRC candidate existed
  because cached playback tracks still referenced MeiKyo’s managed-folder copy. Stale managed-folder paths are now
  rebased into the active selected folder before entering the queue; no files are copied or deleted.
- The physical device build/install is the next release step; the app must not be launched automatically.

## Read audiobook LRCs beside original audio — version 1.0/build 323 — 2026-08-16

## Decode audiobook LRC companion files reliably — version 1.0/build 324 — 2026-08-16

- Build 324 preserves in-place sibling lookup in the selected external library folder, rebases stale cached managed-folder
  tracks into that folder before playback, adds UTF-8/UTF-16/UTF-32/ISO-Latin-1 LRC decoding, and records privacy-safe
  lookup/result booleans for diagnosing inaccessible or unparsable companions.
- Simulator compilation and source-contract validation passed. The signed physical build/install is the next release step;
  the physical app must not be launched automatically.

- Build 323 removes the incorrect import-time sidecar-copy behavior. LyricsService reads the exact same-basename `.lrc`
  beside the actual audio file and uses `ExternalFileCoordinator` for selected external library folders; no lyric file is
  copied into MeiKyo’s managed music folder. The parsed document feeds both Now Playing and the visualizer.
- Source contracts, strict preflight, signed Release compilation, deep signature verification, and in-place install passed;
  `devicectl` verified version 1.0/build 323 on `SaiyanDenawa`. The physical app was not launched. Manual acceptance:
  with the Hobbit folder selected as the library, play Chapters 2 and 3 and verify their adjacent LRC files load without
  import and remain visible in Now Playing and the visualizer.

## Import audiobook LRC companions — version 1.0/build 322 — 2026-08-16

- Build 322 fixes the root cause of missing Chapter 2 lyrics: `LibraryStore.importURLs` copied supported audio files but
  skipped adjacent `.lrc` files. Import now copies a matching LRC beside each imported audio file, using coordinated
  external-file-provider reads/writes and preserving existing sidecars. Existing imported audiobook folders need one
  re-import to copy their sidecars; app-private manual overrides remain unchanged.
- Source contracts, strict preflight, signed Release compilation, deep signature verification, and in-place install passed;
  `devicectl` verified version 1.0/build 322 on `SaiyanDenawa`. The physical app was not launched. Manual acceptance:
  re-import the Hobbit folder once, play Chapters 2 and 3, and verify both Lyrics buttons become available automatically.

## Fullscreen local lyrics refresh — version 1.0/build 321 — 2026-08-16

- Build 321 makes `ProjectMFullscreenView` explicitly load the active track through the shared `LyricsStore` when the
  fullscreen cover opens. This ensures the local same-basename `.lrc` scan runs even if the parent Now Playing task has
  not completed. Imported overrides remain first and provider lookup remains fallback.
- Source contracts, strict preflight, signed Release compilation, deep signature verification, and in-place install passed;
  `devicectl` verified version 1.0/build 321 on `SaiyanDenawa`. The physical app was not launched. Manual acceptance is
  to open the visualizer directly for a Hobbit track with a matching adjacent `.lrc` and verify lyrics appear without import.

## Visualizer transport and local audiobook LRC lookup — version 1.0/build 320 — 2026-08-16

- Build 320 keeps Exit, preset actions, and the new previous/play-pause/next controls in the same dismissible
  visualizer HUD. Exit occupies the former play/pause position; transport controls occupy the former Exit position,
  with a bottom seek bar and elapsed/duration labels.
- Local lyrics lookup now checks a local audio track's exact same-basename `.lrc` companion before remote lookup,
  while app-imported overrides remain first. This removes reliance on a stale audiobook-marker presentation state;
  marked audiobook albums therefore discover adjacent LRC files automatically.
- Regression checks, strict simulator and generic-device preflight, signed arm64 Release compilation, and deep signature
  verification passed. Build 320 was installed in place on `SaiyanDenawa` without uninstalling; `devicectl` verified
  version 1.0/build 320. The physical app was not launched. Manual acceptance: reveal the HUD and test Exit, previous,
  play/pause, next, seek, and dismissal; mark an audiobook, start a track with an adjacent `.lrc`, and verify lyrics
  appear without manual import. Known non-blocking warnings remain the no-scheme destination, vendored HLSL parser, and
  AppIntents SSU archive warnings.

## Visualizer opening title and ProjectM safety cap — version 1.0/build 319 — 2026-08-16

- The current source keeps the global ProjectM custom-shape `num_inst` cap at 128 and adds an immediate native
  visualizer lyrics cue. With fullscreen visualizer lyrics enabled, the current track title is shown from playback
  start, yielding immediately if the first synced lyric begins, or for five seconds when lyrics do not start promptly;
  title-only tracks clear after the same five-second window. Lyric lookup, playback, and the renderer loop are unchanged.
- Build 319 passed regression checks, source/build validation, strict simulator and generic-device preflight, signed
  arm64 Release compilation, and deep signature verification. It was installed in place on `SaiyanDenwa` without
  uninstalling; `devicectl` verified bundle `com.briangarcia.meikyo`, version 1.0/build 319. The physical app was not
  launched. Xcode retained the known no-scheme destination, vendored HLSL parser, and AppIntents SSU archive
  warnings; none blocked the build or install. Manual acceptance is to start tracks in the visualizer, verify the
  immediate title and lyric handoff, and compare the shape-heavy low-framerate presets with build 317.

## ProjectM global shape-instance safety budget — version 1.0/build 317 — 2026-08-16

- The current source adds one global engine-level guard in
  `Resonance/ThirdParty/ProjectM/vendor/projectm/libprojectM-4.1.7/src/libprojectM/MilkdropPreset/CustomShape.cpp`:
  `num_inst` is clamped to 128 when each preset is loaded. No individual visualization resource was edited or
  deleted. The reported 50 low-framerate presets all use custom warp shaders, 41 request at least 129 shape
  instances, and none contains per-pixel mesh code; the ProjectM mesh remains 32×24.
- The current checkout remains `/Users/brian/Resonance/Resonance-Alpha-3.7.4` on
  `agent/alpha-3.7.4-source` at source commit `0a34c869f7bec86d1eaf783b9264a1eef3c50711`, with this build-317
  change uncommitted alongside the existing intentional dirty worktree. Project defaults are MeiKyo version 1.0/build
  317.
- This source change is not yet device-performance evidence. The next manual run must use the same archive-rotation
  workload with audio playing and downloads stopped, compare native render windows and low-framerate banishments with
  the prior build, and inspect shape-heavy presets for acceptable visual continuity. If the same IDs remain below the
  threshold, quarantine them from the next catalog instead of editing their files.

## Settings, visualizer HUD, and lyrics persistence — version 1.0/build 316 — 2026-08-16

- The current checkout remains `/Users/brian/Resonance/Resonance-Alpha-3.7.4` on
  `agent/alpha-3.7.4-source` at source commit `0a34c869f7bec86d1eaf783b9264a1eef3c50711`, with the existing
  intentional dirty worktree preserved. Project defaults are MeiKyo version 1.0/build 316.
- Settings is now a non-scrolling category hub. Each category is a full-width single-tap button that pushes its
  dedicated settings page through an explicit navigation destination, so the existing `NavigationStack` provides the
  requested right-to-left push and left-to-right back pop while preserving all existing controls, bindings, pickers,
  alerts, and persistence. The old form-wide tap recognizer that could interfere with row activation is removed.
- Playing now has an explicit Visualizer button using the existing photosensitivity acknowledgment gate. The fullscreen
  visualizer's Exit control is part of the same dismissible HUD as Browse, Favorites, and Banish, rather than a separate
  overlay; the existing double-tap dismissal and renderer lifecycle remain intact.
- The Now Playing lyrics overlay no longer closes when seeking, pausing, or resuming causes the shared lyrics document
  to refresh. It closes through its X control (or an intentional track change/fullscreen transition), preserving the
  lyrics panel while playback controls are used.
- `Tools/ProjectStateCheck.sh --source-only`, `Tools/RegressionChecks.sh`, Swift parsing, `git diff --check`, strict
  simulator/generic-device preflight, signed arm64 Release compilation, and `codesign --verify --deep --strict`
  passed. Known non-blocking output remains the no-scheme destination warning, vendored ProjectM hlslparser warnings,
  and AppIntents SSU artifact archive message.
- The signed `com.briangarcia.meikyo` app was installed in place on `SaiyanDenawa`; read-only `devicectl` verification
  confirms version 1.0/build 316. No uninstall occurred and Codex did not launch the physical app.
- Exact continuation: manually launch MeiKyo on SaiyanDenawa. Tap every Settings category once from both entry points,
  verify the native push/back animation and edge-swipe back, and change a representative setting to confirm persistence.
  From Playing, tap Visualizer, confirm the first-use safety notice when applicable, reveal the HUD, verify Exit is in the
  same HUD as Favorites/Banish/Browse, and confirm both Exit and double-tap dismissal work. Open lyrics over album art,
  seek, pause, and resume; confirm the panel remains until its X is pressed. Also verify artwork-tap visualizer entry,
  playback, and orientation behavior. Do not uninstall first.

## Local metadata scan publication guard — 2026-08-14

- The current checkout remains `/Users/brian/Resonance/Resonance-Alpha-3.7.4` on
  `agent/alpha-3.7.4-source` at source commit `0a34c869f7bec86d1eaf783b9264a1eef3c50711`, with the existing
  intentional dirty worktree preserved. Project defaults are MeiKyo version 1.0/build 313, while the current
  `origin/agent/alpha-3.7.4-source` ref matches that commit.
- `LibraryStore` now generation-gates full scans against targeted download/metadata refreshes and removals. A scan
  that becomes stale is discarded before catalog publication and again after its database write; it records the
  privacy-safe `library.scan.discarded` event. Replacement-download destination and remote-tag behavior are unchanged.
- `Tools/RegressionChecks.sh`, `Tools/ProjectStateCheck.sh --source-only`, `git diff --check`, and strict simulator plus
  generic-device Swift 6 preflight passed. Preflight warnings were the known no-scheme destination, vendored
  hlslparser, and AppIntents SSU archive messages; no build error occurred.
- Read-only `devicectl` state on 2026-08-14 reports `SaiyanDenwa` available and the installed
  `com.briangarcia.meikyo` bundle as version 2.1/build 307, so the current source build 313 is not the installed
  physical artifact. No install or launch was performed.
- Exact continuation: run the named concurrent FLAC metadata-save/full-scan/replacement workload against a matching
  build before claiming runtime acceptance, then update this state with the observed `library.scan.discarded` events
  and final library/database contents.

## MeiKyo local lyrics rescan — version 1.0/build 313 — 2026-08-11

- The affected audiobook could retain an earlier parsed `LyricsDocument` when its sibling `.lrc` file was replaced,
  because `LyricsStore` only reloaded on track/provider identity changes. Replacing the file with corrected timestamps
  therefore appeared to have no effect until another load path, such as a track change or relaunch, occurred.
- `PlayerController` now publishes a monotonic playback-restart identity for explicit starts/resumes and backend
  restarts, including the local gapless restart used by an active seek. `NowPlayingView` asks the shared `LyricsStore`
  to reload once for that identity; the store re-reads the app-private override and eligible local sibling file off the
  main actor, preserves override precedence, and leaves remote tracks on their existing provider/cache path.
- The restart identity is coalesced in the shared store so layered Now Playing views do not duplicate file reads. A
  paused seek is picked up when playback is started again, which is the point at which the new local file is required
  for active-line selection.
- `Tools/RegressionChecks.sh`, `git diff --check`, Swift parsing, strict simulator/generic-device preflight, signed
  arm64 Release compilation, deep strict code-signature verification, and in-place installation passed for
  `com.briangarcia.meikyo`, version 1.0/build 313. The physical app was not launched.
- Exact continuation: replace a local audiobook sibling `.lrc` with visibly different timestamps, pause/resume without
  changing tracks, and seek while playing and paused. Confirm the new active lines are used. Repeat after relaunch,
  confirm imported app-private overrides still win, and verify a remote track does not trigger a local scan. Do not
  uninstall first.

## MeiKyo Now Playing lyrics beta — version 1.0/build 312 — 2026-08-10

- The synced lyrics bubble in Now Playing uses `ScrollViewReader` to keep the active timestamped line centered as
  playback advances. Top and bottom breathing room lets the first and final lines reach the same centered position;
  plain lyrics retain normal scrolling.
- This follow-up presents the lyrics from a centered artwork panel with a 90% opaque background. A
  touch-and-hold on that button opens the system `.lrc` importer. Imported files are parsed and copied into the
  app-private `Application Support/LyricsOverrides` directory, then become available immediately and after relaunch.
- For a locally saved audiobook, `LyricsStore` checks the audio file's parent folder for a case-insensitive `.lrc`
  file with the same basename before trying the configured remote provider. The visualizer continues to consume the
  shared document and does not perform a second lookup.
- The latest build-312 UI pass uses a bounded scale/fade transition for the panel over the album artwork. The panel has
  a maximize button for a full-screen lyrics view and a restore button to return over the artwork; closing either view
  dismisses the lyrics panel.
- `Tools/RegressionChecks.sh`, `git diff --check`, Swift parsing, and strict simulator/generic-device Swift 6
  preflight passed. The signed arm64 Release build passed deep strict code-signature verification for
  `com.briangarcia.meikyo`, `MeiKyo 鳴響`, version 1.0/build 312.
- The signed follow-up was installed in place on `SaiyanDenawa` without uninstalling. `devicectl` readback confirmed
  `com.briangarcia.meikyo`, version 1.0/build 312; the legacy compatibility app remains installed as
  `com.briangarcia.Resonance.saiyandenwa`, version 2.1/build 311. Codex did not launch the physical app. Xcode emitted
  only the existing non-blocking AppIntents SSU archive warning.
- Exact continuation: manually verify a synced lyric popover,
  active-line centering, long-press `.lrc` import and relaunch persistence, audiobook sibling lookup, remote fallback,
  invalid-file handling, track changes, visualizer lyrics, and popover dismissal/reopening. Do not uninstall either
  app first.

## MeiKyo Now Playing lyrics geometry repair — version 1.0/build 312 — 2026-08-11

- The physical screenshot showed the lyrics panel displaced mostly off the left edge, with its Close and Maximize
  controls behind the transport controls. The cause was matching the entire bubble frame from the small Lyrics icon
  inside a leading-aligned three-page artwork pager; the transform could override the intended centered placement.
- `NowPlayingArtworkPager` now places the bubble in an explicit centered overlay constrained to the artwork width,
  limits the panel to the available width, clips overflow to the 260-point artwork region, and gives the pager/panel
  explicit stacking priority. The first geometry repair still left the destination coupled to the always-present Lyrics
  button, so the final repair removed matched geometry entirely; a bounded scale/fade transition now animates the panel
  without allowing the button to control its visibility, final size, or location.
- `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator/generic-device Swift 6 preflight, signed arm64
  Release compilation, and deep strict code-signature verification passed. The signed app was installed in place on
  `SaiyanDenawa`; `devicectl` confirmed `com.briangarcia.meikyo`, version 1.0/build 312. Codex did not launch it.
- Exact continuation: manually open lyrics from Now Playing, confirm the panel is centered over album artwork, tap
  Maximize, Restore, and Close from both states, and verify the transport controls remain separate and responsive.
  Do not uninstall first.

## MeiKyo Now Playing lyrics visibility repair — version 1.0/build 312 — 2026-08-11

- The first geometry repair corrected the panel's frame and stacking but the physical follow-up reported that the panel
  was no longer visible. The remaining cause was the `matchedGeometryEffect` coupling between the always-present Lyrics
  button and the conditional destination bubble; the matched transition could still transform the destination away from
  its intended overlay position.
- `NowPlayingArtworkPager` now presents the lyrics bubble as a normal centered overlay with a bounded scale/fade
  transition. The panel width remains constrained to the artwork region, the pager and bubble retain explicit z-order,
  and the 90% opacity, close/maximize/restore controls, active-line centering, LRC import, and fullscreen behavior are
  unchanged.
- `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator/generic-device Swift 6 preflight, signed arm64
  Release compilation, and deep strict code-signature verification passed. The signed app was installed in place on
  `SaiyanDenawa`; `devicectl` confirmed `com.briangarcia.meikyo`, version 1.0/build 312. Codex did not launch it.
- Exact continuation: manually open lyrics for a track with readable lyrics and confirm the centered panel is visible;
  close it, reopen it, test Maximize and Restore, close from both states, and verify transport controls remain separate.
  Do not uninstall first.

## MeiKyo Now Playing lyrics seek synchronization — version 1.0/build 312 — 2026-08-11

- The seek bar publishes position changes through the shared `PlaybackProgress` object, but the lyrics bubble kept a
  private elapsed value fed by a separate 250 ms timer. This could leave the highlighted line and centered scroll
  position stale after seeking, particularly while paused.
- `NowPlayingLyricsBubble` now observes `PlaybackProgress` directly and derives its active line from the published
  elapsed value. The separate lyric timer and local elapsed snapshot were removed; lyric parsing, playback seeking,
  active-line centering, and fullscreen behavior remain unchanged.
- `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator/generic-device Swift 6 preflight, signed arm64
  Release compilation, and deep strict code-signature verification passed. The signed app was installed in place on
  `SaiyanDenawa`; `devicectl` confirmed `com.briangarcia.meikyo`, version 1.0/build 312. Codex did not launch it.
- Exact continuation: manually open a synced lyric file, seek forward and backward while playing, repeat while paused,
  and confirm the highlighted line and centered lyric position change to the requested timestamp immediately. Do not
  uninstall first.

## MeiKyo audiobook clock/lyrics synchronization — version 1.0/build 312 — 2026-08-11

- A fresh device diagnostics pull showed the affected audiobook using the local gapless backend with synced local
  lyrics. The remaining drift was not a lyrics-store or parser failure: `updateElapsedFromClock()` advanced the
  gapless position by wall time while `AVAudioUnitTimePitch` could play the audiobook at 0.75×–2.0×.
- The gapless clock now multiplies elapsed wall time by the effective audiobook rate. `setPlaybackRate` first captures
  the current media position and then re-anchors the clock at the new rate, preventing a discontinuity when speed is
  changed. Normal music remains at 1×; legacy and remote backends retain their media-clock behavior.
- `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator/generic-device Swift 6 preflight, signed arm64
  Release compilation, and deep strict code-signature verification passed. The signed app was installed in place on
  `SaiyanDenawa`; `devicectl` confirmed `com.briangarcia.meikyo`, version 1.0/build 312. Codex did not launch it.
- Exact continuation: test the audiobook at 1×, 1.25×, and 1.5×. Seek to positions before and after several lyric
  timestamps while playing and paused, then change speed during playback and confirm the highlighted lyric follows the
  audio rather than drifting behind. Do not uninstall first.

## MeiKyo FLAC metadata writer repair — version 1.0/build 312 — 2026-08-10

- Root cause confirmed: `MetadataTagWriter.makeVorbisComments` wrote a vendor length of 9 for the rebranded `MeiKyo`
  vendor string, which is 6 bytes. The following Vorbis-comment count and fields were consequently read three bytes
  out of alignment after a FLAC metadata save, matching the reported numeric/hyphenated album, artist, and title data.
- The writer now stores `vendor.count` beside the actual vendor bytes. `Tools/RegressionChecks.sh` asserts the derived
  length and rejects the stale literal.
- `Tools/RegressionChecks.sh`, `git diff --check`, strict simulator/generic-device preflight, signed arm64 Release
  compilation, and deep strict code-signature verification passed. The signed app was installed in place on
  `SaiyanDenawa`; `devicectl` confirmed `com.briangarcia.meikyo`, version 1.0/build 312. Codex did not launch the app.
- Existing files already saved with the malformed block are not auto-repaired because their original titles cannot be
  recovered safely from the damaged tags. Restore those files from the source library or re-download them before
  retesting metadata edits.
- Exact continuation: manually restore one original `10,000 Days` FLAC, edit only its track number, save, rescan or
  relaunch, and verify with an external tag reader that the title, `Tool` artist, `10,000 Days` album, and track number
  all remain correct. Repeat on several tracks before repairing the remaining copies. Do not uninstall first.

## MeiKyo Now Playing lyrics test build — version 1.0/build 310 — 2026-08-10

- Now Playing and the fullscreen visualizer share one app-level `LyricsStore`. Now Playing loads the configured HTTPS
  lyrics provider for the current track; the visualizer consumes the same cached document rather than starting a
  second provider lookup.
- The Playing controls include a Lyrics button. It is grey and disabled when the provider returns no plain or synced
  lyrics, and gold when readable lyrics exist. Tapping it opens an opaque, scrollable album-art bubble; synchronized
  lines highlight the active timestamped line and refresh at 250 ms only while the bubble is visible.
- `LyricsDocument` now exposes readable-content and display-text helpers. Provider lookup, timing, visualizer lyrics,
  audio, presets, transitions, and renderer lifecycle remain unchanged.
- `Tools/RegressionChecks.sh`, `git diff --check`, shell syntax checks, Swift parsing, and strict simulator/generic-
  device Swift 6 preflight passed. The signed arm64 Release build passed deep strict code-signature verification.
- The app reports `com.briangarcia.meikyo`, `MeiKyo 鳴響`, version 1.0/build 310. It was installed in place on
  `SaiyanDenawa` without uninstalling; `devicectl` readback confirmed build 310. Codex did not launch the physical
  app, so button color, bubble layout, lyrics scrolling, and visualizer-sharing acceptance remain user-run.
- Xcode emitted the existing non-blocking AppIntents SSU archive warning; no build or install error remained.
- Exact continuation: launch MeiKyo manually with a configured lyrics provider. Verify a no-lyrics track shows a grey
  disabled button, a lyrics track shows gold, tapping it opens the opaque bubble over artwork, synced lines advance,
  plain lyrics scroll, and visualizer lyrics continue to work without duplicate requests or UI lockups. Do not
  uninstall the app first.

## MeiKyo lyric-layout test build — version 1.0/build 309 — 2026-08-10

- The native ProjectM lyric mesh now uses an approximately 80%-wide band instead of 68%, giving long synced verses
  more horizontal room while preserving the existing 1536×256 raster, three-row font fit, full vertical sampling,
  timing/provider behavior, entry scale, fade/feedback animation, audio, presets, transitions, and controls.
- `Tools/RegressionChecks.sh`, `git diff --check`, shell syntax checks, and the strict simulator/generic-device
  Swift 6 preflight passed. The signed arm64 Release build passed deep strict code-signature verification.
- The app reports `com.briangarcia.meikyo`, `MeiKyo 鳴響`, version 1.0/build 309. It was installed in place on
  `SaiyanDenawa` without uninstalling; `devicectl` readback confirmed build 309. Codex did not launch the physical
  app, so long-verse layout and interaction acceptance remains user-run.
- The first signed invocation omitted the required explicit Xcode scheme when using a custom DerivedData path; the
  corrected `-scheme Resonance` invocation succeeded. Xcode's existing non-blocking AppIntents SSU archive warning
  remained; no build or install error remained.
- Exact continuation: launch MeiKyo manually, configure/use lyrics, and test previously clipped long verses. Confirm
  three complete visible lyric rows with the final words retained across the wider band, then test controls, favorite,
  visualization transitions, and exit. Do not uninstall the app first.

## Local metadata and replacement-download diagnosis — 2026-08-10

- The latest legacy-bundle diagnostics show successful local metadata writes: album saves report
  `failureCount=0` with all requested files writable, and individual FLAC saves also report success.
- The same diagnostics show explicit file deletion events (`deleted=4`, then another `deleted=4`, then `deleted=10`).
  These are the app’s requested **Delete from iPhone** action, not spontaneous disappearance.
- Replacement downloads use the remote track’s `albumArtist`/`album` to construct the destination folder and download
  fresh server-provided audio. If the remote catalog calls the album `Kolm`, replacement can recreate `Kolm/Kolm` and
  restore the server’s tags, overwriting local edits by design.
- A forced full scan began at 02:48:25 UTC and completed at 02:49:51 UTC while multiple metadata saves completed.
  `scanDocuments` can publish its accumulated `tracks` array after those targeted writes, replacing the newer targeted
  library state with a stale scan result. Foreground activation also intentionally trusts the cached database after
  bootstrap, so external file edits are not automatically reread.
- No source fix was applied during this diagnosis. The next implementation should generation-gate stale scan
  publication, coordinate scans with targeted metadata/download refreshes, surface background-save failures, and
  document that replacement downloads follow remote metadata unless a preserve-local-tags policy is added.

## LRCLIB search-first fallback — legacy compatibility build 311 — 2026-08-09

- Device diagnostics from legacy build 309 confirmed that the provider profile was correct and that the duration
  fallback was active, but Mycelia still ended `lyrics.lookup.completed found=false synced=false` on build 310. The
  user reported the phone album as `Yugen (24 Bit)`; the matcher already normalizes that against LRCLIB’s
  `Yūgen (24 bit)` form, so the album suffix was not itself a mismatch.
- `LyricsService` now derives a search endpoint from a user-configured GET profile named LRCLIB when its endpoint path
  ends in `/get`. It now tries that corresponding `/search` endpoint first, avoiding a burst of near-duplicate
  `/get` requests; if search does not produce a match, the original exact and ±5-second duration sequence remains.
  The search accepts only a result whose normalized title and artist, optional album, and duration match. No LRCLIB
  endpoint is enabled by default; other providers, POST profiles, and current-track-only behavior are unchanged.
- The live search oracle returned one `Mycelia / Kolm / Yūgen (24 bit)` result for the combined metadata query, with
  synced lyrics and duration 534 seconds; that is within five seconds of the phone track’s 529.846-second duration.
- `swiftc -parse Resonance/Services/LyricsService.swift`, `Tools/RegressionChecks.sh`, `git diff --check`, and
  `Tools/ProjectStateCheck.sh --source-only` passed. `Tools/PreflightBuild.sh` passed; its only actionable output was
  the known non-blocking AppIntents SSU archive warning.
- The source was built with temporary legacy-bundle overrides as version 2.1/build 311. The signed app passed deep
  strict code-signature verification and was installed in place on SaiyanDenawa as
  `com.briangarcia.Resonance.saiyandenwa`; the separate `com.briangarcia.meikyo` build 307 remains installed. No
  physical launch was performed.
- Exact continuation: manually launch the legacy-bundle app, play **Mycelia**, and verify synchronized lyrics appear.
  Then test an exact match, a duration-tolerance match, a same-title wrong-artist/album case, a no-match case, and
  provider cancellation/rate limiting.

## Lyrics duration-tolerance follow-up — legacy compatibility build 309 — 2026-08-09

- `LyricsService` now tries the configured provider with the exact rounded track duration first, then sequentially
  retries -1/+1 through -5/+5 seconds when the response is a 404 or contains no usable lyrics. This addresses
  provider-side rounding or encoder-duration differences without changing the provider profile, response parsing,
  cancellation, or in-memory cache behavior.
- The known `Kolm` / `Yugen` / `Mycelia` LRCLIB record demonstrates the failure this covers: the service returns 404
  for the exact 529-second `/api/get` request but returns the record for a nearby duration.
- A live endpoint smoke check reproduced that result on 2026-08-09: duration 529 returned HTTP 404, while duration
  528 returned HTTP 200 with LRCLIB record 37666721.
- `swiftc -parse Resonance/Services/LyricsService.swift`, `Tools/RegressionChecks.sh`, `Tools/ProjectStateCheck.sh
  --source-only`, `git diff --check`, and `Tools/PreflightBuild.sh` passed. The preflight log is
  `/Users/brian/Resonance/Resonance-Alpha-3.7.4/preflight-lyrics-duration-tolerance.log`.
- The source was built with temporary overrides `PRODUCT_BUNDLE_IDENTIFIER=com.briangarcia.Resonance.saiyandenwa`,
  `MARKETING_VERSION=2.1`, and `CURRENT_PROJECT_VERSION=309` so it replaced the old Resonance app identity without
  changing the public MeiKyo project defaults. The signed app passed deep strict code-signature verification and was
  installed in place on SaiyanDenawa without uninstalling or launching. `devicectl` verified the legacy bundle at
  version 2.1/build 309; the separate MeiKyo bundle remains installed at build 307.
- The already-uploaded MeiKyo 1.0/build 308 App Store archive does not contain this change. Physical runtime lyric
  acceptance remains pending.
- Exact continuation: manually play a previously failing Kolm track and verify synced lyrics appear. Then test an
  exact-duration match, a ±1–5-second match, a no-match track, cancellation during lookup, and a provider rate-limit
  response.

## MeiKyo full release — version 1.0/build 308 — 2026-08-09

- Settings renames **Prototype Status** to **App Feature List**. The existing feature inventory remains intact, while
  the prototype stage-completion label, percentage, progress bar, and prototype-coverage disclaimer were removed.
  The Settings version description is now the plain marketing/build value rather than a `Beta` label.
- External API User-Agent defaults now identify the release as `MeiKyo/1.0`; public telemetry remains compiled out.
- `Tools/RegressionChecks.sh` passed with the project defaults at marketing version 1.0 and build 308. The strict
  simulator and generic-device preflight also passed with Swift 6 strict-concurrency and warnings-as-errors settings.
- The signed archive `/Users/brian/Downloads/MeiKyo-1.0-build-308-AppStore.xcarchive` reports bundle
  `com.briangarcia.meikyo`, display name `MeiKyo 鳴響`, product name `MeiKyo`, `CFBundlePackageType = APPL`, version
  1.0/build 308, and iOS 17.0 minimum. Deep strict code-signature verification passed.
- Xcode exported and uploaded the archive with automatic App Store signing. App Store Connect reported `Upload
  succeeded` and that the package is processing. No physical-device installation or launch was performed.
- The verified Debug simulator bundle was installed and launched on the newer available iPhone 17 Pro Max
  simulator (`9C36F09D-F9B0-4C48-B09D-17F41A32FEE5`). The app reported MeiKyo 鳴響, version 1.0/build 308, and a
  screenshot confirmed the running Library surface. This is simulator evidence only; no physical device was changed.
- For App Store Connect's 6.5-inch screenshot class, a new iPhone 14 Plus simulator was created and launched
  (`924133FD-B515-418F-993A-A497DBD10961`). It runs MeiKyo 1.0/build 308 and produces the accepted portrait size
  1284×2778. The current capture shows the first-use privacy sheet; dismiss the simulator notification banner before
  using captures as store screenshots.
- The first archive attempt failed only because Xcode's default DerivedData path made a generated projectM object
  filename exceed the filesystem path limit. Repeating the same archive with `/tmp/meikyo-308-dd` as the explicit
  DerivedData path succeeded. Existing vendored projectM/hlslparser warnings and the non-blocking AppIntents SSU
  artifact message did not prevent validation or upload.
- Exact continuation point: wait for Apple processing to finish, confirm version 1.0/build 308 is selectable in the
  MeiKyo App Store Connect record, then complete export-compliance, metadata, screenshots, privacy, and App Review
  information before submitting the release. Manually test the App Feature List and first-use/privacy/About flow on a
  device or simulator before submission.

## MeiKyo App Store Connect upload — build 307 — 2026-08-09

- The explicit App ID `com.briangarcia.meikyo` and the App Store Connect app record were created for the public
  **MeiKyo 鳴響** identity. Xcode automatic signing now persists development team `98CWMFS26R` and automatic
  provisioning at the target and Debug/Release configuration levels.
- The first App Store Connect upload was rejected before delivery because the generated application plist omitted
  `CFBundlePackageType`. The source plist now explicitly contains `CFBundlePackageType = APPL`.
- The corrected Release archive `/Users/brian/Downloads/MeiKyo-2.1-build-307-AppStore-v2.xcarchive` passed plist
  validation and deep strict code-signature verification. Xcode exported with `method = app-store-connect`,
  `destination = upload`, and automatic signing; App Store Connect accepted the package and reported that it is
  processing. No phone installation or launch was performed.
- Known non-blocking warnings during the build were the existing empty supported-platforms destination warning and
  vendored projectM/hlslparser format/deprecated-`sprintf` warnings. They did not block the archive or upload.
- Next continuation point: wait for App Store Connect processing, answer export-compliance questions if presented,
  select the processed build under TestFlight, and complete the remaining app metadata before any review submission.

## MeiKyo 鳴響 product identity and bundle change — build 307 — 2026-08-09

- The public app identity is now **MeiKyo 鳴響** with bundle identifier `com.briangarcia.meikyo` and product name
  `MeiKyo`. The repository, Xcode project/target name, source namespace, compatibility keys, diagnostic filenames,
  server protocols, and historical records remain Project Resonance intentionally.
- Visible app branding now uses MeiKyo in the launch metadata, permission explanations, privacy-consent sheet, About
  section, Settings warnings, App Intents, artwork notices, and user-facing accessibility/status text. External API
  User-Agent/client identification now uses MeiKyo while retaining the Resonance GitHub project URL.
- Build 307 is the first source build with the new identity and preserves the public no-telemetry behavior. The phone
  remains on the prior bundle `com.briangarcia.Resonance.saiyandenwa` build 305; no reinstallation or launch was done.
  Because the bundle identifier changed, the next MeiKyo install is a new app identity rather than an in-place update.
- Source-contract regression checks passed after the rename. Strict simulator/generic-device preflight, signed
  archives, and App Store Connect upload validation passed for bundle `com.briangarcia.meikyo`.

## Builds 305/306 privacy consent, About information, and telemetry split — 2026-08-09

- Settings now ends with an About category describing Resonance, the projectM/MilkDrop visualizer, LGPL-2.1 and
  preset licensing context, network services, and the public privacy-policy URL.
- A non-dismissible first-use privacy-policy sheet requires the user to open/review the policy and check an
  acknowledgment before **Agree and Continue** becomes available. Active app refresh work waits for that consent;
  later launches do not repeat the sheet.
- The telemetry test build uses the `RESONANCE_TELEMETRY` compilation condition and the private bearer-token build
  setting. Public builds omit that condition, cannot submit telemetry, hide the telemetry setting, and use a privacy
  manifest without collected performance data. The selector keeps the internal manifest accurate for test builds.
- Build 305 was archived, signed, installed in place on SaiyanDenawa, and verified as version 2.1/build 305. Build 306
  was archived and verified as version 2.1/build 306 with an empty telemetry token and no public performance-data
  declaration. Both archives passed deep strict code-signature verification. Neither build was launched by Codex.
- Manual continuation: launch build 305 on the phone, verify the first-use consent sheet, Settings → About, and the
  internal telemetry control. The public build remains saved for later distribution signing and was not installed.

Artifacts:

- `/Users/brian/Downloads/Resonance-2.1-build-305-telemetry-test.xcarchive`
- `/Users/brian/Downloads/Resonance-2.1-build-306-app-store-final.xcarchive`

## Build 304 persistent-folder access fix — 2026-08-09

- Build 303 rejected a valid Files folder because `configurePersistentMusicFolder` called `standardizedFileURL` before
  `startAccessingSecurityScopedResource()`. Build 304 preserves the exact picker URL and bookmark-resolved URL for
  security-scoped access, coordination, bookmark creation, and active-root operations; standardized paths are used
  only for comparisons.
- Strict simulator/generic-device preflight, signed arm64 Release compilation, and deep strict code-signature
  verification passed. Build 304 was installed in place on SaiyanDenawa as version 2.1/build 304 without launch.
- Exact manual test: choose `On My iPhone → Music` outside Resonance’s own app folder, confirm the persistent-folder
  connection and migration, then test scans, playback, imports, downloads, metadata/artwork writes, removal, and
  relaunch. iCloud Drive and delete/reinstall recovery remain separate user-run tests.

## Build 303 coordinated external-folder access — 2026-08-09

- `ExternalFileCoordinator.swift` wraps external-folder reads and writes with `NSFileCoordinator`. Library migration,
  user imports, inventory scans, metadata/artwork tag writes, remote download finalization, duplicate checks, and
  file deletion now arbitrate with Files, iCloud Drive, and other File Provider implementations.
- Operations remain off the main actor where they were already background work; the active security-scoped bookmark
  remains held for the selected persistent folder. App-container settings, databases, and artwork sidecars remain
  internal app data and are not coordinated with the user-owned folder.
- Build 303 source and strict simulator/generic-device preflight passed. Signed arm64 Release compilation and deep
  strict code-signature verification passed, and build 303 was installed in place on SaiyanDenwa as version 2.1/build
  303 without launch. The full regression script still stops at the unrelated existing Streaming `.frame(width: 24)`
  assertion. User-run external-provider/reinstall acceptance is the continuation point.

## Build 302 persistent local-library storage — 2026-08-09

- Settings adds **Music Library Storage** with a Files-folder picker. The selected user-owned folder becomes the local
  library root for scans, imports, remote downloads, direct metadata/artwork writes, and file-removal actions.
- Selecting a persistent folder copies the current app-container `Resonance Music` contents into it without deleting
  the original, preserving all existing subfolders and giving the user a recoverable migration path. The Finder
  File Sharing folder is now labeled legacy temporary storage because iOS deletes the app container when Resonance is
  deleted.
- The iOS bookmark is stored in Keychain and resolved at launch; the app maintains its security-scoped access while
  the selected folder is active. If iOS invalidates the authorization, Settings provides the same folder picker again.
- Build 302 has not been installed on the physical phone. The source implementation passed Swift 6 parsing, plist
  checks, strict simulator/generic-device preflight, signed arm64 Release compilation, and deep strict code-signature
  verification. Manual persistent-folder, reinstall, download, metadata, and removal acceptance remain required.

## Build 301 lyrics-provider QR setup — 2026-08-09

- Settings now places a QR scanner beside **Enable user-configured lyrics service**. Scanning a version-1
  `resonance.lyrics.provider` JSON profile fills the enabled state, service name, HTTPS endpoint, GET/POST JSON choice,
  JSON/LRC response format, title/artist/album/duration parameter names, plain/synchronized response paths,
  authorization mode/name/token, and User-Agent. The token continues through the existing Keychain-backed setting and
  is not logged.
- The profile is rejected unless its type/version are recognized, the endpoint is HTTPS with a host, enum values are
  valid, JSON response paths are present for JSON providers, and required authorization fields are complete.
- LRCLIB profile example:

  ```json
  {"type":"resonance.lyrics.provider","version":1,"enabled":true,"name":"LRCLIB","endpoint":"https://lrclib.net/api/get","requestMethod":"get","responseFormat":"json","titleParameter":"track_name","artistParameter":"artist_name","albumParameter":"album_name","durationParameter":"duration","plainResponsePath":"plainLyrics","syncedResponsePath":"syncedLyrics","authorizationMode":"none","authorizationName":"","token":"","userAgent":"Resonance/2.1 (https://github.com/thnikkaman/Resonance)"}
  ```

- Focused source assertions, `git diff --check`, plist validation, strict simulator and generic-device preflight,
  signed arm64 Release build 2.1/build 301, and deep strict code-signature verification passed. The phone remains on
  build 300; build 301 was not installed or launched.

## Build 300 visualizer-exit crash fix — 2026-08-09

- `ProjectMFullscreenGLView.Coordinator.stop()` now detaches the FPS and low-FPS SwiftUI callbacks before native
  teardown and calls `resetFPSCounter(notify: false)`. Exiting fullscreen therefore cannot write `@State` during
  `UIViewRepresentable.dismantleUIView`; active rendering still receives the once-per-second FPS updates.
- Focused source assertions, `git diff --check`, plist validation, strict simulator and generic-device preflight, signed
  arm64 Release compilation, deep strict code-signature verification, and in-place installation passed. Build 300 is
  installed on SaiyanDenawa as `com.briangarcia.Resonance.saiyandenwa`, version 2.1/build 300; the app was not launched.
- The full regression script still stops at the unrelated existing `preservingArtworkOverride` assertion. Physical exit,
  reopen, and FPS-counter runtime acceptance remain the next manual test.

## Build 299 visualizer-exit crash diagnosis — 2026-08-09

- Fresh `systemCrashLogs` from SaiyanDenawa contain matching Resonance `SIGABRT` crashes for build 298 at 09:57:40
  and build 299 at 10:13:40. Both fault on the main thread in Swift exclusivity enforcement:
  `State.wrappedValue.setter` → the `ProjectMFullscreenView.body` FPS callback closure →
  `ProjectMFullscreenGLView.Coordinator.stop()` → `UIViewRepresentable.dismantleUIView`.
- The current source path is `ProjectMFullscreenView.swift`: the FPS callback writes `displayedFPS`, while
  `Coordinator.stop()` calls `resetFPSCounter(notify: true)`, which invokes that callback with `nil` during SwiftUI
  view-graph destruction. This is a SwiftUI state mutation during teardown, not an OpenGL, audio, telemetry, or
  bearer-token failure.
- The app diagnostics show orderly native renderer teardown immediately before the process restart:
  `projectm.display.stop` → `projectm.native.destroy`. The targeted crash evidence is under
  `diagnostics/build299-system-crashes/` and the fresh app log is `diagnostics/Resonance-Diagnostics-build299-exit.log`.
- No source change or reinstall was performed during this diagnosis. The next fix must prevent the teardown path from
  notifying the SwiftUI FPS state after the view has begun dismantling, while preserving the counter’s once-per-second
  updates during active rendering.

## Visualizer telemetry, FPS counter, and first-use safety gate — build 299 — 2026-08-09

- Settings → Visualizer now offers **Share anonymous visualizer diagnostics**, disabled by default. When enabled,
  the app posts one bounded JSON event at a time to `https://music.koolkidz.us/resonance/telemetry/events`.
- The deployed API contract is one JSON event per `POST`, with `eventId`, `presetId`, `visualization`,
  `banishmentReason`, `fps`, `frameGapMilliseconds`, `appBuild`, `osMajor`, and `occurredAt`; it requires the server
  bearer token supplied through the private `VISUALIZER_TELEMETRY_BEARER_TOKEN` build setting and returns 202 on
  persistence. No track names, lyrics, credentials, configured server URLs, account/device identifiers, or audio are
  included. The server stores no IP address or forwarded headers according to the updated server handoff.
- `VisualizerTelemetryService` is an actor with a bounded in-memory queue. The enqueue is scheduled only after the
  existing automatic low-framerate banishment boundary; URLSession work never runs in the display callback or blocks
  controls, rendering, audio, downloads, or preset selection. Manual banishment is not submitted. Each event keeps a
  stable UUID across retries for the server’s `INSERT OR IGNORE` idempotency behavior; builds without a provisioned
  bearer token silently skip upload.
- `Resonance/PrivacyInfo.xcprivacy` now declares opt-in performance data collected for App Functionality, not linked to
  a user and not used for tracking. The App Store questionnaire and privacy-policy draft describe the new destination
  and remain conditional on confirming the server’s retention and access practices.
- Settings also offers **Show FPS counter**, disabled by default. The fullscreen renderer counts presented frames in a
  one-second window and publishes only one rounded number per second to a plain, borderless upper-right text overlay;
  it does not publish per-frame SwiftUI state or display response/frame-time metrics.
- The first attempt to open fullscreen ProjectM now presents a non-dismissible safety sheet with a checkbox covering
  photosensitivity/seizure risks and stop-use symptoms. Continue is disabled until the user checks the acknowledgment;
  Cancel leaves the visualizer closed. The acknowledgment is persisted in AppStorage and the renderer does not start
  before the user continues.
- Build 298 was the tokenless baseline. Build 299 is the private token-provisioned follow-up; it passed signed
  validation and was installed in place on SaiyanDenawa as `com.briangarcia.Resonance.saiyandenwa`, version 2.1/build
  299. The app was not launched.

## User-configured lyrics and Visualizer Settings — build 294 — 2026-08-09

- The active lyrics implementation no longer contains or calls a built-in LRCLIB endpoint. A fresh install has the
  provider disabled, and fullscreen lyrics remain inactive until the user enables and completes a provider profile.
- Settings now supports a user-configured HTTPS lyrics service with GET or POST/JSON requests, configurable title,
  artist, album, and duration field names, plain LRC/text or JSON responses, dot-separated JSON response paths, and
  no, bearer, custom-header, or query-parameter authorization. The optional API token is stored in the Keychain and
  is never written to diagnostics or source-controlled documentation. This supports documented providers with these
  interfaces; OAuth, signed requests, proprietary SDKs, and other provider-specific protocols still need an adapter.
- ProjectM lyric loading consumes the configured provider through `AppSettings`; disabling or clearing the provider
  prevents network work and clears the current in-memory lyric document. Existing native MilkDrop rendering and
  visualizer controls remain unchanged.
- Settings places the new Visualizer category exactly between Finder File Sharing and Reported Errors. It exposes the
  persisted ProjectM/MilkDrop lyrics, auto-cycle, shuffle, and frame-diagnostics controls and documents staged,
  one-at-a-time catalog loading, low-framerate auto-banish, and privacy-safe manual/automatic diagnostics.
- Prototype Status now lists the complete 9,795-entry catalog, staged loading, rotation, favorites/banishment,
  low-framerate auto-banish, native synchronized lyrics, configurable lyrics providers, and visualizer diagnostics.
- Validation passed focused source assertions, Swift 6 parsing, `git diff --check`, ProjectStateCheck, strict
  simulator and generic-device preflight, signed arm64 Release build 2.1/build 294, bundle identity inspection,
  active-endpoint inspection, and deep strict code-signature verification. Xcode emitted the existing vendored
  hlslparser warnings and non-blocking AppIntents SSU archive warning. The full regression script still stops at
  the unrelated existing `preservingArtworkOverride` assertion. Build 294 was installed in place on SaiyanDenwa as
  `com.briangarcia.Resonance.saiyandenwa`, version 2.1/build 294; the app was not launched.

## First-use MusicBrainz artwork notice — 2026-08-09

- The first manual opening of Online Artwork Search now presents an OK-only notice before any MusicBrainz or Cover Art
  Archive request begins. The acknowledgment persists in `AppSettings` and the existing search/download flow then
  continues unchanged; later manual searches do not repeat the notice.
- The notice identifies MusicBrainz as the metadata source and Cover Art Archive as the image source; explains the
  meaningful User-Agent and one-request-per-second requirements, MusicBrainz core/supplementary licenses, commercial
  use caveat, provider network disclosure, and the user’s responsibility for artwork rights.
- Automatic Streaming artwork fallback remains unchanged and does not present an interruptive alert.
- Source build is 2.1/293. This is a product disclosure, not a provider contract or legal opinion.

## Streaming private-use warning — 2026-08-09

- Settings → Streaming Library now displays a prominent legal-use notice stating that Streaming is intended only for
  private, non-commercial use with music the user lawfully purchased or otherwise lawfully acquired and is legally
  entitled to access, play, and stream.
- The notice assigns responsibility for required licenses, permissions, server content, and compliance with applicable
  law to the user; it does not grant content rights or change streaming behavior, server validation, credentials, or
  download behavior.
- Source build is 2.1/292. This is product warning language, not a legal opinion or substitute for publisher counsel.

## HTTPS-only remote servers — 2026-08-09

- Configured Navidrome/Subsonic and Resonance Manifest servers now require HTTPS. Bare hostnames are normalized to
  `https://`; explicit `http://` input is rejected in typed settings and QR configuration.
- Generated manifest, stream, artwork, API, playback, and download URLs are independently checked so a server response
  cannot downgrade a remote request to HTTP. Existing cached manifest entries are sanitized on restore.
- The global `NSAllowsArbitraryLoads` and local-network ATS exceptions were removed from `Resonance/Info.plist`.
  `NSLocalNetworkUsageDescription` remains because the app still explains its configured server access to the user.
- The tested review endpoint is `https://music.koolkidz.us`. The included development companion server remains HTTP-only
  and is not a valid endpoint for this HTTPS-only app unless placed behind a TLS reverse proxy.
- Current review-network topology is Caddy HTTPS at `music.koolkidz.us` forwarding privately to Navidrome at
  `192.168.1.7:4533`; FortiWiFi has no public VIP or WAN policy for port 4533. The live Navidrome binding supersedes
  the older `0.0.0.0` memory note.
- Focused HTTPS contract, `git diff --check`, strict simulator/generic-device preflight, signed Release build 2.1/291,
  compiled ATS inspection, and deep code-signature verification passed. The user reports physical-device acceptance:
  `http://` is rejected and `music.koolkidz.us` works over HTTPS. The installed build identity was not independently
  verified in this acceptance report.

## Build 290 lyric crop follow-up — 2026-08-09

- The supplied phone screenshots showed long synced lyric lines wrapping to a third row while the native MilkDrop
  lyric mesh sampled only the center 75% of its raster (`VerticalClip = 0.75f`). The lyric service and rasterizer still
  contained the final words; the mesh discarded the lower wrapped row.
- The current source changes only `MilkdropText.cpp`'s vertical texture coverage to `1.0f`, preserving the existing
  1536×256 raster, font fitting, timing, animation warp, feedback burn, preset rendering, audio, and lyrics parsing.
- The two supplied examples are the behavior oracle: the previously absent final words must appear after the change.
  No phone install or launch was performed; physical acceptance remains the user's test.
- The equivalent workload manifest and proof are under
  `/Users/brian/Resonance/Resonance-Alpha-3.7.4/evidence/projectm-lyrics-last-word-round-12`.

## App Store readiness documentation — 2026-08-08

- Added `Resonance/PrivacyInfo.xcprivacy` to the Resonance target resources. It declares the required-reason API
  categories used by the current app: app-container file timestamps, elapsed-time/system boot-time timing, and
  app-only UserDefaults. Tracking is declared false; collected-data declarations remain a separate App Store
  Connect decision based on remote-server ownership and retention.
- Added `Docs/PRIVACY-POLICY.md`, `Docs/APP-PRIVACY-QUESTIONNAIRE.md`, and
  `Docs/APP-REVIEW-SERVER-SETUP.md`. They contain no credentials, authenticated URLs, private music, or signing
  material. The policy is a publication draft with placeholders for the publisher, contact, deletion procedure, and
  provider-rights decisions.
- This pass intentionally changed no ATS exceptions, Finder file-sharing keys, remote endpoints, credential storage,
  lyrics/artwork behavior, ProjectM behavior, playback behavior, or device state. Public review access must use
  HTTPS at `music.koolkidz.com` and must not require Tailscale membership.
- Source checkout: `agent/alpha-3.7.4-source`, project default `2.1/291`, Xcode 26.6 / iOS SDK 26.5. Physical-device
  launch and runtime acceptance were not performed for this documentation change.

## Provider policy and iTunes removal — 2026-08-08

- The active online artwork implementation now uses MusicBrainz release-group metadata and Cover Art Archive images
  only. The iTunes Search API request code, response models, source label, and current settings disclosure were
  removed. Historical README entries retain their original release notes and are not active provider behavior.
- MusicBrainz API compliance now includes a meaningful `Resonance/2.1` User-Agent with the project URL and an actor
  gate that serializes MusicBrainz requests to no more than one call per second across concurrent artwork searches.
- LRCLIB requests identify Resonance with a project URL and retry one `429` response only after honoring its numeric
  `Retry-After` value. Lyrics lookup remains one current-track request at a time and does not scan the library.
- Current provider decision: LRCLIB exposes an open, no-key API but its published API documentation does not grant a
  clear commercial lyric-content license; MusicBrainz says non-commercial API use is free but commercial use requires
  its commercial plans or contact, and MusicBrainz supplementary data is CC BY-NC-SA 3.0; Cover Art Archive says use
  its images at the user’s own risk and respect artist/label rights. These are release-gating legal/terms decisions,
  not claims that public endpoints license all returned content.

## Current ProjectM lyric horizontal-fit repair — build 290 source

- Build 290 widens the lyric raster canvas from 1024 to 1536 pixels and the native display band from `0.44` to
  `0.68`, preserving a controlled size below the original title mesh. The MilkDrop entry scale is capped at `1.0`
  so the first lyric animation cannot move the fitted final word off-screen.
- The existing full 9,795-entry staged catalog remains unchanged: its background actor owns the index and fullscreen
  state retains only the focused fixtures plus one active archive preset.
- Build 290 passed strict simulator/generic-device preflight, signed arm64 Release compilation, and deep strict
  signature verification. The artifact is ready for an explicitly requested in-place phone install; Codex did not
  install or launch it.
- Banish telemetry remains a planned follow-up: current logs distinguish manual and automatic events but use unstable
  process hashes instead of recoverable preset IDs.
- Evidence: `/Users/brian/Resonance/Resonance-Alpha-3.7.4/evidence/projectm-lyrics-horizontal-round-11` and
  `/Users/brian/Resonance/Resonance-Alpha-3.7.4/signed-projectm-lyrics-horizontal-device-290.log`.

## Current ProjectM full-catalog staged rotation — build 289 in place

- The first build-289 catalog implementation was rejected because all 9,795 archive entries were attached to live
  fullscreen state; physical testing reported the old lock returning and the log showed repeated 100–190 ms gaps.
- The completed implementation keeps the full 9,795-entry index in `ProjectMPresetCatalogStore`, a background actor.
  The fullscreen view retains only the focused startup fixtures and the one currently selected archive item. Every
  automatic or swipe advance asks the actor for one next preset; projectM loads only that item, and archive changes
  remain hard cuts.
- Browse uses the same actor-owned catalog and no longer performs a second archive scan. The native lyric mesh remains
  half-width (`0.88` → `0.44`) in `MilkdropText.cpp`.
- Strict simulator and generic-device preflight, signed arm64 Release compilation, deep strict signature verification,
  in-place installation, and `devicectl` verification passed for Resonance `2.1/289` on SaiyanDenawa. Codex did not
  launch the physical app. The full regression script still stops at its unrelated existing artwork assertion.
- Physical continuation: launch the installed build and confirm automatic rotation reaches archive presets, controls/
  Favorite remain responsive, lyric text is half-size, and Browse still reports/searches the complete catalog. Pull
  fresh credential-free diagnostics after the run.
- Evidence: `/Users/brian/Resonance/Resonance-Alpha-3.7.4/signed-staged-full-catalog-device-289.log` and
  `/Users/brian/Resonance/Resonance-Alpha-3.7.4/preflight-staged-full-catalog.log`.

## Current ProjectM standalone-parity catalog repair — build 288

- Fresh build-287 physical diagnostics showed Resonance still rotating full Cream of the Crop preset paths, unlike
  standalone ProjectMD build 42, which the user reports is flawless after narrowing live rotation to ten focused
  MilkDrop3 fixtures.
- The build-287 log contained 84 `projectm.frame.stall` events with 183.4 ms p50 and 445.4 ms p95 gaps. The selected
  source lever is to return Resonance's focused fixture list directly and stop enumerating the 9,795 additional native
  presets in the ordinary fullscreen path.
- Build 288 passed strict simulator and generic-device preflight, signed arm64 Release compilation, deep strict
  signature verification, and in-place installation. `devicectl` verified Resonance `2.1/288` alongside ProjectMD
  `0.2.0/42`. No ProjectM renderer, audio, lyrics, download, or persistence code was otherwise changed. Physical
  device acceptance remains required.

## Current ProjectM main-run-loop budget repair — build 287 installed

- The build-286 GLKView framebuffer refresh hypothesis is disproven. After the user tested build 286 with downloads
  stopped and music paused, the fresh diagnostics contained no new `projectm.frame.gl_error`, framebuffer-preexisting,
  or incomplete-target events and the interaction behavior was unchanged.
- The confirmed common cause remains synchronous ProjectM rendering from `glkView(_:drawIn:)` on the main run loop.
  Normal frames measured approximately 23–26 ms at the prior 0.75 drawable scale, while pathological presets in the
  earlier logs blocked the run loop for approximately 183–400 ms. That explains the apparent lock during controls,
  favorites, and preset transitions without requiring audio or downloads.
- Build 287 keeps a fixed 0.5 drawable scale to bound ProjectM's pixel workload and stops auto-banish from tearing down
  and recreating the GLKView/bridge during a low-FPS decision. Preset changes now stay within the existing renderer
  lifecycle, reducing interaction-time lifecycle churn while preserving the audio and lyrics paths.
- Swift 6 simulator and generic-device preflight, signed arm64 Release compilation, deep code-signature verification,
  and in-place installation passed. `devicectl` verified Resonance `2.1` / build `287` on SaiyanDenawa. Codex did not
  launch the physical app.
- Exact continuation point: manually open ProjectM on build 287 with downloads stopped and music paused. Reveal/hide
  controls repeatedly, tap Favorite, switch presets several times, use Banish, and dismiss/reopen fullscreen. Report
  whether controls respond immediately and whether the visualization remains fluid. Retrieve a fresh diagnostics log
  after the run so render windows and frame stalls can be compared against build 286.

## Current common ProjectM hot-path repair — build 286 reinstalled

- Physical testing of the reinstalled build 286 reproduced the lockup immediately after the fullscreen controls
  appeared. The latest log shows normal ProjectM timing immediately before `projectm.controls.toggle`, then no later
  display-window records in the hung interval; the earlier lyric-observer repair was therefore insufficient.
- The common Resonance-only cause is the PCM staging boundary: Resonance drained the entire pending audio backlog into
  `projectm_pcm_add_float` on each main-thread render, while standalone ProjectMD submits one bounded 480-frame
  visualization window. Backlog size could therefore increase render cost, heat the phone, starve SwiftUI controls,
  and collapse the visualizer into 2–5 FPS.
- The source repair keeps the bounded ring for recent audio but discards stale samples before each render and submits
  at most the same 480-frame window as ProjectMD. Playback audio, queue behavior, and ProjectM visual quality inputs
  remain unchanged; only stale visualization backlog is discarded.
- The bounded-PCM source was rebuilt, deep-signature verified, and installed in place as Resonance 2.1/build 286 on
  SaiyanDenawa. The app was not launched by Codex. The continuation point is a no-download manual test of heat,
  continuous frame rate, controls, preset switching, and dismissal, followed by a fresh diagnostics pull.

## Current no-download ProjectM control-lock repair — build 286 reinstalled

- The latest no-download device log showed ProjectM rendering near its normal cadence during control use and preset
  switches: approximately 6–18 ms render times, 120-frame windows, and no sustained frame gaps. This rules out the
  native renderer or preset shader as the primary cause of the interaction lockup in that reproduction.
- Resonance still embedded a zero-size `ProjectMLyricsFeedHost` that observed `PlaybackProgress` every 120 ms. That
  high-frequency SwiftUI observation is not present in standalone ProjectMD and can compete with the fullscreen
  controls and preset handoff on the main run loop.
- The source repair removes that `PlaybackProgress` observation and anchors lyric timing from `PlayerController` on a
  250 ms main timer; `ProjectMLyricsFeed` continues to interpolate between anchors. Playback, audio submission,
  ProjectM rendering, preset loading, and download transfer behavior are unchanged.
- Strict simulator and generic-device Swift 6 preflight, signed arm64 Release compilation, deep code-signature
  verification, and in-place installation passed after the repair. `devicectl` verified Resonance `2.1` / build `286`
  on SaiyanDenawa. Codex did not launch the physical app. The continuation point is manual no-download testing of
  control reveal/hide, lyrics, playback, preset switches, and dismissal on SaiyanDenawa.

## Current ProjectM/download progress isolation repair — build 286

- Current working source is Resonance Beta `2.1` / build `286` on `agent/alpha-3.7.4-source`; committed rollback point
  `0a34c869f7bec86d1eaf783b9264a1eef3c50711` and the intentional uncommitted ProjectM/build-283–285 work remain
  preserved.
- Fresh build-285 device diagnostics showed 23 `projectm.frame.stall` events in the latest reproduction with a 403.8 ms
  median gap and 394.8–481.6 ms range. The same log showed inexpensive native render/lyric work and active background
  downloads, proving display-link starvation rather than a 400 ms ProjectM render cost.
- Build 285 successfully reduced 10,745 raw background progress callbacks to 767 publications across the available
  log, but each accepted publication still changed multiple `RemoteDownloadManager` values and rewrote the complete
  `itemProgress` dictionary and `downloadQueue` array on `@MainActor`.
- Build 286 applies one lever: byte progress is published through `RemoteDownloadLiveProgress`, while the manager's full
  queue collections publish only at track-state boundaries. The compact banner and expanded active row consume the
  narrow publisher and retain the existing 400 ms visible cadence.
- Network requests and bytes, one-file background concurrency, stable IDs and queue order, cancellation, requeue,
  resume, replacement decisions, persistence, completed-file handling, metadata parsing, deferred library refresh,
  playback, ProjectM quality, audio submission, lyrics, and transitions are unchanged.
- Equivalent workload manifests and ranked opportunities are under
  `/Users/brian/Resonance/Resonance-Alpha-3.7.4/performance-evidence/background-download-projectm-round-07`.
- Focused contracts, Swift parsing, `git diff --check`, workload equivalence, strict Swift 6 simulator and generic-device
  preflight, signed arm64 Release compilation, and deep strict code-signature verification passed. The full regression
  script reaches the unrelated existing Streaming alphabet assertion at line 196. Existing vendored hlslparser warnings
  and the non-blocking AppIntents SSU archive message remain.
- Build 286 installed in place on SaiyanDenawa. `devicectl` verified bundle
  `com.briangarcia.Resonance.saiyandenwa`, version `2.1`, build `286`. Codex did not launch the physical app.
- Exact continuation point: manually launch build 286 while the same large local-LAN batch is downloading. Keep the
  queue collapsed, open ProjectM for at least 20 seconds, and confirm normal interaction and frame rate. Then close
  ProjectM, expand the queue, verify byte progress and the active row advance, and test one cancel/requeue. If ProjectM
  still stalls, retrieve the fresh diagnostics before another code change so completion-boundary work can be measured
  separately.

## Current background-download energy repair — build 285

- Current working source is Resonance Beta `2.1` / build `285` on `agent/alpha-3.7.4-source`, with committed rollback
  point `0a34c869f7bec86d1eaf783b9264a1eef3c50711` and intentional uncommitted ProjectM/build-284 work preserved.
- The phone preference snapshot confirmed `experimentalBackgroundDownloads=true`. That code path processed every
  URLSession byte-progress callback by decoding the persisted task-record JSON, posting NotificationCenter work to the
  main queue, and mutating multiple `@Published` download values. The foreground path already limited equivalent UI
  publication to once per 400 ms.
- Build 285 applies that same 400 ms gate in the background delegate before record decoding, NotificationCenter, the
  main actor, or SwiftUI. It reads the UUID already stored in `URLSessionTask.taskDescription`, always permits final
  progress, and clears per-task counters after completion or failure.
- One credential-free `download.background_progress.summary` event per file records only callback and publication
  counts. It provides direct phone-side evidence that redundant callbacks were discarded without verbose diagnostics.
- Equivalent before/after workload manifests, opportunity scoring, and proof notes are under
  `/Users/brian/Resonance/Resonance-Alpha-3.7.4/evidence/background-download-progress-round-06`.
- Download bytes, transfer concurrency, queue order, cancellation, persistence/resume, duplicate handling, metadata
  parsing, completed-file moves, incremental library refresh, playback, and ProjectM frame-rate/quality are unchanged.
- Focused contracts, Swift parsing, `git diff --check`, strict Swift 6 simulator and generic-device preflight, signed
  arm64 Release compilation, and deep strict code-signature verification passed. The full regression script reaches
  the unrelated stale Streaming alphabet assertion at line 196. Known non-blocking build output remains the vendored
  hlslparser warnings and AppIntents SSU archive message.
- Build 285 installed in place on SaiyanDenawa. `devicectl` verified bundle
  `com.briangarcia.Resonance.saiyandenwa`, version `2.1`, build `285`. Codex did not launch the physical app.
- Exact continuation point: after the phone cools, manually start a representative multi-track background download.
  Compare warmth and UI responsiveness with build 284, first without ProjectM and then with fullscreen ProjectM if the
  first run is stable. Retrieve `Documents/Resonance-Diagnostics.log` and inspect
  `download.background_progress.summary`; publications should be substantially fewer than callbacks. Thermal
  improvement is not inferred from compilation or installation.

## ProjectM PCM energy repair — build 284

- Current working source is Resonance Beta `2.1` / build `284` on `agent/alpha-3.7.4-source`. The committed rollback
  point is `0a34c869f7bec86d1eaf783b9264a1eef3c50711`; the build-283 transition and diagnostics work remains intentionally
  uncommitted in the active working tree together with this build-284 repair.
- Build 284 replaces the Resonance-only PCM mutex and growable vector handoff with bounded, preallocated
  single-producer/single-consumer storage plus a renderer-owned scratch buffer. The mixer callback and render drain no
  longer allocate, erase, swap, or destroy PCM containers. Audio sample order and channel count are preserved.
- Playback, `GaplessAudioEngine`, explicit 5.1 routing, meter calculation, ProjectM rendering, lyrics, controls, presets,
  the 60 FPS target, fixed 0.75 drawable scale, and build-283's single-render transition behavior are unchanged.
- The named workload is `projectm-pcm-staging`; equivalent before/after manifests and proof notes are under
  `/Users/brian/Resonance/Resonance-Alpha-3.7.4/evidence/projectm-pcm-round-05`. Physical acceptance uses Resonance
  build 284 directly and does not require another standalone ProjectMD comparison.
- Focused PCM contracts, manifest equivalence, `git diff --check`, strict Swift 6 simulator and generic-device
  preflight, signed arm64 Release compilation, and deep strict code-signature verification passed. The full regression
  script reaches its unrelated existing Streaming alphabet assertion at line 196 after the PCM assertions pass.
- Build 284 installed in place on SaiyanDenawa. `devicectl` verified bundle
  `com.briangarcia.Resonance.saiyandenwa`, version `2.1`, build `284`. Codex did not launch the physical app.
- Physical testing found that the phone still heated on build 284, including during downloads with ProjectM closed.
  The final ProjectM run also showed active render cost around 17–21 ms for the selected heavy presets. The aggregate
  PCM summary reported dropped windows; zero drops is not a valid acceptance target because ProjectM consumes recent
  visualization audio and stale windows may be discarded when rendering falls behind.
- Previous continuation point: after the phone cools and with downloads stopped, manually run one local stereo track and a
  light preset for five minutes, close fullscreen for one minute, then test one heavy preset after cooldown. Confirm
  audio response and build-283 transition behavior, note heat/battery, and retrieve the diagnostics after dismissal.
  Interpret `projectm.pcm.staging_summary` as workload evidence rather than requiring zero dropped frames.

## Active ProjectM lyric-feedback and stall repair

- `Tools/ProjectStateCheck.sh --source-only` verified branch `agent/alpha-3.7.4-source`, checkout
  `d811b948fceb7697b85b0429399482e5c70b2a4a`, and project default `2.1`/build `279` before editing.
- Build 279 is installed in place on SaiyanDenawa as `com.briangarcia.Resonance.saiyandenwa`; Codex did not launch it.
- The build-279 SwiftUI lyric dissolve is rejected. The accepted behavior is the original MilkDrop 2 mechanism:
  render text once to a texture, animate its 16-by-8 mesh, then burn the completed text into the feedback surface so
  subsequent preset warps and shaders manipulate it.
- The named baseline workload is `projectm-controls-lyrics-transitions`; evidence lives under
  `performance-evidence/projectm-lyrics-native-round-01`. The current device log is privacy-audited and contains no
  obvious sensitive values.
- Static and device-log inspection identified three independent stall candidates to validate separately: texture search
  paths are reset before every preset and ProjectM documents that this clears the texture manager and can lag; native
  diagnostics perform synchronous GL state/error checks on every frame and pixel readback on error; adaptive drawable
  scaling oscillates after brief transition FPS dips and reallocates ProjectM render targets.
- Build 280 implements the native MilkDrop title path at the ProjectM feedback stage. UIKit/Core Graphics only prepares
  the glyph texture; the 16-by-8 mesh, progress curves, two-pass blend, one-frame feedback burn, and later manipulation
  are owned by ProjectM's OpenGL renderer. Text preparation is detached from the display callback.
- The three identified avoidable stall sources are removed in build 280: identical texture paths are ignored, the
  synchronous GL pixel probe is absent from the production native render entry point, and drawable scale remains fixed
  at 0.75 instead of reallocating render targets after transition dips. Aggregate 120-frame timing windows replace
  per-frame diagnostic synchronization.
- Strict Swift 6 simulator and generic-device preflight passed for build 280. A signed arm64 Release build passed
  deep strict code-signature verification and installed in place on SaiyanDenawa as
  `com.briangarcia.Resonance.saiyandenwa`, version `2.1`, build `280`; Codex did not launch the app. A second clean
  strict simulator build passed while the generated ProjectM XCFramework was physically absent, proving the target
  reproduces the renderer from the checked-in vendored source and `Tools/BuildProjectMNativeIOS.sh`.
- Physical lyric-feedback, transition smoothness, thermal, and before/after timing acceptance remain user-run. GitHub
  publication is the exact continuation point.
- The first-party/app diff passes `git diff --check`. The newly vendored upstream ProjectM tree intentionally preserves
  its original CRLF and generated-source whitespace, so an all-path check reports vendor-only whitespace warnings.

## Source identity

- Repository: `thnikkaman/Resonance`
- Branch: `agent/alpha-3.7.4-source`
- Checkout: `/Users/brian/Resonance/Resonance-Alpha-3.7.4`
- Build-280 implementation commit: `348a5d6` (`Integrate ProjectMD renderer and native MilkDrop lyrics`).
- GitHub tag/release: `Resonance-Beta-v2.0-build268` remains the latest packaged public prerelease; build 280 is
  published as source on `agent/alpha-3.7.4-source` rather than as a new packaged release.
- GitHub PR: not applicable; the development branch has no common history with the ZIP-history `main` branch.
- Project defaults: version `2.1`, build `280`, Swift language mode `5.0`.
- Untracked build outputs, logs, diagnostics, and screenshots are not release files and remain outside Git.

## Current beta source and installed artifact

- Source product: Resonance Beta v2.1/build 280.
- Bundle: `com.briangarcia.Resonance.saiyandenwa`.
- Signed arm64 Release build passed with development team `98CWMFS26R`; deep strict code-signature verification passed.
- Build 280 installed in place on `SaiyanDenawa`, and `devicectl` verified version `2.1`, build `280`.
- Codex did not launch the physical app. Lyric-feedback appearance, transition smoothness, controls, rotation, thermal,
  audio response, and timing metrics remain user-run acceptance.

## Final Waterfall custom-background crop work — 2026-08-01

- Settings → Appearance → Waterfall Meadow accepts replacement images at least 1206 × 2622 pixels.
- The crop interaction supports pan and pinch selection and exports a new 1206 × 2622 JPEG for the backdrop.
- Orientation is normalized before export; Restore Waterfall Meadow removes the replacement image. No layout changes were
  made for this feature.
- The signed arm64 Release build from the final source was built with development team `98CWMFS26R`, passed strict
  code-signature verification, and installed in place on SaiyanDenawa (`9629DEED-EBF9-5835-B98A-9FAEC81CBDC6`) as
  `com.example.ResonancePrototype` version `2.0`/build `268`.
- The physical app was not launched. Manual acceptance remains user-run. The known AppIntents SSU artifact archive
  warning did not prevent the successful build or installation.

## Brushed Metal single-surface artwork — 2026-08-01

- Replaced the detailed hardware-panel Brushed Metal artwork with one continuous 1206 × 2622 brushed-metal surface.
- Removed dials, knobs, vents, screws, panel seams, borders, and decorative lines from the theme asset only.
- No SwiftUI layout, theme selection, navigation, controls, or persistence code changed.
- The generated raster asset was visually inspected before validation; physical runtime appearance remains manual.
- Signed Release build and deep strict code-signature verification passed. Installation is pending because
  SaiyanDenwa is paired but currently unavailable with `ddiServicesAvailable: false` and `tunnelState: unavailable`.

## Psychedelic readability veil — 2026-08-01

- Restored the historical Psychedelic-only treatment in `ResonanceThemeBackdrop`: artwork opacity `0.42` plus the
  themed-gradient veil at opacity `0.12`.
- Waterfall, Brushed Metal, Electronic, and Classic Wood retain their current rendering.
- `git diff --check` passed and the Debug 2.0/build 268 simulator build installed on the configured iPhone 17 Pro.
- The app was not launched; visual acceptance remains user-run.

## Aqua theme backgrounds — 2026-08-01

- Gallery Light now maps to `ThemeGalleryAqua`, a minimal pale Aqua glass background.
- Nocturne Glass now maps to `ThemeNocturneAqua`, the matching dark navy/cyan Aqua background.
- Both assets are 1206 × 2622. Theme names, palettes, layout, controls, appearance recommendations, and other
  backgrounds remain unchanged.
- `git diff --check` and the Debug 2.0/build 268 simulator build passed; the app installed on the configured iPhone
  17 Pro simulator and was not launched.

## Left Handed Mode setting label — 2026-08-01

- Renamed the Settings toggle from “Left-handed alphabet” to “Left Handed Mode.”
- The existing `@AppStorage("leftHandedAlphabet")` default remains `false`; existing saved preferences are not reset.
- Alphabet layout and gesture behavior are unchanged.
- `git diff --check` passed and the Debug 2.0/build 268 simulator build installed on the configured iPhone 17 Pro.

## Electronic minimal circuit artwork — 2026-08-01

- Replaced the busy Electronic artwork with a 1206 × 2622 dark circuit-board background.
- The new asset contains sparse fluorescent cyan, blue, and magenta paths without dials, gauges, sliders, or dense
  hardware components.
- No layout, theme logic, controls, or navigation code changed.
- Sarah's currently paired phone is `67843DDD-CEF7-5AAC-ADCB-13171D2D7589`; signed version 2.0/build 268 installation
  passed with team `M4Q367H7K2`.
- Chase's phone is currently unavailable to CoreDevice. The Chase-specific app was built and manually signed with the
  valid team `U37R4TL69` profile, but installation remains pending until the phone becomes reachable.

## Latest SarahSue device artifact

- Source: GitHub-synchronized `agent/alpha-3.7.4-source` commit `baef8bc`.
- Automated validation: `git diff --check`, `Tools/RegressionChecks.sh`, and `Tools/PreflightBuild.sh` passed.
- Signed artifact: version `2.0`, build `268`, bundle `com.example.ResonancePrototype`.
- Signing: Sarah Garcia personal team `M4Q367H7K2`; Xcode identity `Apple Development: sarahsue621@gmail.com (D75HLRVZDX)`.
- Device: Sarah's iPhone (3), identifier `00008140-00067D620E10401C`.
- `codesign --verify --deep --strict` passed; `devicectl` installed the app and verified version `2.0`/build `268`.
- The app was not launched. Playback, navigation, audiobook behavior, and other runtime acceptance remain manual tests.

## Latest Chaseatron device artifact

- Source: GitHub-synchronized `agent/alpha-3.7.4-source` commit `baef8bc`; source behavior and project version/build are unchanged.
- Signed artifact: version `2.0`, build `268`, Chase-specific bundle `com.chaseatron.Resonance`.
- Signing: Chase Peterson personal team `U37R4TL69A`; Xcode identity `Apple Development: chaseatron8110@gmail.com (RU994287VG)`.
- The original `com.example.ResonancePrototype` identifier was unavailable to Chase's team, so this is a separate app/data container.
- Device: Chase’s iphone, identifier `016D50FF-A5D1-52C4-8577-6C416B1C15FF`.
- `codesign --verify --deep --strict` passed; `devicectl` installed and verified version `2.0`/build `268`.
- The app was not launched. Playback and all other runtime acceptance remain manual tests.

The current v2.0/build-268 source and public release are published at https://github.com/thnikkaman/Resonance/releases/tag/Resonance-Beta-v2.0-build268.

## Current alphabet diagnostic build

- Current source commit: `d6fbd37` (`Make alphabet gestures reset between touches`). Earlier commits `981e839` and
  `3be137f` added local and global touch-coordinate diagnostics.
- The existing Reported Errors → Debugging Mode setting now records `alphabet.touch.begin` and `alphabet.touch.end`
  events with only surface, handedness, local touch coordinates, container geometry, hit-column width, and sample count.
- The separate alphabet-diagnostics setting was intentionally not added; the trace uses the existing diagnostics setting.
- `Tools/RegressionChecks.sh` and `git diff --check` passed. A signed arm64 Release build passed strict code-signature verification.
- Left-handed Streaming indexes now retain a 32-point visible letter column but use a 48-point edge hit strip; local
  Library indexes remain 32 points. The `2.0`/`268` diagnostic build was installed in place on `SaiyanDenwa`
  (`9629DEED-EBF9-5835-B98A-9FAEC81CBDC6`); Codex did not launch it. The installed app remains ready for user reproduction.
- After reproduction, copy `Documents/Resonance-Diagnostics.log` from the app container before disabling Debugging Mode.

- The latest Streaming trace showed 9 complete touch/gesture pairs and 425 selections on the left-handed Streaming
  Artists index. The remaining intermittent behavior was traced to `gestureStarted` and `gestureKey` being cleared only
  inside a yielded task after release. The shared alphabet gesture now resets synchronously, applies the release target
  immediately, and uses a generation guard to suppress stale deferred callbacks. Commit `d6fbd37` is installed in place
  on `SaiyanDenwa` as version `2.0`/build `268`; the physical app was not launched. The latest copied trace is
  `/Users/brian/Resonance/diagnostics/latest/Resonance-Diagnostics.log` and remains uncommitted diagnostic evidence.

- A non-owning simultaneous `streaming.alphabetProbe.begin/end` observer was added to the Streaming root to capture
  left-edge touches that never reach `VerticalArtistIndex`. It records only coordinates, handedness, and sample counts
  under the existing Debugging Mode setting. The signed 2.0/268 probe build is installed in place on `SaiyanDenwa` and
  was not launched. Retrieve the post-reproduction log before disabling Debugging Mode.

- The post-probe trace contained one Streaming Artists gesture and nine local Library gestures. The Streaming gesture
  was recognized and issued eight scroll requests, so hit testing was not the only difference. Streaming had wrapped
  each alphabet update in a new 200 ms animation while local Library called `ScrollViewProxy.scrollTo` directly. The
  three Streaming alphabet handlers now match the local direct-dispatch behavior. The signed 2.0/268 build is installed
  in place on `SaiyanDenwa`; physical runtime acceptance remains user-run.

- The latest trace confirmed the user-visible geometry concern: Streaming’s left-handed alphabet frame reported
  `globalMinX=-7` and `globalMaxX=41`, centering the 48-point hit frame around x=17 rather than anchoring it to the
  screen edge. The three Streaming alphabet ZStacks now explicitly fill available width and align leading/trailing
  according to handedness. The signed 2.0/268 build is installed in place on `SaiyanDenwa`; Codex did not launch it.

## Beta 2.0 build 268 release scope

- Optional gold FLAC-only artwork borders now cover local and Streaming album grids, rows, artist album modules, and album detail.
- Siri/App Intents provide Play Song, Play Album, Play Artist, and Resume Audiobook actions.
- Cached Subsonic catalogs missing file extensions receive a one-time format refresh when Flac Alert is enabled.
- Left-handed Streaming artist-album padding and the alphabet gesture hit column are corrected without changing right-handed geometry.

## Beta 2.0 build 268 validation and installation

- `Tools/RegressionChecks.sh`, `git diff --check`, and `Tools/PreflightBuild.sh` passed.
- Signed arm64 Release compilation and strict deep code-signature verification passed.
- Build `2.0`/`268` installed in place on Sarah’s iPhone under team `M4Q367H7K2` using `com.example.ResonancePrototype`.
- Build `2.0`/`268` installed in place on Chase’s iPhone under team `U37R4TL69` using `com.chaseatron.Resonance`; the original identifier was unavailable to Chase’s team.
- A matching Debug build installed on the iPhone 17 Pro simulator and was visually inspected by the user.
- Codex did not launch either physical app; physical playback and full runtime acceptance remain user-run.

## Implemented change

The audiobook feature is implemented in the current `2.0/267` source and installed on `SaiyanDenawa`. Local and
personal Streaming albums can be marked or unmarked as audiobooks from their album context actions. Audiobook album
Play resumes the newest saved pause/stop position, with a persisted five-entry-per-album recovery history and no
global audiobook limit. The Now Playing
speed menu is visible only for an active audiobook and applies to AVAudioPlayer, AVPlayer, and the local gapless
AVAudioEngine path through `AVAudioUnitTimePitch`. Existing manual track bookmarks and normal-music controls remain
separate. The bookmark viewer scopes recent positions to the active audiobook and shows album/book and track titles.
When an active audiobook leaves the foreground, one additional position is saved. The phone was not launched by Codex.

Beta v1.0.9 makes the album-wide disc-number override blank by default. A blank Save preserves every track’s current
disc number, including multi-disc albums; an entered value remains an intentional album-wide update.

Beta v1.0.8 stages metadata-editor artwork selections until Save, exposes both Artist and Album Artist in track,
album, and artist metadata forms, places read-only album/artist information below artwork pickers, and adds keyboard
dismissal to the online artwork search. Automatic artwork recommendations during library ingestion remain unchanged.

## Validation

- `git diff --check` passed.
- `Tools/RegressionChecks.sh` passed for project default `1.0.9/261`.
- `Tools/PreflightBuild.sh` passed simulator and generic-device strict compilation.
- Signed Release build, code-signature verification, in-place install, and device bundle inspection passed.
- Audiobook validation passed `Tools/RegressionChecks.sh`, `git diff --check`, strict preflight, signed arm64 Release
  compilation, deep strict code-signature verification, and in-place installation. `devicectl` verified
  `com.example.ResonancePrototype` version `1.0.9`, build `261` on `SaiyanDenawa`.
- Known non-blocking warning: AppIntents metadata extraction is skipped because the target has no AppIntents framework dependency.

## Beta v1.0.9 release scope

- Album disc-number editing opens blank and preserves existing per-track disc numbers when left blank.
- Entering a disc number applies it intentionally to every track in the album.

## Beta v1.0.8 release scope

- Artwork selected inside a metadata editor remains staged until that editor’s Save; Cancel discards it.
- Automatic artwork recommendations during local ingestion and remote catalog acquisition remain unchanged.
- Track, album, and artist editors expose both Artist and Album Artist and write the fields to the affected files.
- Read-only track names, counts, and reset/status information follow the artwork picker.
- Online artwork search supports Done, outside-tap, submit, and scroll keyboard dismissal.
- Final signed Release build and in-place install verified `1.0.8`/`260` on `SaiyanDenawa`; the app was not launched.

## Manual continuation

Launch the installed `1.0.9/261` build manually and test the audiobook feature: mark local and Streaming albums, pause
or stop at a later track, use the album’s main Play action to resume, switch tracks and use the recent bookmark list,
test all audiobook speeds, confirm normal albums do not show the speed menu, and relaunch to verify the flags and
five-entry-per-album history across multiple audiobook albums persists. Do not uninstall first.

The album-wide disc-number editor initializes its override field blank on every open. Leaving it blank
preserves each track’s existing disc number, including multi-disc albums; entering a value applies that value to every
track. Beta v1.0.9 was published after the source-contract regression check, strict simulator/generic-device preflight,
and signed device build passed. The physical app was not launched by Codex.

On `SaiyanDenawa`, launch Beta v1.0.8 manually and verify:

- choosing artwork in a metadata editor is discarded by Cancel and committed by Save;
- both Artist and Album Artist can be edited in track, album, and artist forms;
- read-only track names/counts appear below artwork pickers;
- the artwork-search keyboard dismisses with Done, outside taps, submission, or scrolling;
- Browse Files, Download, centered navigation, playback, and existing data remain intact.

Do not uninstall first. Codex must not launch the physical app automatically.

## Evidence commands

```sh
Tools/ProjectStateCheck.sh --source-only
Tools/RegressionChecks.sh
Tools/PreflightBuild.sh
xcrun devicectl device info apps --device 00008150-001144383612401C --bundle-id com.example.ResonancePrototype
```

## Streaming alphabet edge-overlay repair — Beta 2.0 build 268 — 2026-08-01

A formal local-versus-Streaming layout comparison found the shared `VerticalArtistIndex`, ZStack alignment, and edge
padding are equivalent. Streaming additionally had a full-height 24-point leading overlay for root back-swipe
navigation. That overlay was above the alphabet and explains why touches only worked at the album-art edge. Its gesture
now uses simultaneous recognition, preserving qualifying horizontal back swipes while allowing the alphabet’s
high-priority vertical gesture to receive left-edge touches.

Signed 2.0/268 build, strict deep signature verification, and in-place device installation passed. Physical runtime
acceptance remains user-run; Codex did not launch the phone app.

## Streaming alphabet copied from Local layout — Beta 2.0 build 268 — 2026-08-01

The previous Streaming-specific hit-width, full-size alignment frames, and leading back-swipe overlay were removed.
The three Streaming browse containers now use the Local template directly: shared default `VerticalArtistIndex`
width, matching ZStack sizing/modifier order, and matching edge padding. Remote rows, section IDs, diagnostics, labels,
and navigation remain the only intentional Streaming differences around the browse content.

Signed 2.0/268 build, strict signature verification, and in-place installation passed. Physical runtime acceptance
remains user-run; Codex did not launch the phone app.

## Minimal Transparent toolbar icon cleanup — Beta 2.0 build 268 — 2026-08-01

Removed the Minimal Transparent accent capsule from the shared `ResonanceToolbarIconButton` and
`ResonanceToolbarIconLabel` components. Text buttons and hero action buttons retain their existing Minimal Transparent
underline treatment.

Signed arm64 Release compilation, simulator Debug compilation, `git diff --check`, and in-place simulator installation
passed. Build `2.0`/`268` is installed on the iPhone 17 Pro simulator; the physical phone was not updated or launched.

## Remove remaining Minimal Transparent button lines — simulator build 268 — 2026-08-01

Screenshot review identified four additional shared underline implementations: hierarchy labels, hero action buttons,
hero menu labels, and text buttons. All Minimal Transparent underline capsules are now removed; the style description
now says “no button chrome.” Simulator Debug build and in-place installation passed on the iPhone 17 Pro simulator.
The physical phone was not updated or launched.

## ProjectMD fullscreen replacement and physical push — 2026-08-07

The broken projectM proof of concept was replaced by `ProjectMFullscreenView.swift` and the native
`ResonanceProjectMBridge` FBO path. Playing-page album art now opens fullscreen visualizations from the bundled
ProjectMD CreamOfTheCrop catalog. The regular ProjectMD options and diagnostics shell is not imported. Single tap
reveals the fullscreen controls, double tap dismisses, horizontal swipes change presets, Favorite persists, and Banish
persists an exclusion. The bridge uses the actual drawable size while the framebuffer path is stabilized and leaves
mesh sizing at the projectM library default.

The bundled visualizer resources are namespaced under the app bundle's `ProjectMD/` directory. The preset loader uses
`Bundle.main` with subdirectory `ProjectMD` and the texture search path is likewise `ProjectMD/MilkDrop3Test`; no
top-level preset directories are emitted.

The existing regression script still stops at its known stale artwork assertion; `Tools/PreflightBuild.sh` passed after
the actor-isolation repair and the bridge changes.

The original `com.example.ResonancePrototype` profile was expired and could not be renewed for team `98CWMFS26R`, so
the project Debug and Release bundle identity was changed to the unique `com.briangarcia.Resonance.saiyandenwa`.
Automatic signing generated a new team profile. Signed arm64 Release compilation and deep strict code-signature
verification passed. The app was installed on `SaiyanDenawa` as version `2.0`, build `268`, without uninstalling or
launching. This is a separate app/data container; the existing `com.example.ResonancePrototype` installation remains
untouched.

Signed arm64 Release compilation, deep strict code-signature verification, and in-place installation passed on
`SaiyanDenawa`. The installed bundle is `com.briangarcia.Resonance.saiyandenwa`, version `2.0`, build `268`; the old
container remains installed and untouched. The app was not launched automatically.

Physical acceptance remains unresolved: the catalog loads on SaiyanDenawa, but fullscreen output is still black after
the namespaced-resource and FBO-path builds. The next continuation is to retrieve device diagnostics and compare the
active framebuffer, viewport, target attachment, and render-call sequence against ProjectMDNativeVisualizerView.swift.
Do not change playback or navigation code while isolating the renderer.
