#!/usr/bin/env bash
# Scan every container image used by this repo with Trivy.
#
# Images are discovered from:
#   stacks/*/compose.yaml                  (CD stacks; skipped if .disabled exists)
#   ansible/config/*/compose.yaml[.j2]     (bootstrap services)
#   .gitea/workflows/*.yaml                (job containers)
#
# Usage: scripts/trivy_scan.sh [-s SEVERITY] [-t TIMEOUT] [-u] [-l] [-o DIR] [FILTER...]
#   -s SEVERITY  comma list for trivy --severity (default HIGH,CRITICAL)
#   -t TIMEOUT   per-image scan timeout, e.g. 30m (default 30m; trivy's own is 5m)
#   -u           ignore vulnerabilities with no fix available
#   -l           list images and pin status only; do not scan
#   -o DIR       also write a JSON report per image into DIR
#   FILTER       only images whose ref contains one of these substrings
#
# Private registry auth: set GITEA_REGISTRY_USER and GITEA_REGISTRY_TOKEN, or
# `docker login gitea.internal.joshquinto.com` beforehand.
#
# Exit status: 0 if every image is pinned and clean, 1 otherwise, 2 on usage error.

set -euo pipefail

PRIVATE_REGISTRY="gitea.internal.joshquinto.com"
# Floating on purpose: ci-image.yaml moves it only after a build passes its scan.
CI_IMAGE="$PRIVATE_REGISTRY/josh/homelab-ci:stable"
FINDINGS_EXIT=3 # distinguishes "vulnerabilities found" from trivy errors

