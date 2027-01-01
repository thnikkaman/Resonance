# Artist Radio • saved stations and continuous playback

Brian tested and approved the Android MeiKyo Test 418 StationEditor build on his Samsung. Implement the following in iOS. This is a handoff only. The iOS baseline is main at 09c48f9. Preserve the other [Personalized Mixes](PERSONALIZED-MIXES.md), the existing searchable picker, ratings, Smart Playlists and [offline ownership rules](AUTOMATIC-OFFLINE-DOWNLOADS.md).

Use [the 27 Android strings](RADIO-418-STRINGS.json) in English, Spanish, French, Japanese and Simplified Chinese. The artist placeholder is already converted to positional NSString format. Use the system Cancel label. Capitalization matters.

## Where users start

| Surface | Behavior |
| --- | --- |
| Local and streaming Artist | Play upper left, Shuffle lower left, Radio with broadcast tower upper right, Add to Queue lower right. Keep artwork and swipe geometry. Focus Album Art keeps Play, Shuffle, Radio, Add to Queue in a row below the art. |
| Streaming artist tile or row | Hold for Download Artist and Select Artists. Holding the detail cover also offers Download Artist. Preserve combined download and selection behavior. Keep local watch transfers in their existing menus where supported. |
| Radio | First tap opens the editor. Later taps play the saved station immediately. Hold to edit and start a new rotation. Support the same command as an accessibility action. |
| Player | Hold the song title for track actions including Start Artist Radio using the track artist. Hide this action for audiobooks. Preserve title swipe gestures. |
| Playlists → Personalized Mixes → Artist Radio | Keep the searchable picker and collapsed section default. First selection opens setup. A saved station opens its existing mix preview with Play, Shuffle, refresh and offline actions. Play, Shuffle and individual row starts carry the station along. Adding rows to a queue is a manual addition. |
| Settings → Playback | Immediately below crossfade place Continuous Artist Radio, on by default, followed by Radio discovery with Familiar, Balanced (default), Discovery. Persist both. Discovery affects the next generation. With continuation off, play a finite batch using the same saved choices. |

## Station editor

Use a rounded #006699 sheet with white border and text. Title it “{artist} Radio”. In the scrolling body show “Choose which artists belong in this station.” and “Tap an artist to change how often they play.” Show rows in saved order with names on the left and rounded level badges on the right. Preferred has a white badge with teal text, Included a brighter blue badge, Excluded a dark teal badge. Use readable labels independent of color. Tap a row to show Preferred, Included, Excluded in that order, check the current level and offer Cancel.

Below the chosen rows, show up to 12 unlisted matches in Suggestions with a plus sign. Choosing a level moves the artist into the draft. Hide an empty Suggestions section. Keep Reset Recommendations at the end of the scroll area. Pin Add Artists, the white primary button and Cancel below it. Respect safe areas, keyboard, Dynamic Type and VoiceOver.

- Add Artists reuses the searchable artist picker. Include indexed music from both libraries, even artists with no genre match. Fold case and Latin vowel accents, sort by folded name, filter by substring, support clear and empty states. Adding inserts or restores Included and scrolls to that row. Preserve an existing Preferred choice. No catalog reads per keystroke.
- Reset Recommendations asks “Reset this list to the original recommendations? Changes take effect when you save.” Rebuild the defaults in the draft only. Cancel or dismiss leaves saved choices and playback untouched.
- Save & Play Radio validates and starts playback. For edits from the live queue use Save Changes. If no eligible tracks remain show “Choose at least one artist with playable music.” Keep the old station and queue. Do not persist an invalid draft.
- Store ordered display names and levels per folded seed on device. Android uses radio_station_v1 plus the folded seed, with Excluded = 0, Included = 1, Preferred = 2. Use the existing RadioArtist.key convention. Keep saved choices across launches, temporary library gaps and source changes. Each seed is independent. The playing session is transient.

## Recommendations and playback

Extend PersonalizedMix in Resonance/Services/SmartPlaylistStore.swift and its views in SmartPlaylistViews.swift. Keep durable storage in the service layer. Use PlayerController for queue mutations and the existing playback engine for gapless/crossfade. Reuse the same selection rules in OfflineStore when evaluating a pinned station. Keep pin IDs and ownership stable. Never start an endless refill for an offline download.

