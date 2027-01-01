# Personalized Mixes, Artist Radio search and player ratings

Android MeiKyo Test 418 RadioSearch is the reference. This is an iOS implementation request. No iOS feature, version, installation or release is asserted here. Keep [Smart Playlists](SMART-PLAYLISTS.md) and ordinary playlist behavior intact.

- [Exact interface copy](MIXES-418-STRINGS.json) covers English, Spanish, French, Japanese and Simplified Chinese. Keep the order, capitalization, descriptions and accessibility labels. Use the established 417 translations for shared actions.
- [Ordered comparison cases](MIXES-418-CASES.json) cover the initial selection and first refresh for all seven mixes. Run these against the Swift port before comparing live libraries.
- [Android selection code](#android-selection-code) below is the complete build 418 ranker. Follow the implementation over earlier design proposals.

## Player

Use one heart at the end of the compact player action row beside Cast. Preserve the other controls, the player layout, theme and audio routing. On Android it replaces the watch/output plug. Watch output moved to Settings → Playback when Experimental Watch Sync is on. Preserve native iOS route controls.

- Use a 22 pt outline heart for an unfavorited song and a filled heart for a favorite. Both use the full player accent. Disable without a current track. Follow now-playing changes including skip, previous and restore.
- Single tap toggles only the song favorite. Long press consumes the tap and opens a compact anchored popover on the captured track. Track Actions → Rate song uses the same picker. Anchor to the row when possible. Without an anchor center the compact panel.
- Panel is teal #006699, 14 pt radius, 1 pt white border, 8 pt inset, roughly 256 pt wide constrained to the screen. Show one centered white bold 14 pt song title with end truncation. One left-to-right row of five gold #FFD54F stars, 30 pt glyphs, 48 pt targets. Fill up to the current rating, outline remaining stars. Use one accessible button per star with localized Rate song and n / 5. Show white Clear rating only when rated. Tap a star to save 1–5 immediately and dismiss. Clear stores an explicit 0. Tap outside cancels. No confirmation, half stars or automatic heart changes.
- Use LibraryStore.isFavorite/toggleFavorite for local tracks and RemoteLibraryStore for remote song IDs. Use SmartPlaylistStore.rate and RemoteLibraryStore.syncRating for stars. Keep song favorite, album favorite and rating distinct. Respect account scope. Navidrome uses star/unstar and setRating including 0. Android updates local state immediately, then reports sync failure with heart_sync or smart_localonly. Preserve the on-device value on failure. No metadata writes or automatic downloads.
- Rating from an open list reevaluates that list. Rating via the player must not reopen a hidden playlist or interrupt playback. Reopening a mix reads updated preferences.

## Playlists and navigation

Insert **Personalized Mixes** immediately above **Smart Playlists** on the shared Playlists screen. Initially collapsed. Remember its disclosure state separately. Match the existing blue playlist cards, white name, smaller subtitle, mini-player clearance and scrolling. No custom rules, scope picker or edit menu. Every mix uses both indexed libraries.

| Ordinal | Name | Subtitle |
| --- | --- | --- |
| 0 | Daily Mix | Familiar songs and new discoveries |
| 1 | On Repeat | Often played and heard in the past 30 days |
| 2 | Rediscover | Last heard at least 90 days ago |
| 3 | Deep Cuts | Rarely played songs by artists you enjoy |
| 4 | Hidden Gems | Unplayed music from your library |
| 5 | Favorites Mix | Favorites and songs rated 4 or 5 stars |
| 6 | Artist Radio | Choose an artist to mix with similar genres |

Open a transient detail page with its title, back to Playlists, Play, Shuffle, Add to Queue, Refresh results, the existing Missing library data controls and song rows showing artwork, title and artist/album without numbers. Hide playback actions for empty lists and use mix_empty. Keep missing-data reads user initiated. Preserve Smart Playlist queue and artwork behavior. Player → Album → Artist → Library follows real metadata. Swiping down on the visible album cover returns to Artist. Player dismissal returns to the prior module. Preserve the current playing queue when entering or refreshing a mix.

### Artist Radio picker

1. Build one sorted artist map from a local-then-streaming snapshot off the main thread. Skip blank track artists and genre strings containing audiobook after lowercasing and removing spaces and hyphens. Keep first spelling per normalized key. Use the track artist, not album artist. Ignore stale completions. Show mix_empty for an empty map.
2. Normalize by trimming, decomposing to NFD, removing acute, grave, circumflex and diaeresis combining marks only on Latin A E I O U Y in either case, recomposing NFC and lowercasing locale-independently. Preserve ñ, Japanese marks, punctuation, plus signs and longer names. Compare normalized keys in UTF-16 order for Android parity. Keep this scoped to mixes and search.
3. Show teal Artist Radio picker, white Search artists field fixed above a scrollable list, up to seven 48 pt rows visible, localized Cancel. Start with the keyboard hidden. Filter on every edit by normalized **substring** of the precomputed keys. No additional catalog or network access. Reset to the first result. A visible × clears nonempty input and keeps focus. Show No matching artists on zero results. Keep controls accessible above the keyboard.
4. Selecting the displayed result dismisses the picker and opens **Artist Radio · {artist}**. Use the filtered item itself, never the original array offset. Refresh preserves the seed artist. This is a finite mix, not an endless queue. Related tracks require exact normalized genre overlap with at least one seed track. No genre inference, network radio or background replenishment.

## Data and ranking

Use Resonance/Views/SmartPlaylistViews.swift for presentation and Resonance/Services/SmartPlaylistStore.swift for snapshots. Keep the evaluator pure and cancellable. Keep PlayerController as playback owner. Preserve local and remote stores, artwork caches and history. Avoid playback engine changes.

**Important porting difference** at 039a050. SmartSnapshot.rows(source: 0) skips an already downloaded remote item. For mixes, feed separate local and streaming rows in that order so a remote favorite, rating or play count survives on the preferred local copy. Do not alter ordinary Smart Playlist evaluation.

- Capture a single now, indexed local tracks, indexed streaming songs, source-specific favorites, selected and detected audiobook album keys, recent IDs and scoped history. No scans, hydration or per-row I/O. Cancel superseded work and discard late results after navigation.
- First occurrences by scoped ID win. Count a row as a book when its lowercase trimmed album owner and album key is marked, or the genre matches the picker audiobook rule. Omit books before merging. Use max of provider and local last-played timestamps. Plays are max of provider count, local count and 1 if last-played or recently seen. A recent ID alone does not invent a last-played date. Explicit local stars including 0 override server stars per source.
- Duplicate key in order is track artist, effective album owner, album title, track title and disc number. Normalize text to NFC, collapse whitespace, trim and lowercase. Do not strip accents from this key. Missing or unknown title/album/artist falls back to scoped ID. Track numbers must agree unless either is unknown (≤0). Keep the first compatible playable row and its actual ID and tags. OR favorites and take max of plays, stars and last across copies. Never sum duplicate counts, compare filenames or delete files.
- Compute artist and genre preference totals over the merged music before candidate filtering. Use the search key for artist, whitespace-normalized lowercase genre for genre. Ignore empty genres for affinity. All weighting and eligibility are below. On Repeat uses lifetime plays ≥2 and most recent play under 30 elapsed days, not two plays within a rolling month. Rediscover includes exactly 90 days. Suppress 1–2 stars except favorites. Favorites Mix includes a favorite even without stars, or rating ≥4. Caps can produce fewer than 30 results.
- Recompute on open with variation 0. Increment variation only on Refresh results in the current detail. The seed changes with local calendar day. No midnight job. Preserve input order and stable ties. For Swift use signed epoch milliseconds, floor division and Double. Java String.hashCode accumulates 31 × hash + UTF-16 unit with wrapping Int32. Sign extend to Int64. Java Random initializes (seed XOR 0x5DEECE66D) AND ((1 << 48) - 1). Each draw updates state with wrapping multiply by 0x5DEECE66D plus 11 masked to 48 bits. nextDouble uses high 26 bits from one draw then high 27 from the next, joined and divided by 2^53. Draw once per eligible song. Prefer a different artist when possible. The first radio track prefers the seed. Do not re-sort by score after spacing.

## Acceptance

- Fixture rows are synthetic in encounter order, zero days means never in this fixture. R is the remote equivalent of A, H a book. All other IDs represent distinct recordings. Expected order was generated with the Java code below using synthetic facts and explicit identity matches at UTC. Compare all 14 arrays including variation 1. Live devices need identical metadata, history, order and date for identical results.
- Verify 30 total, at most 4 per artist or 10 in radio, no book leakage, stable reopen with unchanged facts, and a depleted catalog returning fewer songs. No background downloads. Automatic offline downloads remain a separate pending feature.
- Check favorite without rating, 4 stars without favorite, 5 then clear, track skip and return, restart, offline sync failure and cancel. Verify long press never toggles a heart. Test partial mixed-case search, Lucia/Lucía, Queen/Queen+, an empty result and clear, then select the second filtered result. Test a narrow screen with keyboard and both mini-player docks.
- Android emulator verified the heart, ratings, picker and filtered selection. Android unit comparison covered accented search. The test APK was installed on Samsung. No live server mutations or iOS runtime verification were part of this handoff.

## Android selection code

~~~java
package com.pacospicman.meikyo.mobile;

import java.util.*;
import com.pacospicman.meikyo.mobile.CatalogRepository.Track;
import com.pacospicman.meikyo.mobile.SmartLists.Definition;
import com.pacospicman.meikyo.mobile.SmartLists.Facts;

/** Evaluated only when opened, using the existing index and a snapshot of listening history. */
final class PersonalizedMixes {
    enum Kind { DAILY, REPEAT, REDISCOVER, DEEP, HIDDEN, FAVORITES, RADIO }
    static final long DAY=86400000L;
    static final int SIZE=30;
    private static final class Song {
        final Track track;
        final String artist,genre;
        boolean favorite;
        int plays,stars;
        long last;
        double score;
        Song(Facts row) {
            track=row.t;
            artist=ArtistNames.key(track.artist);
            genre=TrackIdentity.normalize(track.genre);
            merge(row);
        }
        void merge(Facts row) {
            favorite |= row.favorite;
            plays=Math.max(plays,row.plays);
            stars=Math.max(stars,row.stars);
            last=Math.max(last,row.last);
        }
        double preference() {
            return (favorite?5:0)+Math.max(0,stars-3)*2+Math.min(4,Math.log1p(plays));
        }
    }

    static List<Track> select(Definition d,List<Facts> rows,long now) {
        // Local rows arrive first. Keep that playable copy and combine both sources' signals.
        Map<String,List<Song>> copies=new HashMap<>();
        List<Song> songs=new ArrayList<>();
        for(Facts row:rows){
            if(Thread.currentThread().isInterrupted())return Collections.emptyList();
            if(row.book)continue;
            String key=TrackIdentity.key(row.t);
            List<Song> group=copies.computeIfAbsent(key.isEmpty()?row.key:key,k->new ArrayList<>());
            Song match=null;
            for(Song other:group)if(TrackIdentity.compatible(other.track,row.t)){match=other;break;}
            if(match!=null){match.merge(row);continue;}
            Song song=new Song(row);
            group.add(song);
            songs.add(song);
        }
        String seed=ArtistNames.key(d.seedArtist);
        Set<String> related=new HashSet<>();
        Map<String,Double> artists=new HashMap<>(),genres=new HashMap<>();
        for(Song s:songs){
            if(s.artist.equals(seed)&&!s.genre.isEmpty())related.add(s.genre);
            double p=s.preference();
            if(p<=0)continue;
            artists.merge(s.artist,p,Double::sum);
            if(!s.genre.isEmpty())genres.merge(s.genre,p,Double::sum);
        }
        long day=Math.floorDiv(now+TimeZone.getDefault().getOffset(now),DAY);
        Random random=new Random(day*1000003L+d.variation*9973L+d.mix.ordinal()*331L+seed.hashCode());
        List<Song> ranked=new ArrayList<>();
        for(Song s:songs){
            if(Thread.currentThread().isInterrupted())return Collections.emptyList();
            long age=s.last>0?Math.max(0,(now-s.last)/DAY):Long.MAX_VALUE;
            double artist=artists.getOrDefault(s.artist,0d);
            double affinity=1+Math.log1p(artist)+0.5*Math.log1p(genres.getOrDefault(s.genre,0d));
            double weight;
            switch(d.mix){
                case REPEAT:
                    if(age>=30||s.plays<2)continue;
                    weight=Math.log1p(s.plays)*10/(3+age); break;
                case REDISCOVER:
                    if(s.last<=0||age<90)continue;
                    weight=1+s.preference(); break;
                case DEEP:
                    if(artist<1||s.plays>1||s.favorite||s.stars>=4)continue;
                    weight=affinity; break;
                case HIDDEN:
                    if(s.plays>0||s.favorite||s.stars>0)continue;
                    weight=affinity; break;
                case FAVORITES:
                    if(!s.favorite&&s.stars<4)continue;
                    weight=1+s.preference(); break;
                case RADIO:
                    if(!s.artist.equals(seed)&&!related.contains(s.genre))continue;
                    weight=s.artist.equals(seed)?5:1+s.preference()/4; break;
                default:
                    weight=affinity+(s.plays==0?2:s.preference());
                    if(age<1)weight*=0.5;
            }
            if(s.stars>0&&s.stars<=2&&!s.favorite)continue;
            // Weighted sampling without replacement, stable for the day until manual refresh.
            s.score=-Math.log(1-random.nextDouble())/weight;
            ranked.add(s);
        }
        ranked.sort(Comparator.comparingDouble(s->s.score));
        List<Track> result=new ArrayList<>();
        Map<String,Integer> counts=new HashMap<>();
        String previous=null;
        int cap=d.mix==Kind.RADIO?10:4;
        while(result.size()<SIZE&&!ranked.isEmpty()){
            int next=-1;
            for(int i=0;i<ranked.size();i++){
                Song s=ranked.get(i);
                if(counts.getOrDefault(s.artist,0)>=cap)continue;
                if(next<0)next=i;
                if(!s.artist.equals(previous)&&(result.size()>0||d.mix!=Kind.RADIO||s.artist.equals(seed))){
                    next=i;break;
                }
            }
            if(next<0)break;
            Song pick=ranked.remove(next);
            previous=pick.artist;
            counts.merge(previous,1,Integer::sum);
            result.add(pick.track);
        }
        return result;
    }
}
~~~
