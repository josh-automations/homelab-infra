# Jellyfin import reference

## Library layout (share root `/srv/data/media`, `/media` in Jellyfin)

```
Anime/Series/   → library "Anime"         type Shows
Anime/Movies/   → library "Anime Movies"  type Movies
Shows/          → library "Shows"         type Shows
Movies/         → library "Movies"        type Movies
```

A Jellyfin library has one content type, and that type decides how folders are parsed. Never put a film in a Shows library, or episodes in a Movies library. Anime films go in `Anime/Movies` even when they are sequels to a series.

## Naming (TMDB provider)

**Series**
```
Anime/Series/<Title> (<first-air year>) [tmdbid-<id>]/
  Season 01/<Title> S01E01.mkv
  Season 02/<Title> S02E01.mkv
  Specials/<Title> S00E01.mkv
```
- Title as TMDB writes it. Replace characters that are illegal on Windows/SMB (`: * ? " < > | \ /`) with ` -` or remove them. `;` is fine.
- Season and episode numbers follow **TMDB's** seasons, not the release's. A "Season 2" release that TMDB counts as a separate show becomes its own series folder. A long show TMDB splits into seasons gets split the same way.
- Two-digit numbers (`S01E01`). Use three digits only when a season has 100 or more episodes.
- Multi-episode file: `<Title> S01E01-E02.mkv`.
- Specials: number them `S00Exx` exactly as TMDB's Season 0 does. If TMDB doesn't list a special, give it the next free number after TMDB's last one and tell the user it won't get metadata.

**Movies**
```
Anime/Movies/<Title> (<year>) [tmdbid-<id>]/<Title> (<year>).mkv
```

**External subtitles** sit next to the video, with the same base name: `<Title> S01E01.en.ass`, `<Title> S01E01.en.forced.ass`.

## Placing a special inside a season (NFO)

Put `<Title> S00Exx.nfo` next to the special. Use this when a special belongs at a point in the story, like an alternate episode or a mid-season OVA.

```xml
<?xml version="1.0" encoding="utf-8"?>
<episodedetails>
  <title>Episode title</title>
  <airsbefore_season>1</airsbefore_season>
  <airsbefore_episode>24</airsbefore_episode>
</episodedetails>
```
- For "after the whole season", use `<airsafter_season>1</airsafter_season>` instead.
- Only shown when the library has **Display specials within seasons** turned on.
- With this partial NFO, Jellyfin still fetches the rest of the metadata from TMDB.

## Track policy

Language codes are ISO 639-2: `jpn`, `eng`, `und`. Set `language` on every track you map, because release groups often leave `und`.

**Anime (default)**

| Track | language | default | forced |
|---|---|---|---|
| Japanese audio | jpn | 1 | – |
| Other audio (dub) | its language | 0 | – |
| Full English subs (dialogue) | eng | 1 | 0 |
| English Signs & Songs | eng | 0 | 1 |
| Other subs | their language | 0 | 0 |

- If there is only one English sub track and it is full dialogue: default 1, forced 0.
- If there is no Japanese audio, ask the user.
- Clear `default` on every audio and subtitle track you don't make default, so exactly one of each is default.

**Non-anime:** ask per import. The usual choice is original audio as default, with subs default only if the audio isn't English.

**What the user sets in Jellyfin to match** (Profile → Playback / Subtitles):
- preferred audio: Japanese
- preferred subtitle: English
- subtitle mode: Smart

**Telling full subs from Signs & Songs**
1. Track name: "Signs", "Songs", "S&S" or "Forced" means Signs & Songs. "Full", "Dialogue" or the group name usually means full subs.
2. Event count (the `events` column from `probe.sh`, when the muxer wrote statistics tags): full subs have hundreds of events per episode, Signs & Songs a few dozen.
3. If both are missing, extract and count:
   ```bash
   mkvextract "<file>" tracks <mkvmerge-id>:"<scratch-dir>/sub.ass" >/dev/null && grep -c '^Dialogue:' "<scratch-dir>/sub.ass"
   ```
   Put `<scratch-dir>` in the session scratchpad.
4. If it is still unclear, show the user a few lines of each track and ask.

## Gotchas
- After a track edit the file keeps the same size, so `sync.sh` shows it as SAME. Re-pushing needs `--overwrite`.
- Files on `/mnt/<letter>` are read through WSL's 9p bridge, which is slow. Probing many files takes a while.
- The NFS share is not backed up (Backrest backs up only named volumes). Keep the local originals until the user is satisfied.
