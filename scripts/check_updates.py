#!/usr/bin/env python3
"""List compose images that have a newer tag in the same format. Changes nothing.

Usage: scripts/check_updates.py [NAME...]
  NAME   only these images or folders, as in bump_image.py (default: all)

Exits 1 if any image couldn't be checked.
"""

import concurrent.futures
import re
import sys

import bump_image


def level(old, new):
    """Return major, minor or patch, or build if only the variant's numbers changed."""
    old, new = (re.search(r"\d+(?:\.\d+)*", tag)[0].split(".") for tag in (old, new))
    for name, before, after in zip(("major", "minor"), old, new):
        if before != after:
            return name
    return "patch" if old != new else "build"


def check(repository, current):
    """Return (status, newest tag or error message)."""
    try:
        new = bump_image.choose(current, "latest", bump_image.list_tags(repository))
    except (OSError, KeyError, TypeError, ValueError, SystemExit) as error:
        return "ERROR", str(error)
    if new is None:
        return "ERROR", "the registry has no tag in this format"
    if bump_image.numbers(new) <= bump_image.numbers(current):
        return "current", new
    return level(current, new), new


def main(names):
    images = bump_image.all_images()
    chosen = set()
    for name in names:
        folder = {repo for repo in images if bump_image.normalize(name) in images[repo]["folders"]}
        chosen |= folder or {bump_image.find(images, name)}
    pairs = [
        (repo, tag) for repo in sorted(chosen or images) for tag in sorted(images[repo]["tags"])
    ]
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        results = list(pool.map(lambda pair: check(*pair), pairs))

    rows = []
    for (repo, tag), (status, new) in zip(pairs, results):
        for path in sorted(images[repo]["files"]):
            kind = "stack" if path.is_relative_to(bump_image.pin_images.ROOT / "stacks") else "core"
            if (path.parent / ".disabled").exists():
                kind += " (disabled)"
            rows.append((kind, path.parent.name, repo, tag, new, status))
    rows.sort(key=lambda row: (not row[0].startswith("stack"), row[1], row[2]))
    rows.insert(0, ("KIND", "FOLDER", "IMAGE", "CURRENT", "NEWEST", "UPDATE"))
    widths = [max(len(row[i]) for row in rows) for i in range(5)]
    for row in rows:
        print("  ".join(value.ljust(width) for value, width in zip(row, widths)) + "  " + row[5])
    return 1 if any(status == "ERROR" for status, _ in results) else 0


if __name__ == "__main__":
    if any(argument in ("-h", "--help") for argument in sys.argv[1:]):
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1:]))
