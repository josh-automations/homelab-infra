---
name: jellyfin-import
description: Import local series or movies into the homelab Jellyfin library. Renames them to Jellyfin/TMDB conventions (S01E01, Specials/S00Exx, year and tmdbid in folder names), sets default audio and subtitle tracks with mkvpropedit, and copies them to the media share on the NFS VM. Use when the user wants to add, organize, rename, copy or upload shows, anime or movies to Jellyfin, or to fix their default audio or subtitle tracks. Also covers re-running a single step (probe tracks, fix tracks, sync, verify).
---

# Jellyfin import

Local files (usually on a Windows drive, `/mnt/<letter>/...` in WSL) → renamed, track-fixed → `nfs.internal.joshquinto.com:/srv/data/media`, which Jellyfin on `docker_prod` reads read-only as `/media`.

Read `reference.md` (next to this file) before step 2. It holds the naming rules, the library layout and the track policy.

Scripts are in `scripts/` next to this file. Each one does nothing until it gets `--apply`.

| Script | Does |
|---|---|
| `probe.sh <dir>...` | Track table per layout group (`--json` for raw) |
| `apply_tracks.sh <manifest> [--apply]` | Header-only `mkvpropedit` edits on the **source** files; saves originals to `<manifest>.orig.json` |
| `undo_tracks.sh <manifest> [--apply]` | Restores from `.orig.json` |
| `sync.sh <manifest> [--apply] [--overwrite]` | rsync each file to its new name; writes NFOs. `--verify` compares sizes |

## Guardrails
- Never delete, move or rename the source files. The only change to them is the header-only track edit, which can be undone.
- Never run anything on `docker_prod` and never touch the stacks. Only the NFS VM is written to.
- Before `apply_tracks.sh --apply`: get the user's approval of the manifest.
- Before `sync.sh --apply`: show the dry run and get confirmation again. This step sends data to the server.
- Never use `--overwrite` without asking. Show the CONFLICT lines first.
- If a step fails, stop and report the output. Don't improvise around it.

## Prerequisites (check once per session)
- `mkvmerge`, `mkvpropedit` installed. If missing, tell the user to run `sudo apt install mkvtoolnix`.
- `ssh nfs.internal.joshquinto.com 'id -u'` prints `1000`. If not, run `sync.sh` with `JF_SUDO=1`. If SSH fails, stop and tell the user. The NFS VM may not be reachable from their network.

## Workflow

### 1. Scan
`find "<src>" -type f | sort`, then `scripts/probe.sh "<src>"`. Note every layout group. Different releases (OVAs, movies, later seasons) often have a different track order.

### 2. Identify
For each series or film, find the TMDB entry. Use the web-fetch agent or WebFetch on `https://www.themoviedb.org/search?query=...`, then the show's `/season/1`, `/season/0` (specials) pages, or the movie page. Record:
- title as TMDB writes it, first-air or release year, TMDB id
- episode count per season; must match the files
- Season 0 numbering for OVAs, shorts, recaps and alternate episodes

Then decide each file's destination using `reference.md`:
- **Anime** goes in `Anime/Series` or `Anime/Movies`.
- **Everything else** goes in `Shows` or `Movies`.
- **Sequel series** (Steins;Gate 0) are separate series if TMDB lists them separately.
- **Films** go in a Movies library, not in Specials.

If a file can't be matched with confidence, list it and ask. Don't guess.

### 3. Track plan
For each layout group, map the tracks using the policy in `reference.md`. Classify subtitle tracks by name first, then by event count. If it is still unclear, extract a few lines (see `reference.md`) or ask the user. For non-anime imports, ask the user which policy to use.

### 4. Manifest → approval
Write `~/.local/share/jellyfin-import/<slug>.json` (create the folder). Format:

```json
{
  "files": [
    { "src": "/mnt/d/Anime/Steins;Gate/[Anime Time] Steins;Gate - 01.mkv",
      "dest": "Anime/Series/Steins;Gate (2011) [tmdbid-NNNNN]/Season 01/Steins;Gate S01E01.mkv",
      "tracks": { "a1": {"language": "jpn", "default": 1},
                  "a2": {"language": "eng", "default": 0},
                  "s1": {"language": "eng", "default": 1, "forced": 0, "name": "English"},
                  "s2": {"language": "eng", "default": 0, "forced": 1, "name": "Signs & Songs"} } }
  ],
  "nfo": [
    { "dest": "Anime/Series/Steins;Gate (2011) [tmdbid-NNNNN]/Specials/Steins;Gate S00E06.nfo",
      "content": "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<episodedetails>...</episodedetails>\n" }
  ]
}
```

- `dest` is relative to the share root: no leading `/`, no `..`.
- Track selectors: `aN` is the Nth audio track and `sN` the Nth subtitle track, counted from 1 as `probe.sh` shows. Keys are `language`, `default`, `forced` and `name`, all optional. Omit `tracks` to leave a file alone.
- Generate the `files` array with jq or a short script, not by hand, when there are many episodes.

Show the user a compact table: source name → dest, grouped per series and season, and the track plan per layout group. **Wait for approval.**

### 5. Fix tracks
`scripts/apply_tracks.sh <manifest>` (dry run) → `--apply` → `scripts/probe.sh <src>` to confirm. To revert: `scripts/undo_tracks.sh <manifest> --apply`.

### 6. Copy
`scripts/sync.sh <manifest>` (dry run: NEW / SAME / CONFLICT per file). Show the summary, confirm, then run `--apply` as a **background** Bash command, because copies of tens of GB take a while.
- **SAME** means same name and size; it is skipped.
- Re-running after a track edit to files already on the server shows them as SAME, because a header edit keeps the size. Re-push those only with `--apply --overwrite` after asking.

### 7. Verify and hand off
`scripts/sync.sh <manifest> --verify` must report 0 mismatches. Then tell the user to:
- run **Scan All Libraries**, or scan the one library, in the Jellyfin dashboard
- turn on **Display specials within seasons** on the Anime library if NFOs with `airsbefore_*` were written
- check that the TMDB match is right. With `[tmdbid-…]` in the folder name it should be.

On the first import, also tell the user to create the libraries in `reference.md` if they don't exist yet.