# Prints "pinned" or the reason the ref is not pinned to a specific version.
pin_status() {
  local ref=$1 last tag
  if [[ $ref == *@sha256:* || $ref == "$CI_IMAGE" ]]; then
    echo pinned
    return
  fi
  last=${ref##*/} # tag lives after the last '/', so a registry port isn't a tag
  if [[ $last != *:* ]]; then
    echo "no tag"
    return
  fi
  tag=${last#*:}
  if [[ $tag == latest ]]; then
    echo "uses latest"
  elif [[ $tag != *[0-9]* ]]; then
    echo "floating tag '$tag'"
  else
    echo pinned
  fi
}

# Prints "<image>\t<source file>" for every image reference in the repo.
discover() {
  local f dir
  for f in stacks/*/compose.yaml ansible/config/*/compose.yaml ansible/config/*/compose.yaml.j2 .gitea/workflows/*.yaml; do
    [[ -f $f ]] || continue
    dir=$(dirname "$f")
    if [[ $f == stacks/* && -e $dir/.disabled ]]; then
      continue
    fi
    # `|| true`: a file with no image must not end the loop (set -e, pipefail).
    { grep -E '^[[:space:]]*image:' "$f" || true; } |
      sed -E 's/^[[:space:]]*image:[[:space:]]*//; s/[[:space:]]+#.*$//; s/^["'\'']//; s/["'\'']?[[:space:]]*$//' |
      while IFS= read -r img; do
        [[ -n $img ]] && printf '%s\t%s\n' "$img" "$f"
      done
  done
}

usage() {
  sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

main() {
  local severity="HIGH,CRITICAL" timeout="30m" ignore_unfixed=0 list_only=0 out_dir=""
  local opt
  while getopts ":s:t:ulo:h" opt; do
    case $opt in
      s) severity=$OPTARG ;;
      t) timeout=$OPTARG ;;
      u) ignore_unfixed=1 ;;
      l) list_only=1 ;;
      o) out_dir=$OPTARG
         [[ $out_dir == /* ]] || out_dir="$PWD/$out_dir" ;; # resolve before cd to repo root
      *) usage ;;
    esac
  done
  shift $((OPTIND - 1))
  local filters=("$@")

  cd "$(dirname "$0")/.."

  # image -> space-separated source files, preserving first-seen order
  declare -A sources=()
  local images=() img src
  while IFS=$'\t' read -r img src; do
    if ((${#filters[@]})); then
      local match=0 f
      for f in "${filters[@]}"; do [[ $img == *"$f"* ]] && match=1; done
      ((match)) || continue
    fi
    if [[ -z ${sources[$img]+x} ]]; then
      images+=("$img")
      sources[$img]=$src
    elif [[ " ${sources[$img]} " != *" $src "* ]]; then
      sources[$img]+=" $src"
    fi
  done < <(discover)

  if ((${#images[@]} == 0)); then
    echo "No images found${filters:+ matching: ${filters[*]}}." >&2
    exit 1
  fi

  # Pin check
  declare -A pin=()
  local unpinned=()
  for img in "${images[@]}"; do
    if [[ $img == *'{{'* ]]; then
      pin[$img]="unrendered Jinja"
    else
      pin[$img]=$(pin_status "$img")
    fi
    [[ ${pin[$img]} == pinned ]] || unpinned+=("$img")
  done

  if ((list_only)); then
    for img in "${images[@]}"; do
      printf '%-9s %-75s %s\n' "$([[ ${pin[$img]} == pinned ]] && echo pinned || echo UNPINNED)" "$img" "${sources[$img]}"
    done
    ((${#unpinned[@]} == 0))
    exit
  fi

  command -v trivy >/dev/null || { echo "trivy not found in PATH" >&2; exit 1; }
  [[ -n $out_dir ]] && mkdir -p "$out_dir"

  echo "==> Updating Trivy vulnerability DB"
  trivy image --download-db-only --quiet --skip-version-check

  local common=(--scanners vuln --skip-version-check --severity "$severity" --timeout "$timeout" --skip-db-update --exit-code "$FINDINGS_EXIT")
  ((ignore_unfixed)) && common+=(--ignore-unfixed)

  declare -A result=()
  local rc auth
  for img in "${images[@]}"; do
    echo
    echo "==> $img  (${sources[$img]})"
    if [[ ${pin[$img]} == "unrendered Jinja" ]]; then
      result[$img]="SKIPPED"
      echo "Skipping: image ref is a Jinja expression"
      continue
    fi

    auth=()
    if [[ $img == "$PRIVATE_REGISTRY"/* && -n ${GITEA_REGISTRY_USER:-} && -n ${GITEA_REGISTRY_TOKEN:-} ]]; then
      auth=(TRIVY_USERNAME="$GITEA_REGISTRY_USER" TRIVY_PASSWORD="$GITEA_REGISTRY_TOKEN")
    fi

    rc=0
    env "${auth[@]}" trivy image "${common[@]}" "$img" || rc=$?
    case $rc in
      0) result[$img]="clean" ;;
      "$FINDINGS_EXIT") result[$img]="FINDINGS" ;;
      *) result[$img]="ERROR($rc)" ;;
    esac

    if [[ -n $out_dir && $rc != 0 && $rc != "$FINDINGS_EXIT" ]]; then
      continue # scan failed; a JSON report would fail the same way
    fi
    if [[ -n $out_dir ]]; then
      local report="$out_dir/$(echo "$img" | tr '/:@' '___').json"
      env "${auth[@]}" trivy image "${common[@]}" --exit-code 0 --quiet \
        --format json --output "$report" "$img" || echo "Failed to write $report" >&2
    fi
  done

  echo
  echo "==> Summary (severity: $severity$( ((ignore_unfixed)) && echo ', fixed only'))"
  local failed=0 status
  for img in "${images[@]}"; do
    status=${result[$img]}
    [[ ${pin[$img]} == pinned ]] || status+=" UNPINNED"
    [[ $status == clean ]] || failed=1
    printf '  %-20s %s\n' "$status" "$img"
  done

  if ((${#unpinned[@]})); then
    echo
    echo "==> Unpinned images (pin a specific version tag or digest)"
    for img in "${unpinned[@]}"; do
      printf '  %-60s %-22s %s\n' "$img" "${pin[$img]}" "${sources[$img]}"
    done
  fi

  exit "$failed"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
