#!/usr/bin/env bash
# Installs the pinned Ansible collections from git instead of Ansible Galaxy,
# so a Galaxy outage can't block CD. Each one comes from its pull mirror in
# Gitea, or from GitHub if Gitea is down or hasn't synced the tag yet. Extra
# args are passed to `ansible-galaxy collection install` (e.g. -p DIR, --force).
#
# Not a requirements.yml with `type: git`: for a pinned tag, ansible-galaxy
# clones the full history, which takes minutes. These clones are shallow.
set -euo pipefail

# <repo> <tag>. --no-deps is used below, so list every dependency here, and
# add a pull mirror for each new repo to the Gitea org `mirrors`.
collections=(
  "community.crypto 3.1.1"
  "community.docker 5.0.6"
  "community.library_inventory_filtering 1.1.5" # needed by community.docker
  "ansible.posix 2.2.2"
)

# Tried in order.
sources=(
  https://gitea.internal.joshquinto.com/mirrors
  https://github.com/ansible-collections
)

# Fail on a missing or private repo instead of asking for a login.
export GIT_TERMINAL_PROMPT=0

galaxy="$(cd "$(dirname "$0")/.." && pwd)/venv/bin/ansible-galaxy"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch() { # <repo> <tag>
  local source
  for source in "${sources[@]}"; do
    rm -rf "${tmp:?}/$1"
    # The timeout keeps a source that hangs from blocking the next one.
    if timeout 60 git -c advice.detachedHead=false clone --quiet --depth 1 \
      --branch "$2" "$source/$1.git" "$tmp/$1"; then
      echo "$1 $2: from $source"
      return
    fi
    echo "$1 $2: not available from $source" >&2
  done
  return 1
}

pids=()
dirs=()
for entry in "${collections[@]}"; do
  read -r repo tag <<<"$entry"
  fetch "$repo" "$tag" &
  pids+=("$!")
  dirs+=("$tmp/$repo/")
done
# Wait one by one: a bare `wait` would hide a failed clone.
for pid in "${pids[@]}"; do wait "$pid"; done

"$galaxy" collection install --no-deps "$@" "${dirs[@]}"
