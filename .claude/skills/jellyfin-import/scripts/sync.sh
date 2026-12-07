#!/usr/bin/env bash
# Copy the manifest's files to the media share under their new names, and
# write its NFO files. Talks to the NFS VM directly, never to docker_prod.
#
# Usage: sync.sh <manifest.json> [--apply] [--overwrite] | sync.sh <manifest.json> --verify
#   (default)    dry run: show, per file, NEW / SAME (skip) / CONFLICT
#   --apply      copy NEW files and write NFOs; CONFLICT files are skipped
#   --overwrite  with --apply, also replace CONFLICT files (size differs, or
#                same name re-pushed after a track edit; see SKILL.md)
#   --verify     compare remote sizes with local sizes; exit 1 on any mismatch
#
# Env: JF_HOST (default nfs.internal.joshquinto.com), JF_ROOT (default
# /srv/data/media), JF_SUDO=1 to write as root and chown to 1000:1000 (use
# only if the SSH user's uid on the NFS VM is not 1000).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need jq; need rsync; need ssh

manifest="${1:-}"; shift || true
[[ -n "$manifest" ]] || die "usage: sync.sh <manifest.json> [--apply] [--overwrite] | --verify"
apply=0; overwrite=0; verify=0
for a in "$@"; do
  case "$a" in
    --apply) apply=1 ;;
    --overwrite) overwrite=1 ;;
    --verify) verify=1 ;;
    *) die "unknown option: $a" ;;
  esac
done
[[ $overwrite -eq 0 || $apply -eq 1 ]] || die "--overwrite needs --apply"
check_manifest "$manifest"

sock_dir=$(mktemp -d)
ssh_opts=(-o ControlMaster=auto -o "ControlPath=$sock_dir/%C" -o ControlPersist=60)
cleanup() { ssh "${ssh_opts[@]}" -O exit "$JF_HOST" >/dev/null 2>&1 || true; rm -rf "$sock_dir"; }
trap cleanup EXIT

rsh() { ssh "${ssh_opts[@]}" "$JF_HOST" "$@"; }

# Remote sizes of every dest path that already exists: "<size>\t<dest>" lines.
# Paths go over stdin, so no remote quoting of user paths is needed.
remote_sizes() {
  jq -r '.files[].dest' "$manifest" | rsh "root=$(printf '%q' "$JF_ROOT")"'
    while IFS= read -r p; do
      if [ -f "$root/$p" ]; then printf "%s\t%s\n" "$(stat -c %s -- "$root/$p")" "$p"; fi
    done'
}

declare -A remote=()
while IFS=$'\t' read -r size dest; do remote["$dest"]="$size"; done < <(remote_sizes)

rsync_opts=(-a -s --mkpath --partial --chmod=D755,F644 -e "ssh ${ssh_opts[*]}")
if [[ "${JF_SUDO:-0}" == 1 ]]; then rsync_opts+=(--rsync-path="sudo rsync" --chown=1000:1000); fi

new=0; same=0; conflict=0; copied=0; mismatch=0
while IFS= read -r -d '' -u 3 src && IFS= read -r -d '' -u 3 dest; do
  lsize=$(stat -c %s -- "$src")
  rsize="${remote[$dest]:-}"

  if [[ $verify -eq 1 ]]; then
    if [[ "$rsize" == "$lsize" ]]; then printf 'OK        %s\n' "$dest"
    else printf 'MISMATCH  %s (local %s, remote %s)\n' "$dest" "$lsize" "${rsize:-missing}"; mismatch=$((mismatch + 1)); fi
    continue
  fi

  if [[ -z "$rsize" ]]; then status=NEW; new=$((new + 1))
  elif [[ "$rsize" == "$lsize" ]]; then status=SAME; same=$((same + 1))
  else status=CONFLICT; conflict=$((conflict + 1)); fi
  printf '%-9s %s\n          <- %s\n' "$status" "$dest" "$src"

  if [[ $apply -eq 1 ]] && [[ $status == NEW || $overwrite -eq 1 ]]; then
    rsync "${rsync_opts[@]}" --info=progress2 -- "$src" "$JF_HOST:$JF_ROOT/$dest"
    copied=$((copied + 1))
  fi
done 3< <(jq -j '.files[] | .src + "\u0000" + .dest + "\u0000"' "$manifest")

if [[ $verify -eq 1 ]]; then
  printf '\n%d mismatch(es)\n' "$mismatch"
  [[ $mismatch -eq 0 ]] || exit 1
  exit 0
fi

# NFO files: small, always (re)written on --apply.
nfo_count=$(jq '(.nfo // []) | length' "$manifest")
for ((i = 0; i < nfo_count; i++)); do
  dest=$(jq -r ".nfo[$i].dest" "$manifest")
  printf 'NFO       %s\n' "$dest"
  if [[ $apply -eq 1 ]]; then
    path="$JF_ROOT/$dest"
    prefix=""; [[ "${JF_SUDO:-0}" == 1 ]] && prefix="sudo "
    jq -r ".nfo[$i].content" "$manifest" | rsh "${prefix}mkdir -p -- $(printf '%q' "$(dirname "$path")") && ${prefix}tee -- $(printf '%q' "$path") >/dev/null && ${prefix}chmod 644 -- $(printf '%q' "$path")${prefix:+ && sudo chown 1000:1000 -- $(printf '%q' "$path")}"
  fi
done

printf '\nNEW %d, SAME %d (skipped), CONFLICT %d, NFO %d\n' "$new" "$same" "$conflict" "$nfo_count"
if [[ $apply -eq 1 ]]; then
  printf 'copied %d file(s)\n' "$copied"
  [[ $conflict -eq 0 || $overwrite -eq 1 ]] || printf 'conflicts were skipped; re-run with --apply --overwrite after checking them\n'
else
  printf '(dry run; re-run with --apply to copy)\n'
fi
