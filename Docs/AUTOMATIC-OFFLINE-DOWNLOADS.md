# Automatic offline downloads • Android 418 → Project Resonance

Implementation handoff only. Start from iOS main 5248f11 or later. Keep its local playback preference, Smart Playlists, mixes and queue ReplayGain changes. This document records Android behavior and iOS acceptance criteria. No iOS build or runtime verification is implied.

[Exact interface copy in five languages](OFFLINE-418-STRINGS.json) · [Mix selection](PERSONALIZED-MIXES.md) · [Playlist rules](SMART-PLAYLISTS.md)

## User experience

Use Settings → Streaming Server → Offline Downloads, immediately after Streaming Library Options, before the backend selector. The section starts collapsed. Expanding it reveals the master toggle, help, storage usage and last successful sync. Show the remaining controls only when enabled. Keep the separate manual background-download feature independent.

| In display order | Initial value or behavior |
| --- | --- |
| Automatic offline downloads | Off per server account. Disabling cancels scheduled and active work and preserves files and selections. |
| Wi-Fi only | On. Sync now respects this too. |
| Only while charging | Off. Require external power when on. |
| Storage limit | 5 GB. Offer 1, 2, 5, 10, 20, 50, 100 decimal GB. |
| Remove obsolete automatic downloads | On. Only eligible when the union of selected collections no longer contains the recording. |
| Manage offline collections (N) | Multi-select Streaming favorites and previously pinned collections. OK commits once. Cancel leaves stored choices untouched. Count selected collections, not songs. |
| Sync now | Request immediate reconciliation subject to all user constraints. |
| Storage used | Bytes of completed managed audio only, formatted for the locale. |
| Last successful sync | Never until fully successful, then local date and time. Preserve previous time through waiting, failure and cancellation. |

Display the exact status text from the JSON for waiting, running, done, failed and full. No credentials, authenticated URLs or private song details in diagnostics. Keep all five translations together. Use the existing theme color for settings controls with rounded outlines, tinted fills, stronger selected states and visible tap feedback. Keep context menus teal and white.

## Entry points and identity

Use **Keep available offline** and **Stop keeping offline**. First selection while disabled asks permission to enable automatic downloads, with the Wi-Fi and quota defaults. Cancel changes nothing. Unpin removes just that membership. No delete action on original files.

| Collection | Entry point | Membership input |
| --- | --- | --- |
| Streaming favorites | Manage offline collections | Server favorites, getStarred2 on Subsonic. |
| Ordinary playlist | Long press playlist | Stable playlist ID, evaluate current streamed entries only. |
| Server playlist | Long press playlist | Server playlist ID, targeted getPlaylist entries. |
| Smart Playlist | Detail commands after Refresh results | Saved ID or built-in ID with overrides. Reevaluate current rules and source. Omit action on Local-only. |
| Personalized Mix | Same detail command | Kind and optional Artist Radio seed. Recompute with local day and initial variation. A manually refreshed order is transient. |
| Streaming artist or album artist | Artist details | Retain the grouping mode and normalized name. Resolve selected album IDs from the current indexed artist grouping. |
| Streaming album | Album context menu | Exact server album ID. Fetch only selected album details, once per unique ID, through getAlbum. |

Use the available manifest snapshot for manifest-backed albums. Preserve album owner and disc boundaries. No new scan, automatic hydration of the entire streaming library or recurring file traversal. Newly indexed material participates on the next run. Missing collections or an unavailable index must not be treated as confirmed empty membership.

Show **Offline songs** under Playlists when enabled or managed copies remain. Sort by artist, album, disc, then track. Reuse playlist artwork, Play, Shuffle, Add to Queue and Refresh results. Show the empty-state text in the strings file. Tapping a saved song while disconnected must open the local URL with no authorization or streaming prerequisite.

## Service boundaries and algorithm

