#!/usr/bin/env python3
"""Change one image's tag and digest in every compose file that uses it.

Usage: scripts/bump_image.py [--dry-run] [--allow-downgrade] NAME VERSION
  NAME     image name (gtd, jellyfin, socket-proxy) or its folder in stacks/ or
           ansible/config/ (nginxpm), in any case; spaces count as dashes
  VERSION  a full tag, a bare version (the current tag's v prefix and variant, such
           as -alpine, are kept), or `latest` for the newest tag in the same format

Refuses a downgrade unless told otherwise, because an app may not be able to open
data that a newer version has migrated. Never commits or deploys.
"""

import argparse
import re
import sys
import urllib.error
import urllib.parse

import pin_images

MAX_PAGES = 50


def shape(tag):
    """The tag's format: v1.14.1-scratch and v1.15.0-scratch have the same one."""
    return re.sub(r"\d+", "0", tag)


def numbers(tag):
    return [int(part) for part in re.findall(r"\d+", tag)]


def normalize(name):
    return re.sub(r"[\s_]+", "-", name.strip().lower())


def all_images():
    """Return {repository: {"tags": set, "files": set, "folders": set}}."""
    found = {}
    for pattern in pin_images.PATTERNS:
        for path in sorted(pin_images.ROOT.glob(pattern)):
            for match in pin_images.IMAGE_LINE.finditer(path.read_text()):
                repository, tag = match[2].rsplit(":", 1)
                entry = found.setdefault(repository, {"tags": set(), "files": set(), "folders": set()})
                entry["tags"].add(tag)
                entry["files"].add(path)
                entry["folders"].add(path.parent.name)
    return found


def find(images, name):
    """Return the one repository that NAME means."""
    wanted = normalize(name)
    tests = (
        lambda repo: repo.lower().rsplit("/", 1)[-1] == wanted,
        lambda repo: wanted in images[repo]["folders"],
        lambda repo: wanted in repo.lower(),
    )
    for test in tests:
        matches = [repo for repo in images if test(repo)]
        if len(matches) == 1:
            return matches[0]
        if matches:
            sys.exit(f"{name} matches several images: {', '.join(sorted(matches))}")
    known = ", ".join(sorted(repo.rsplit("/", 1)[-1] for repo in images))
    sys.exit(f"No image matches {name}. Known: {known}")


def list_tags(repository):
    host, path, _ = pin_images.split(f"{repository}:x")
    url, tags = f"https://{host}/v2/{path}/tags/list?n=1000", set()
    for _ in range(MAX_PAGES):
        body, headers = pin_images.fetch(host, url)
        page = pin_images.json.loads(body).get("tags") or []
        tags.update(page)
        following = re.match(r'<([^>]+)>;\s*rel="?next', headers.get("Link") or "")
        if not page or not following:
            return tags
        url = urllib.parse.urljoin(url, following[1])
        if urllib.parse.urlsplit(url).netloc != host:
            sys.exit(f"{host} sent the tag list to another host: {url}")
    sys.exit(f"{repository} has too many tags to list; give the full tag")


def choose(current, version, tags):
    """Return the tag that VERSION means, or None."""
    alike = [tag for tag in tags if shape(tag) == shape(current)]
    if version == "latest":
        return max(alike, key=numbers, default=None)
    if version in tags and (version in alike or not re.fullmatch(r"v?[\d.]+", version)):
        return version
    prefix = re.match(r"\D*", current)[0]
    start = re.compile(re.escape(prefix + version.removeprefix("v")) + r"(?![\d.])")
    # Several can match when the variant has its own number, such as -ls109.
    return max((tag for tag in alike if start.match(tag)), key=numbers, default=None)


def main():
    parser = argparse.ArgumentParser(description="Bump one image's tag and digest.")
    parser.add_argument("name")
    parser.add_argument("version")
    parser.add_argument("--dry-run", action="store_true", help="change nothing")
    parser.add_argument("--allow-downgrade", action="store_true")
    args = parser.parse_args()

    images = all_images()
    repository = find(images, args.name)
    entry = images[repository]
    if len(entry["tags"]) != 1:
        sys.exit(f"{repository} is used at several versions: {', '.join(sorted(entry['tags']))}")
    current = next(iter(entry["tags"]))

    try:
        tags = list_tags(repository)
        new = choose(current, args.version, tags)
        if new is None:
            near = sorted((t for t in tags if shape(t) == shape(current)), key=numbers)[-5:]
            sys.exit(f"{repository} has no tag for {args.version} like {current}. Newest: {', '.join(near)}")
        digest = pin_images.digest(f"{repository}:{new}")
    except (urllib.error.URLError, OSError, KeyError, TypeError, ValueError) as error:
        sys.exit(f"Can't look up {repository}: {error}")

    print(f"image:  {repository}\nfrom:   {current}\nto:     {new}\ndigest: {digest}")
    if new == current:
        print("Already at this version; nothing changed")
        return
    if shape(new) != shape(current):
        print("WARNING: the tag format differs, so this may be another variant of the image")
    if numbers(new) < numbers(current):
        print("WARNING: this is a DOWNGRADE")
        if not (args.allow_downgrade or args.dry_run):
            sys.exit("Nothing changed. Use --allow-downgrade if that's intended")

    def replace(match):
        if match[2] != f"{repository}:{current}":
            return match[0]
        return f"{match[1]}{repository}:{new}@{digest}"

    for path in sorted(entry["files"]):
        if not args.dry_run:
            path.write_text(pin_images.IMAGE_LINE.sub(replace, path.read_text()))
        where = path.relative_to(pin_images.ROOT)
        note = " (disabled stack)" if (path.parent / ".disabled").exists() else ""
        print(f"{'would change' if args.dry_run else 'changed'}: {where}{note}")
        if where.parts[0] == "ansible":
            for playbook in sorted((pin_images.ROOT / "ansible").glob("install_*.yaml")):
                if f"config/{path.parent.name}/" in playbook.read_text():
                    print(f"deploy with: {playbook.name}")


if __name__ == "__main__":
    main()
