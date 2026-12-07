# shellcheck shell=bash
# Shared helpers for the jellyfin-import scripts. Source, don't execute.

set -euo pipefail

JF_HOST="${JF_HOST:-nfs.internal.joshquinto.com}"
JF_ROOT="${JF_ROOT:-/srv/data/media}"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "'$1' not found${2:+ ($2)}"; }

# Validate a manifest: JSON shape, src files exist, dest paths are relative and safe.
check_manifest() {
  local m="$1"
  [[ -f "$m" ]] || die "manifest not found: $m"
  jq -e '.files | type == "array"' "$m" >/dev/null || die "manifest has no .files array"
  local bad
  bad=$(jq -r '
    [.files[], (.nfo // [])[]]
    | map(.dest)
    | map(select(. == null or startswith("/") or test("(^|/)\\.\\.(/|$)")))
    | .[]' "$m")
  [[ -z "$bad" ]] || die "unsafe or missing dest paths:"$'\n'"$bad"
  local dups
  dups=$(jq -r '[.files[].dest, ((.nfo // [])[].dest)] | group_by(.) | map(select(length > 1) | .[0]) | .[]' "$m")
  [[ -z "$dups" ]] || die "duplicate dest paths:"$'\n'"$dups"
  local missing=0 src
  while IFS= read -r -d '' src; do
    [[ -f "$src" ]] || { printf 'missing src: %s\n' "$src" >&2; missing=1; }
  done < <(jq -j '.files[].src + "\u0000"' "$m")
  [[ $missing -eq 0 ]] || die "some source files are missing"
}

# Turn a manifest "tracks" object for one file into mkvpropedit arguments, NUL-separated.
# Input: JSON object like {"a1":{"language":"jpn","default":1},...}
tracks_to_args() {
  jq -j '
    to_entries[]
    | "--edit\u0000track:\(.key)\u0000"
      + ([ (if .value.language != null then "language=\(.value.language)" else empty end),
           (if .value.default  != null then "flag-default=\(.value.default)" else empty end),
           (if .value.forced   != null then "flag-forced=\(.value.forced)" else empty end),
           (if .value.name     != null and .value.name != "" then "name=\(.value.name)" else empty end) ]
         | map("--set\u0000" + . + "\u0000") | join(""))
      + (if .value.name == "" then "--delete\u0000name\u0000" else "" end)'
}

# Print a command line with shell quoting, for dry runs.
show_cmd() { printf '%q ' "$@"; printf '\n'; }
