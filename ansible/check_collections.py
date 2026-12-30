#!/usr/bin/env python3
"""List collections in collections.txt that have a newer release in the Gitea mirrors.

No vulnerability database covers Ansible collections, so staying current stands
in for scanning them. With --issue, keeps one Gitea issue in step with the result:
opened or updated when something is outdated, closed when nothing is. That needs
env GITEA_URL, GITEA_REPO (owner/name) and GITEA_TOKEN.
"""

import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import urllib.request

MIRRORS = "https://gitea.internal.joshquinto.com/mirrors"
TITLE = "Outdated Ansible collections"


def git(*args):
    env = {**os.environ, "GIT_TERMINAL_PROMPT": "0"}
    return subprocess.run(
        ["git", *args], check=True, stdout=subprocess.PIPE, text=True, timeout=60, env=env
    ).stdout


def version(tag):
    return tuple(int(part) for part in tag.split("."))


def newest(url):
    """Return the newest release tag and its commit, ignoring pre-releases."""
    tags = {}
    # An annotated tag is listed twice; its ^{} line comes second and is the commit.
    for line in git("ls-remote", "--tags", url).splitlines():
        commit, ref = line.split("\t")
        match = re.fullmatch(r"refs/tags/(\d+\.\d+\.\d+)(\^\{\})?", ref)
        if match:
            tags[match[1]] = commit
    tag = max(tags, key=version)
    return tag, tags[tag]


def commit_date(url, tag):
    with tempfile.TemporaryDirectory() as tmp:
        git("clone", "--quiet", "--bare", "--depth=1", "--branch", tag, url, tmp)
        return git("-C", tmp, "log", "-1", "--format=%cs").strip()


def outdated():
    lines = []
    pins = pathlib.Path(__file__).with_name("collections.txt").read_text()
    for line in pins.splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        repo, pinned, _ = line.split()
        url = f"{MIRRORS}/{repo}.git"
        tag, commit = newest(url)
        if version(tag) > version(pinned):
            lines.append(f"- `{repo}` {pinned} → **{tag}** ({commit_date(url, tag)}), commit `{commit}`")
    return lines


def api(method, path, body=None):
    request = urllib.request.Request(
        f"{os.environ['GITEA_URL']}/api/v1/repos/{os.environ['GITEA_REPO']}{path}",
        method=method,
        data=json.dumps(body).encode() if body else None,
        headers={
            "Authorization": f"token {os.environ['GITEA_TOKEN']}",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def sync_issue(lines):
    issues = api("GET", "/issues?state=open&type=issues&limit=50")
    number = next((issue["number"] for issue in issues if issue["title"] == TITLE), None)
    if lines:
        body = "\n".join(
            [
                *lines,
                "",
                "To bump one, update its tag and commit in `ansible/collections.txt`. Check the commit "
                "against GitHub first, and the new version's `galaxy.yml` for new dependencies.",
            ]
        )
        if number:
            api("PATCH", f"/issues/{number}", {"body": body})
        else:
            api("POST", "/issues", {"title": TITLE, "body": body})
    elif number:
        api("PATCH", f"/issues/{number}", {"state": "closed"})


if __name__ == "__main__":
    found = outdated()
    print("\n".join(found) or "Every collection is current.")
    if "--issue" in sys.argv[1:]:
        sync_issue(found)
