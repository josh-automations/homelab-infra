"""Tests for the deploy script, with real git, gpg and ansible-vault and a fake docker.

Run from the repo root: venv/bin/python -m unittest discover -s ansible/tests
"""

import contextlib
import importlib.util
import io
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock

SCRIPT = pathlib.Path(__file__).parents[1] / "config/homelab-deploy/homelab_deploy.py"
VAULT = pathlib.Path(__file__).parents[2] / "venv/bin/ansible-vault"
IMAGE = "example/app:1@sha256:" + "a" * 64

spec = importlib.util.spec_from_file_location("homelab_deploy", SCRIPT)
hd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hd)


class DeployTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.shared = pathlib.Path(tempfile.mkdtemp(prefix="hd-"))
        cls.addClassCleanup(shutil.rmtree, cls.shared, ignore_errors=True)
        cls.gpg_home = cls.shared / "gpg"
        cls.gpg_home.mkdir(mode=0o700)
        cls.addClassCleanup(
            subprocess.run, ["gpgconf", "--homedir", cls.gpg_home, "--kill", "all"], check=False
        )
        cls.keys = {name: cls.make_key(name) for name in ("owner", "other")}

    @classmethod
    def gpg(cls, *args):
        return subprocess.run(
            ["gpg", "--homedir", cls.gpg_home, "--batch", "--quiet", *args],
            check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        ).stdout

    @classmethod
    def make_key(cls, name):
        cls.gpg("--passphrase", "", "--quick-gen-key", name, "ed25519", "sign", "never")
        listing = cls.gpg("--with-colons", "--list-keys", name).decode()
        return next(l.split(":")[9] for l in listing.splitlines() if l.startswith("fpr"))

    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp(dir=self.shared))
        self.work = self.root / "work"
        for folder in ("config", "state", "stacks", "work"):
            (self.root / folder).mkdir(parents=True)
        (self.root / "config/signing-key.asc").write_bytes(
            self.gpg("--armor", "--export", self.keys["owner"])
        )
        (self.root / "config/vault-password").write_text("test")
        for name, value in {
            "REPO_URL": f"file://{self.work}",
            "TRUSTED_KEY": self.keys["owner"],
            "CONFIG": self.root / "config",
            "STATE": self.root / "state",
            "STACKS": self.root / "stacks",
        }.items():
            self.patch(name, value)

        self.docker = []
        self.fail_up = set()
        real_run = hd.run

        def fake_run(*command, **kwargs):
            if command[0] == "ansible-vault":
                command = (str(VAULT), *command[1:])
            if command[0] != "docker":
                return real_run(*command, **kwargs)
            folder = pathlib.Path(command[command.index("--project-directory") + 1])
            action = next(a for a in command if a in ("config", "up", "down"))
            if action == "config":
                image = (folder / "compose.yaml").read_text().strip()
                output = json.dumps({"services": {"app": {"image": image}}}).encode()
                return subprocess.CompletedProcess(command, 0, output, b"")
            self.docker.append((folder.name, action, "--force-recreate" in command))
            if action == "up" and folder.name in self.fail_up:
                raise hd.DeployError("unhealthy")
            return subprocess.CompletedProcess(command, 0, b"", b"")

        self.patch("run", fake_run)
        which = mock.patch.object(hd.shutil, "which", return_value="/bin/true")
        which.start()
        self.addCleanup(which.stop)

        self.git("init", "-q", "-b", "master")
        self.base = self.commit({"stacks/app/compose.yaml": IMAGE, "stacks/DOX.md": "docs"}, key=None)
        self.deploy("--trust", self.base)

    def patch(self, name, value):
        patcher = mock.patch.object(hd, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def git(self, *args):
        env = {
            **os.environ, "GNUPGHOME": str(self.gpg_home), "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com",
            "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.com",
        }
        return subprocess.run(
            ["git", "-C", self.work, *args], check=True, env=env,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        ).stdout.decode().strip()

    def commit(self, files, key="owner"):
        for path, content in files.items():
            target = self.work / path
            if content is None:
                target.unlink()
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(content)
        self.git("add", "-A")
        sign = f"-S{self.keys[key]}" if key else "--no-gpg-sign"
        self.git("commit", "-q", "--allow-empty", "-m", "change", sign)
        return self.git("rev-parse", "HEAD")

    def deploy(self, *args):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            try:
                hd.main(list(args))
            except SystemExit as error:
                self.fail(f"{error}\n{output.getvalue()}")
        return output.getvalue()

    def refused(self, message, *args):
        with self.assertRaises(SystemExit) as caught, contextlib.redirect_stdout(io.StringIO()):
            hd.main(list(args))
        self.assertIn(message, str(caught.exception))

    def assert_untouched(self):
        self.assertEqual(self.docker, [])
        self.assertEqual(hd.load_state()["accepted"], self.base)
        self.assertEqual(list((self.root / "stacks").iterdir()), [])

    # Signatures and history

    def test_signed_change_deploys(self):
        head = self.commit({"stacks/app/config/x.yaml": "x"})
        self.deploy()
        self.assertEqual(self.docker, [("app", "up", True)])
        self.assertEqual(hd.load_state(), {"accepted": head, "pending": []})
        self.assertEqual((self.root / "stacks/app/config/x.yaml").read_text(), "x")

    def test_unsigned_commit_is_refused(self):
        self.commit({"stacks/app/x": "x"}, key=None)
        self.refused("is not signed by")
        self.assert_untouched()

    def test_other_key_is_refused(self):
        self.commit({"stacks/app/x": "x"}, key="other")
        self.refused("is not signed by")
        self.assert_untouched()

    def test_unsigned_commit_below_signed_one_is_refused(self):
        self.commit({"stacks/app/x": "x"}, key=None)
        self.commit({"stacks/app/y": "y"})
        self.refused("is not signed by")
        self.assert_untouched()

    def test_unsigned_merged_commit_is_refused(self):
        self.git("checkout", "-q", "-b", "side")
        self.commit({"stacks/app/x": "x"}, key=None)
        self.git("checkout", "-q", "master")
        self.commit({"README": "r"})
        self.git("merge", "-q", "--no-ff", "-m", "merge", f"-S{self.keys['owner']}", "side")
        self.refused("is not signed by")
        self.assert_untouched()

    def test_tampered_commit_is_refused(self):
        head = self.commit({"stacks/app/x": "x"})
        raw = self.git("cat-file", "commit", head).replace("\n\nchange", "\n\nevil") + "\n"
        forged = subprocess.run(
            ["git", "-C", self.work, "hash-object", "-t", "commit", "-w", "--stdin"],
            input=raw.encode(), stdout=subprocess.PIPE, check=True,
        ).stdout.decode().strip()
        self.assertNotEqual(forged, head)
        self.git("reset", "-q", "--hard", forged)
        self.refused("is not signed by")
        self.assert_untouched()

    def test_rewound_master_is_refused(self):
        head = self.commit({"stacks/app/x": "x"})
        self.deploy()
        self.docker.clear()
        self.git("reset", "-q", "--hard", self.base)
        self.refused("doesn't contain the last accepted commit")
        self.assertEqual(self.docker, [])
        self.assertEqual(hd.load_state()["accepted"], head)

    def test_rewritten_master_is_refused(self):
        self.commit({"stacks/app/x": "x"})
        self.deploy()
        self.docker.clear()
        self.git("reset", "-q", "--hard", self.base)
        self.commit({"stacks/app/x": "older"})
        self.refused("doesn't contain the last accepted commit")
        self.assertEqual(self.docker, [])

    def test_needs_a_trusted_commit_first(self):
        (self.root / "state/state.json").unlink()
        self.refused("no trusted commit yet")

    def test_trust_must_be_on_master(self):
        self.refused("isn't on master", "--trust", "0" * 40)
        self.refused("full commit hash", "--trust", "HEAD")

    # Choosing stacks

    def test_nothing_changed(self):
        self.commit({"README": "r", "stacks/DOX.md": "new"})
        self.assertIn("Nothing to deploy", self.deploy())
        self.assertEqual(self.docker, [])

    def test_only_changed_stack_deploys(self):
        self.commit({"stacks/two/compose.yaml": IMAGE})
        self.deploy()
        self.assertEqual([call[0] for call in self.docker], ["two"])

    def test_all_leaves_unchanged_stacks_running(self):
        self.deploy("--all")
        self.docker.clear()
        self.deploy("--all")
        self.assertEqual(self.docker, [("app", "up", False)])

    def test_unknown_stack(self):
        self.refused("no such stack", "--stack", "../etc")

    def test_deleted_stack_is_left_running(self):
        self.commit({"stacks/app/compose.yaml": None})
        self.deploy()
        self.assertEqual(self.docker, [])

    def test_failed_stack_is_retried_and_others_continue(self):
        self.commit({"stacks/app/x": "x", "stacks/two/compose.yaml": IMAGE})
        self.fail_up = {"app"}
        self.refused("will retry on the next deploy: app")
        self.assertEqual([call[0] for call in self.docker], ["app", "two"])
        self.docker.clear()
        self.fail_up = set()
        self.deploy()
        self.assertEqual(self.docker, [("app", "up", True)])
        self.assertEqual(hd.load_state()["pending"], [])

    def test_disabled_stack_goes_down(self):
        self.commit({"stacks/app/.disabled": "why"})
        self.deploy()
        self.assertEqual(self.docker, [("app", "down", False)])

    # Contents

    def test_unpinned_image_is_refused(self):
        self.commit({"stacks/app/compose.yaml": "example/app:2"})
        self.refused("failed, will retry")
        self.assertEqual(self.docker, [])

    def test_symlink_is_refused(self):
        os.symlink("/etc/passwd", self.work / "stacks/app/link")
        self.commit({})
        self.refused("failed, will retry")
        self.assertEqual(self.docker, [])

    def test_secret_is_decrypted(self):
        plain = self.root / "plain"
        plain.write_text("KEY=value\n")
        encrypted = subprocess.run(
            [VAULT, "encrypt", "--vault-password-file", self.root / "config/vault-password",
             "--output", "-", plain], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        ).stdout.decode()
        self.commit({"secrets/app.env": encrypted})
        self.deploy()
        target = self.root / "stacks/app/.env"
        self.assertEqual(target.read_text(), "KEY=value\n")
        self.assertEqual(target.stat().st_mode & 0o777, 0o600)

    def test_plain_secret_is_refused(self):
        self.commit({"secrets/app.env": "KEY=value\n"})
        self.refused("failed, will retry")
        self.assertEqual(self.docker, [])


if __name__ == "__main__":
    unittest.main()
