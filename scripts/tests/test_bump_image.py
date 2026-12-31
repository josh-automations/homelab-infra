"""Run from the repo root: python3 -m unittest discover -s scripts/tests"""

import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).parents[1]))
import bump_image  # noqa: E402
import pin_images  # noqa: E402


class ChooseTest(unittest.TestCase):
    def check(self, current, version, tags, expected):
        self.assertEqual(bump_image.choose(current, version, set(tags)), expected)

    def test_latest_compares_numbers_and_skips_other_formats(self):
        self.check("1.9.0", "latest", ["1.9.0", "1.10.0", "1.11.0-rc1", "latest", "2"], "1.10.0")

    def test_latest_keeps_the_variant(self):
        tags = ["v1.14.1-scratch", "v1.15.0-scratch", "v1.16.0-scratch-arm64", "v1.16.0"]
        self.check("v1.14.1-scratch", "latest", tags, "v1.15.0-scratch")

    def test_bare_version_keeps_prefix_and_variant(self):
        tags = ["v1.15.0", "1.15.0", "v1.15.0-scratch", "v1.15.0-alpine"]
        for version in ("1.15.0", "v1.15.0"):
            self.check("v1.14.1-scratch", version, tags, "v1.15.0-scratch")

    def test_bare_version_takes_newest_build(self):
        tags = ["3.4.1-r0-ls9", "3.4.1-r0-ls10", "3.4.10-r0-ls99"]
        self.check("3.4.0-r0-ls1", "3.4.1", tags, "3.4.1-r0-ls10")

    def test_full_tag_can_change_the_variant(self):
        self.check("1.0-alpine", "1.1-slim", ["1.1-slim", "1.1-alpine"], "1.1-slim")

    def test_missing_version(self):
        self.check("1.0.0", "1.0.5", ["1.0.0", "1.0.50"], None)
        self.check("1.0-alpine", "1.1", ["1.1"], None)


class FindTest(unittest.TestCase):
    images = {
        "gitea.example/josh/gtd": {"folders": {"gtd"}},
        "gitea.example/josh/meal-planner": {"folders": {"meal-planner"}},
        "jc21/nginx-proxy-manager": {"folders": {"nginxpm"}},
        "example/homepage": {"folders": {"homepage"}},
        "example/socket-proxy": {"folders": {"homepage"}},
        "example/gitea": {"folders": {"gitea"}},
        "example/runner": {"folders": {"android"}},
        "example/screen": {"folders": {"android"}},
    }

    def test_names(self):
        for name, expected in {
            "GTD": "gitea.example/josh/gtd",
            "Meal Planner": "gitea.example/josh/meal-planner",
            "nginxpm": "jc21/nginx-proxy-manager",
            "homepage": "example/homepage",
            "gitea": "example/gitea",
        }.items():
            self.assertEqual(bump_image.find(self.images, name), expected)

    def test_ambiguous_or_unknown(self):
        for name in ("android", "nothing"):
            with self.assertRaises(SystemExit):
                bump_image.find(self.images, name)


class ImageLineTest(unittest.TestCase):
    def test_matches_quotes_comments_and_digests(self):
        digest = "sha256:" + "a" * 64
        for line, image, pin in (
            ("  image: a/b:1.0", "a/b:1.0", None),
            (f"  image: 'a/b:1.0@{digest}'", "a/b:1.0", digest),
            (f"  image: a/b:1.0@{digest} # why", "a/b:1.0", digest),
        ):
            match = pin_images.IMAGE_LINE.search(line)
            self.assertEqual((match[2], match[3]), (image, pin))


if __name__ == "__main__":
    unittest.main()
