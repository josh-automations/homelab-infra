#!/usr/bin/env bash
# Restore track languages, names and flags recorded by apply_tracks.sh.
#
# Usage: undo_tracks.sh <manifest.json> [--apply]
#   Reads <manifest>.orig.json. Without --apply, only prints the commands.
#   After a successful --apply, the .orig.json is renamed to .orig.json.undone.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need jq

manifest="${1:-}"; mode="${2:-}"
[[ -n "$manifest" ]] || die "usage: undo_tracks.sh <manifest.json> [--apply]"
[[ -z "$mode" || "$mode" == --apply ]] || die "unknown option: $mode"
orig="${manifest%.json}.orig.json"
[[ -f "$orig" ]] || die "nothing to undo: $orig not found"
[[ "$mode" == --apply ]] && need mkvpropedit "install mkvtoolnix: sudo apt install mkvtoolnix"

count=0
while IFS= read -r -d '' entry; do
  src=$(jq -r '.key' <<<"$entry")
  [[ -f "$src" ]] || die "missing file: $src"
  args=()
  while IFS= read -r -d '' a; do args+=("$a"); done < <(jq -c '.value' <<<"$entry" | tracks_to_args)
  if [[ "$mode" == --apply ]]; then
    printf '<< %s\n' "$src"
    mkvpropedit "$src" "${args[@]}" >/dev/null
  else
    show_cmd mkvpropedit "$src" "${args[@]}"
  fi
  count=$((count + 1))
done < <(jq -j 'to_entries[] | tojson + "\u0000"' "$orig")

if [[ "$mode" == --apply ]]; then
  mv "$orig" "$orig.undone"
  printf '\nrestored %d file(s)\n' "$count"
else
  printf '\n(dry run: %d file(s); re-run with --apply to restore)\n' "$count"
fi