1. Work off the UI thread on an indexed local and remote snapshot. Exclude tagged, detected and user-marked books. For a cold streaming artist with only album headers resolve only the selected artist’s missing album details on demand. No whole-library scan, web search, audio analysis or external recommendation service.
2. Build the searchable list from track artists. Count normalized nonempty genres other than “unknown” for each track artist. Count seed genres where track artist or album artist matches the seed. For each other artist sum over shared genres g the value `sqrt(seedCount[g] * candidateCount[g] / (candidateTaggedTotal + 2)) / log1p(distinctArtistsWithGenre[g])`. Sort positive scores descending, then folded artist ascending. Default the seed to Preferred and up to six top matches to Included. With no matches allow seed-only playback and manual additions.
3. Once saved, membership overrides genre. A track artist’s explicit level wins, including Excluded. Otherwise a matching seed album artist may contribute using the seed level. Skip every other unlisted artist. Newly indexed artists can appear in Suggestions only. Do not hardcode named bands. Preserve local-first metadata deduplication, merged listening signals, audiobook veto and existing 1–2 star veto unless favorited.
4. For saved stations replace the broad genre guard in the .radio branch. Use the existing preference score. Weight = (Preferred ? 3 : 1) × (1 + preference / 4). Familiar multiplies by 1 + preference + (played ? 3 : 0). Balanced leaves weight unchanged. Discovery multiplies unplayed, unrated, nonfavorite tracks by 5 and others by 0.5. Halve for plays under one day old. Keep weighted sampling without replacement, ascending -log(1-U)/weight. Direct starts vary the draw. Preserve deterministic preview and manual refresh. Preferred affects ranking, with no fixed track quota.
5. Start with up to 30 tracks, cap 10 per artist initially, favor an eligible seed for the first pick and space artists when possible. Carry the remaining ranked eligible tracks followed by the first batch as the rotating pool. Keep legacy unsaved evaluations compatible with the existing mix fixtures.
6. At five or fewer upcoming songs, append up to 20 on the phone playback service, including background and crossfade transitions. Reuse the ranked pool. Prefer IDs absent from the last 80 queue entries, then least recent, using different artist as a tiebreaker. Rotate picks to the back. Avoid adjacent duplicate songs and repeats in a batch. A one-song pool must not spin. Retain 80 played entries plus the current and future queue. Allow only one refill in flight. Discard replies for obsolete sessions and recheck the tail and setting before appending.

## Editing during playback

Show “{artist} Radio” between Edit and Done in the queue. Put Edit Radio and End Radio side by side below the title. Keep ordinary queue editing, artwork, drag ordering and transport intact.

Tag automatically generated queue **entries** at initial play and every refill. A manual addition of the same track ID remains manual. Edit Radio opens the saved draft. On Save Changes recompute eligibility and replace only upcoming generated entries, keeping history, the current item, elapsed position, play/pause state and manual entries in order. Avoid adding the current song or a manual entry again. Swap the refill pool and invalidate pending old work. Never restart audio to apply the edit. End Radio stops additions, restores Playback Queue and leaves queued tracks playing. Clear Upcoming Tracks also ends continuation. Switching to an unrelated queue ends the old session.

## Acceptance checks for the iOS agent

- First launch, Cancel, reset then Cancel, save, relaunch, tap and long press. Confirm identical wording and independent choices for two seeds. Verify accent variants reopen one station.
- Exclude a same-genre artist and include a different-genre artist from streaming. Test local equivalents, missing tags, newly indexed suggestions, exclusion after refresh, and finite pinned downloads. Test a wholly excluded draft.
- While playing and paused, insert a manual song, edit the station, then inspect the current position, manual order and upcoming recommendations. Race Save Changes and End Radio against pending refill. Check continuous off, tiny pools, two consecutive refills, track transitions and unchanged non-radio behavior.
- Android evidence includes passing saved-choice and refill tests, an emulator queue edit that removed both tracks by an excluded artist during playback, and Brian’s physical-phone approval. Record iOS validation separately under the project’s device and simulator rules. No iOS build or runtime result is claimed here.
