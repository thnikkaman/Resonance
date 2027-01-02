# MeiKyo roadmap after Android 418

The original ten items span playback, library and streaming. Android 418 has implementations of all ten. That describes the local build, not the contents of every GitHub checkout or store release. Verify iOS status independently. The Bluetooth accessory work remains a separate hardware validation item. Everything below is planned. Phase order is proposed.

## Phase 4 • Cloud Sync and Cloud Storage

### First milestone • Resume an audiobook on another device

Use Google Drive first. In Settings → Cloud Sync, offer Enable Cloud Sync (off initially), Provider, Audiobook progress and bookmarks, Sync Now, Last successful sync and Disconnect. Use the app data scope only. Coordinate Android and iOS OAuth clients under the same Google Cloud project, and prove both can read the same test record before claiming interoperability. Never require a MeiKyo account.

- Both platforms should agree on a versioned record and publish shared test examples before expanding the format. Include edition identity, chapter identity, position in milliseconds, revision, originating device alias and modification time. Support stable bookmark IDs and explicit deletions. Never sync tokens, server passwords, raw device IDs, local paths or diagnostic logs.
- Match the same edition across local, streamed and downloaded copies. Use existing indexed metadata, duration and chapter structure. Avoid filename-only matches, full rescans and silent matches between abridged and unabridged books. Ask before applying an ambiguous position.
- Save locally first. Coalesce writes on pause, chapter change and backgrounding. Check for newer progress on reopening the book. Offer Resume without interrupting active playback. Queue offline changes, retry with backoff and handle concurrent edits. Preserve deliberate rewinds. Never assume the furthest position is correct.
- Test two clients, airplane mode, two offline edits, duplicate delivery, revoked access, account changes, deletion, disconnect and a failed upload. Keep data isolated by account. Disabling sync must leave local playback and bookmarks intact. Use synthetic test data.

### Expand sync

Offer independent choices for music position and queue, favorites and star ratings, playlists and smart rules, radio stations, listening history and play counts, EQ presets, compatible preferences and themes, and custom artwork. Add manual backup, preview and restore. Keep hardware-specific routing local. Make artwork opt-in with a storage estimate. Add OneDrive, Dropbox and WebDAV after Google Drive. Evaluate iCloud for Apple devices. Require a separate proof of supported Android access before offering it across platforms.

### Cloud Storage

Under Settings → Streaming Server → Add Server, add Google Drive, OneDrive, Dropbox, Box and pCloud for user-selected media. Evaluate iCloud Drive through Files on Apple devices. Keep file access independent of Cloud Sync. Preserve multiple accounts, origin rings, FLAC indicators and library view preferences. Verify pagination, incremental changes, seeking, offline playback, original file bytes and names, token renewal and disconnect. Reuse existing SMB and WebDAV browsing. Sync writes require a separate explicit destination and permission.

## Phase 5 • Additional media servers

- Audiobookshelf. Browse books by author and series, stream and download chapters, and exchange progress with the server. Establish one progress authority per book to avoid loops with Cloud Sync. Include podcast subscriptions, episodes and offline policies.
- Emby. Add music libraries to the existing multi-server flow. Verify sign-in, scoped IDs, artwork, playback, seeking, original downloads and account removal.

## Phase 6 • Casting and home audio

Add DLNA/UPnP renderer discovery and playback controls. Evaluate native Sonos and Kodi integrations separately. Test queue handoff, volume, seek, route loss and return to local output. Preserve Chromecast. Keep provider credentials off receivers.

## Phase 7 • Audio hardware

Audit existing USB DAC and high-resolution playback first. Investigate exclusive USB output, sample-rate switching, verified bit-perfect PCM, native DSD and DoP on supported hardware. Explain incompatible processing such as EQ, ReplayGain and crossfade. Validate output on a real DAC before advertising support.

## Phase 8 • TV and shared styles

Design Android TV browsing, search, queue and playback for remote controls. Evaluate tvOS separately. Add community theme export, preview, import and rollback using versioned data with validated assets. Exclude executable content, credentials and personal library information.

## Release checks

Track Android and iOS separately. Record tested providers, hardware and remaining limitations. Preserve library layout, existing navigation, local-first playback and offline access. Review consent, provider requirements, privacy disclosures and store reviewer access before shipping.
