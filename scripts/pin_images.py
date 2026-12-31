#!/usr/bin/env python3
"""Pin every compose image to the digest its tag points to now: name:tag@sha256:...

Images come from stacks/*/compose.yaml and ansible/config/*/compose.yaml[.j2].
To bump one, use bump_image.py. By hand, replace the tag AND delete the old digest,
then run this script. A digest always wins over its tag, so an old one left behind
would keep the old version running. Existing pins are only checked, never changed:
a mismatch means that mistake, or that someone moved the tag.

Usage: scripts/pin_images.py [FILTER...]
  FILTER   only images whose name contains one of these substrings

Private images need env GITEA_REGISTRY_USER and GITEA_REGISTRY_TOKEN
(read:package). Exits 1 if an image can't be looked up or its pin doesn't match.
"""

import base64
import hashlib
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
PRIVATE_REGISTRY = "gitea.internal.joshquinto.com"
PATTERNS = ("stacks/*/compose.yaml", "ansible/config/*/compose.yaml", "ansible/config/*/compose.yaml.j2")
IMAGE_LINE = re.compile(
    r"^(\s*image:\s*[\"']?)([^\s\"'@{}]+:[\w.-]+)(?:@(sha256:[0-9a-f]{64}))?(?=[\"']?\s*(?:#|$))", re.M
)
ACCEPT = ", ".join((
    "application/vnd.oci.image.index.v1+json",
    "application/vnd.docker.distribution.manifest.list.v2+json",
    "application/vnd.oci.image.manifest.v1+json",
    "application/vnd.docker.distribution.manifest.v2+json",
))


def split(image):
    """Return (registry host, repository, tag) for an image reference."""
    name, tag = image.rsplit(":", 1)
    first, _, rest = name.partition("/")
    if rest and ("." in first or ":" in first):
        return first, rest, tag
    return "registry-1.docker.io", name if rest else f"library/{name}", tag


def credentials(host):
    user, token = os.environ.get("GITEA_REGISTRY_USER"), os.environ.get("GITEA_REGISTRY_TOKEN")
    if host != PRIVATE_REGISTRY or not (user and token):
        return {}
    return {"Authorization": "Basic " + base64.b64encode(f"{user}:{token}".encode()).decode()}


def get(url, headers):
    """Return (body, headers) of a GET request."""
    # docker.gitea.com refuses Python's default user agent.
    headers = {"User-Agent": "pin-images", **headers}
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=30) as reply:
        return reply.read(), reply.headers


def bearer(host, challenge):
    """Fetch the token that a registry's 401 reply asks for."""
    fields = dict(re.findall(r'(\w+)="([^"]*)"', challenge))
    realm = fields.pop("realm")
    # Only ever send the login to the registry it belongs to.
    login = credentials(host) if urllib.parse.urlsplit(realm).netloc == host else {}
    body, _ = get(f"{realm}?{urllib.parse.urlencode(fields)}", login)
    reply = json.loads(body)
    return {"Authorization": f"Bearer {reply.get('token') or reply['access_token']}"}


def fetch(host, url):
    """Return (body, headers) from a registry, logging in if it asks for that."""
    headers = {"Accept": ACCEPT}
    try:
        return get(url, headers)
    except urllib.error.HTTPError as error:
        if error.code != 401:
            raise
        return get(url, {**headers, **bearer(host, error.headers["WWW-Authenticate"])})


def digest(image):
    host, repository, tag = split(image)
    body, _ = fetch(host, f"https://{host}/v2/{repository}/manifests/{tag}")
    return "sha256:" + hashlib.sha256(body).hexdigest()


def main(filters):
    files = sorted(path for pattern in PATTERNS for path in ROOT.glob(pattern))
    found = {}  # image -> digest, or None if the lookup failed
    failed = False
    for path in files:
        def pin(match):
            nonlocal failed
            start, image, current = match.groups()
            if filters and not any(text in image for text in filters):
                return match[0]
            if image not in found:
                try:
                    found[image] = digest(image)
                except (OSError, KeyError, TypeError, ValueError) as error:
                    print(f"ERROR     {image}: {error}")
                    found[image] = None
            new = found[image]
            if new is None:
                failed = True
            elif current is None:
                print(f"pinned    {image}@{new}")
                return f"{start}{image}@{new}"
            elif current != new:
                failed = True
                print(f"MISMATCH  {image}\n  file:     {current}\n  registry: {new}")
            else:
                print(f"ok        {image}")
            return match[0]

        before = path.read_text()
        after = IMAGE_LINE.sub(pin, before)
        if after != before:
            path.write_text(after)
    if not found:
        print("No images found")
    return 1 if failed or not found else 0


if __name__ == "__main__":
    if any(argument in ("-h", "--help") for argument in sys.argv[1:]):
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1:]))
