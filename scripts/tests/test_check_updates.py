"""Run from the repo root: python3 -m unittest discover -s scripts/tests"""

import pathlib
import sys
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).parents[1]))
import bump_image  # noqa: E402
import check_updates  # noqa: E402


class CheckTest(unittest.TestCase):
    def check(self, current, tags):
        with mock.patch.object(bump_image, "list_tags", return_value=set(tags)):
            return check_updates.check("example/app", current)

    def test_levels(self):
        for old, new, expected in (
            ("28.4.0-rootless", "29.0.0-rootless", "major"),
            ("v1.14.1-scratch", "v1.15.1-scratch", "minor"),
            ("1.40.0", "1.40.1", "patch"),
            ("3.4.9-r0-ls109", "3.4.9-r0-ls110", "build"),
            ("dind-rootless-5.2.4", "dind-rootless-6.2.1", "major"),
        ):
            self.assertEqual(self.check(old, [old, new]), (expected, new))

    def test_current_or_ahead_of_registry(self):
        self.assertEqual(self.check("1.2.0", ["1.2.0", "1.3.0-rc1"]), ("current", "1.2.0"))
        self.assertEqual(self.check("1.2.0", ["1.1.0"])[0], "current")

    def test_errors_are_reported(self):
        self.assertEqual(self.check("1.2.0", ["latest"])[0], "ERROR")
        for error in (OSError("down"), SystemExit("too many")):
            with mock.patch.object(bump_image, "list_tags", side_effect=error):
                self.assertEqual(check_updates.check("a", "1.0"), ("ERROR", str(error)))


if __name__ == "__main__":
    unittest.main()
