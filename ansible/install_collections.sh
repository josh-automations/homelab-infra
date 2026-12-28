#!/usr/bin/env bash
# Installs the pinned Ansible collections from GitHub instead of Ansible
# Galaxy, so a Galaxy outage can't block CD. Extra args are passed to
# `ansible-galaxy collection install` (e.g. -p DIR, --force).
#
# Not a requirements.yml with `type: git`: for a pinned tag, ansible-galaxy
# clones the full history, which takes minutes. These clones are shallow.
set -euo pipefail

# <repo> <tag>. --no-deps is used below, so list every dependency here.
collections=(
  "community.crypto 3.1.1"
  "community.docker 5.0.6"
  "community.library_inventory_filtering 1.1.5" # needed by community.docker
  "ansible.posix 2.2.2"
)

galaxy="$(cd "$(dirname "$0")/.." && pwd)/venv/bin/ansible-galaxy"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

pids=()
dirs=()
for entry in "${collections[@]}"; do
  read -r repo tag <<<"$entry"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" \
    "https://github.com/ansible-collections/$repo.git" "$tmp/$repo" &
  pids+=("$!")
  dirs+=("$tmp/$repo/")
done
# Wait one by one: a bare `wait` would hide a failed clone.
for pid in "${pids[@]}"; do wait "$pid"; done

"$galaxy" collection install --no-deps "$@" "${dirs[@]}"
