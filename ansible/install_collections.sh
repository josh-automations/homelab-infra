#!/usr/bin/env bash
# Installs the collections pinned in collections.txt from git instead of Ansible
# Galaxy, so a Galaxy outage can't block CD. Each one comes from its pull mirror
# in Gitea, or from GitHub if Gitea is down, hasn't synced the tag yet, or has a
# different commit for it. Extra args are passed to
# `ansible-galaxy collection install` (e.g. -p DIR, --force).
#
# Not a requirements.yml with `type: git`: for a pinned tag, ansible-galaxy
# clones the full history, which takes minutes. These clones are shallow.
set -euo pipefail

# Tried in order.
sources=(
  https://gitea.internal.joshquinto.com/mirrors
  https://github.com/ansible-collections
)

# Fail on a missing or private repo instead of asking for a login.
export GIT_TERMINAL_PROMPT=0

here="$(cd "$(dirname "$0")" && pwd)"
galaxy="$here/../venv/bin/ansible-galaxy"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch() { # <repo> <tag> <commit>
  local source got
  for source in "${sources[@]}"; do
    rm -rf "${tmp:?}/$1"
    # The timeout keeps a source that hangs from blocking the next one.
    if ! timeout 60 git -c advice.detachedHead=false clone --quiet --depth 1 \
      --branch "$2" "$source/$1.git" "$tmp/$1"; then
      echo "$1 $2: not available from $source" >&2
      continue
    fi
    got=$(git -C "$tmp/$1" rev-parse HEAD)
    if [[ $got != "$3" ]]; then
      echo "$1 $2: WRONG COMMIT from $source: got $got, pinned $3" >&2
      continue
    fi
    echo "$1 $2: from $source"
    return
  done
  return 1
}

pids=()
dirs=()
while read -r repo tag commit; do
  [[ -z $repo || $repo == \#* ]] && continue
  [[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "$repo: no commit in collections.txt" >&2; exit 1; }
  fetch "$repo" "$tag" "$commit" &
  pids+=("$!")
  dirs+=("$tmp/$repo/")
done <"$here/collections.txt"
# Wait one by one: a bare `wait` would hide a failed clone.
for pid in "${pids[@]}"; do wait "$pid"; done

"$galaxy" collection install --no-deps "$@" "${dirs[@]}"
