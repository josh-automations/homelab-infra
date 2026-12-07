#!/usr/bin/env bash
# Show the track layout of every .mkv under a folder (or of the given files),
# grouped so that files with an identical layout are listed once.
#
# Usage: probe.sh <dir-or-file>... [--json]
#   --json  print one JSON object per file instead of the grouped table
#
# Per track: mkvpropedit selector (a1, s2, ...), mkvmerge id, codec, language,
# name, default/forced flags, and for subtitles the event count (fewer events
# usually means a Signs & Songs track).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need mkvmerge "install mkvtoolnix: sudo apt install mkvtoolnix"
need jq

json=0
paths=()
for a in "$@"; do
  if [[ "$a" == --json ]]; then json=1; else paths+=("$a"); fi
done
[[ ${#paths[@]} -gt 0 ]] || die "usage: probe.sh <dir-or-file>... [--json]"

# One compact JSON line per file: {file, tracks:[...]}
probe_file() {
  mkvmerge -J "$1" | jq -c --arg f "$1" '
    def sel(t): if t == "audio" then "a" elif t == "subtitles" then "s" elif t == "video" then "v" else "?" end;
    {file: $f,
     tracks: ( .tracks
       | group_by(.type)
       | map(to_entries | map(.value + {sel: (sel(.value.type) + ((.key + 1) | tostring))}))
       | flatten
       | sort_by(.id)
       | map({sel, id, type, codec,
              language: (.properties.language // "und"),
              name: (.properties.track_name // ""),
              default: (if .properties.default_track then 1 else 0 end),
              forced: (if .properties.forced_track then 1 else 0 end),
              events: (.properties.tag_number_of_frames // null)}) )}'
}

lines=()
while IFS= read -r -d '' f; do
  lines+=("$(probe_file "$f")")
done < <(find "${paths[@]}" -type f -iname '*.mkv' -print0 | sort -z)

[[ ${#lines[@]} -gt 0 ]] || die "no .mkv files found"

if [[ $json -eq 1 ]]; then
  printf '%s\n' "${lines[@]}"
  exit 0
fi

# Group by layout signature (everything except per-file event counts and flags).
printf '%s\n' "${lines[@]}" | jq -rs '
  group_by(.tracks | map([.sel, .codec, .language, .name]))
  | to_entries[]
  | "== Layout \(.key + 1): \(.value | length) file(s)",
    "   sel  id  type       codec                    lang  def frc events  name",
    (.value[0].tracks[] |
      "   \(.sel | . + "    " | .[0:4]) \(.id | tostring | . + "   " | .[0:3]) \(.type | . + "          " | .[0:10]) \(.codec | . + "                        " | .[0:24]) \(.language | . + "     " | .[0:5]) \(.default)   \(.forced)   \((.events // "-") | tostring | . + "       " | .[0:7]) \(.name)"),
    "   files:",
    (.value[] | "     \(.file)"),
    (if (.value | map(.tracks | map([.default, .forced])) | unique | length) > 1
     then "   note: default/forced flags differ between files in this layout" else empty end),
    ""'
