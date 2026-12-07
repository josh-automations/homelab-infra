#!/usr/bin/env bash
# Set track languages and default/forced flags on the source files, as the
# manifest's "tracks" objects say. Header-only edit via mkvpropedit; no remux.
#
# Usage: apply_tracks.sh <manifest.json> [--apply]
#   Without --apply: print the mkvpropedit commands and change nothing.
#   With --apply: record each file's current values in <manifest>.orig.json
#   (first recording wins, so re-runs keep the true originals), then edit.
#   undo_tracks.sh restores from that file.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need jq

manifest="${1:-}"; mode="${2:-}"
[[ -n "$manifest" ]] || die "usage: apply_tracks.sh <manifest.json> [--apply]"
[[ -z "$mode" || "$mode" == --apply ]] || die "unknown option: $mode"
check_manifest "$manifest"

apply=0
if [[ "$mode" == --apply ]]; then
  apply=1
  need mkvmerge "install mkvtoolnix: sudo apt install mkvtoolnix"
  need mkvpropedit "install mkvtoolnix: sudo apt install mkvtoolnix"
fi

orig="${manifest%.json}.orig.json"
if [[ $apply -eq 1 && ! -f "$orig" ]]; then echo '{}' > "$orig"; fi

# Current values of the selectors we are about to touch, as a "tracks" object.
current_values() {
  local f="$1" sels="$2"
  mkvmerge -J "$f" | jq -c --argjson sels "$sels" '
    def sel(t): if t == "audio" then "a" elif t == "subtitles" then "s" elif t == "video" then "v" else "?" end;
    [ .tracks | group_by(.type)[] | to_entries[]
      | {key: (sel(.value.type) + ((.key + 1) | tostring)),
         value: {language: (.value.properties.language // "und"),
                 default: (if .value.properties.default_track then 1 else 0 end),
                 forced: (if .value.properties.forced_track then 1 else 0 end),
                 name: (.value.properties.track_name // "")}} ]
    | from_entries
    | with_entries(select(.key as $k | $sels | index($k)))'
}

count=0
while IFS= read -r -d '' entry; do
  src=$(jq -r '.src' <<<"$entry")
  tracks=$(jq -c '.tracks // {}' <<<"$entry")
  [[ "$tracks" != "{}" ]] || continue
  args=()
  while IFS= read -r -d '' a; do args+=("$a"); done < <(tracks_to_args <<<"$tracks")

  if [[ $apply -eq 0 ]]; then
    show_cmd mkvpropedit "$src" "${args[@]}"
  else
    sels=$(jq -c 'keys' <<<"$tracks")
    cur=$(current_values "$src" "$sels")
    missing=$(jq -r --argjson cur "$cur" 'keys - ($cur | keys) | .[]' <<<"$tracks")
    [[ -z "$missing" ]] || die "$src has no track(s): $missing"
    tmp=$(mktemp)
    jq --arg f "$src" --argjson cur "$cur" 'if has($f) then . else .[$f] = $cur end' "$orig" > "$tmp" && mv "$tmp" "$orig"
    printf '>> %s\n' "$src"
    mkvpropedit "$src" "${args[@]}" >/dev/null
  fi
  count=$((count + 1))
done < <(jq -j '.files[] | tojson + "\u0000"' "$manifest")

if [[ $apply -eq 0 ]]; then
  printf '\n(dry run: %d file(s); re-run with --apply to edit)\n' "$count"
else
  printf '\nedited %d file(s); originals saved in %s\n' "$count" "$orig"
fi