1. Use RemoteDownloadService.swift and RemoteDownloadManager for validated original-byte transfers. Keep the automatic ownership index separate from manual/background download records. RemoteLibraryStore owns provider and account scope. LibraryStore owns indexed matches. SmartPlaylistStore and the existing mix evaluator own membership. Views should only submit intent and show progress.
2. Partition subscriptions, files, last sync and storage by backend, host, port, API path and account. Never include a password or token in the key. Reject stale jobs after a server change, selection change or disable. Continue to respect user cancellation mid-transfer.
3. Android schedules one unique six-hour periodic job plus one replaceable immediate request when selections or constraints change or Sync now is pressed. Serialize writers. Use iOS background transfer and eligible refresh opportunities, with foreground catch-up for overdue work. Six hours is the target, not a guaranteed iOS wake-up. Adapt the help sentence to say approximately every six hours where needed. Check power, Wi-Fi and low storage on automatic and manual sync. Retry transient failures with backoff.
4. Capture one coherent snapshot. Resolve **all** selected memberships, then take the union by scoped server song ID. Never remove files after a failed or incomplete membership fetch. Deduplicate across favorites, playlists, artists, albums and mixes. Preserve the existing iOS recording UUID first and compatible metadata fallback. No filename-only matches. For Both libraries keep local URL, tags and artwork while retaining remote preference signals. Preserve explicit Local and Streaming scopes.
5. Reuse a verified readable local equivalent without taking ownership, charging it against the quota or copying it. Unlinking a borrowed reference must never unlink the file. Ignore paths outside the managed root for deletion, including symlink escapes. For already managed files verify existence and expected length, skip intact files and replace incomplete copies. Protect manual downloads even when names match.
6. For missing songs use the original raw download endpoint with format=raw, never a transcoding stream. Keep original leaf name, metadata, channel count and exact audio bytes. Use a private non-backed-up account directory and unique per-file subdirectory to avoid collisions. Reject invalid basenames, HTTP errors, text/JSON/XML, empty data, conflicting lengths and short transfers. Reserve 64 MiB free space. Enforce remaining budget during writes even for unknown lengths. Stage to a temporary file, verify, atomically move and persist ownership and metadata. Remove partials on failure. Never expose partial files as playable. Reducing the cap blocks further transfers when full, without deleting still-selected files.
7. Only prune records positively owned by this account when cleanup is enabled and no selected collection references them. Validate the canonical root and relative destination. Never delete manual copies, source folders, the user library, server files or other accounts. Deselection with cleanup off preserves managed copies. Re-enabling cleanup and syncing reconciles them.
8. Resolve playback to the local URL for managed or borrowed copies. Retain server identity for history, favorites, ratings and queue restoration. Keep automatic tracks out of ordinary library scans. Queue ReplayGain may analyze an available copy and must never fetch a streaming-only item. Avoid queue replacement or a playback restart on sync completion.

## Acceptance on an isolated test library

Run these checks with synthetic fixtures. Report observed results and any iOS background scheduling limitations separately.

| Test | Expected outcome |
| --- | --- |
| Defaults and persistence | Off at first launch, 5 GB, Wi-Fi and cleanup on, charging off. Expand, change, relaunch, verify account scope and Cancel. |
| Three overlapping selections | Favorites, one album and a server playlist all contain song A. One transfer, one owned record, one quota charge. Sync twice without transferring again. |
| Remove favorites and album | A remains playable from the playlist. Remove final pin with cleanup off and it remains. Turn cleanup on and sync to remove only A. |
| Manual equivalent | Matching local recording under a different filename is borrowed. Zero transfers and zero owned bytes. Removing all selections leaves path and checksum unchanged. |
| Membership changes | Add B and remove A, including smart rules and a daily mix change. Fetch only missing B. A remains when shared elsewhere. An unavailable provider or failed playlist request cannot trigger pruning. |
| Unknown length, low space, cancellation | Exceed a small test cap mid-stream, truncate a response or cancel. No published partial, no successful timestamp and no destructive fallback. |
| Format and playback | Compare original name, hash and channel count, including a multichannel fixture. Disconnect networking, play through Offline songs, skip and return. Verify remote history and local decoding. |
| Account and power transitions | Same ID under another account does not resolve to A. Change server mid-run, lose Wi-Fi or unplug during charging-only sync. Verify safe deferral and retry. |

Android reference files are OfflinePanel.java, OfflineStore.java, OfflineWorker.java, CatalogRepository.java, MainActivity.java, SmartLists.java and OfflineChecks.java. The Android emulator ran WorkManager against simulated Subsonic responses and a synthetic WAV. It verified original bytes, filename, playback URI, decoding, overlap, borrowing, cleanup, quota, truncation, cancellation and account isolation. No live-server, six-hour soak or iOS runtime result is claimed.
