#!/usr/bin/python3 -I
"""Deploy the stacks on master, if every new commit is signed by the trusted key.

Installed as /usr/local/sbin/homelab-deploy by install_deploy_user.yaml. CD starts
it over SSH as `deploy`, which may run it only through sudo and without arguments,
so CI decides when a deploy happens but never what is deployed.

Run by hand as root:
  homelab-deploy                  deploy what changed, and retry failed stacks
  homelab-deploy --stack NAME     also deploy this stack (repeatable)
  homelab-deploy --all            also deploy every stack
  homelab-deploy --trust COMMIT   accept history up to COMMIT without checking
                                  the commits before it; deploys nothing
"""

import argparse
import fcntl
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

REPO_URL = "https://gitea.internal.joshquinto.com/josh/homelab-infra.git"
BRANCH = "master"
TRUSTED_KEY = "DD95C804577D7B929B38C5E8BE2813EF93CF2ABA"

CONFIG = pathlib.Path("/etc/homelab-deploy")  # signing-key.asc, vault-password
STATE = pathlib.Path("/var/lib/homelab-deploy")  # repo.git, state.json, lock
STACKS = pathlib.Path("/opt/stacks")

STACK_NAME = re.compile(r"[a-z0-9][a-z0-9_-]*")
COMMIT = re.compile(r"[0-9a-f]{40}")
PINNED = re.compile(r".+@sha256:[0-9a-f]{64}")


class DeployError(Exception):
    """An expected failure, reported without a traceback."""


def log(message):
    print(message, flush=True)


def run(*command, env=None, check=True, capture=True, timeout=120, cwd="/"):
    """Run a command with a minimal environment, so nothing leaks in from the caller."""
    clean = {
        "PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
        "HOME": "/root",
        "LANG": "C.UTF-8",
        **(env or {}),
    }
    pipe = subprocess.PIPE if capture else None
    try:
        result = subprocess.run(
            command, env=clean, cwd=cwd, stdin=subprocess.DEVNULL,
            stdout=pipe, stderr=pipe, timeout=timeout, check=False,
        )
    except subprocess.TimeoutExpired as error:
        raise DeployError(f"{command[0]} timed out after {timeout} s") from error
    if check and result.returncode != 0:
        detail = (result.stderr or b"").decode(errors="replace").strip()
        raise DeployError(f"{command[0]} failed (exit {result.returncode}) {detail}".strip())
    return result


class Repo:
    """A bare clone of the deploy repo. Its contents are untrusted until verified."""

    def __init__(self, path):
        self.path = path

    def git(self, *args, env=None, **kwargs):
        env = {
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_SYSTEM": "/dev/null",
            "GIT_NO_REPLACE_OBJECTS": "1",
            "GIT_TERMINAL_PROMPT": "0",
            **(env or {}),
        }
        return run("git", f"--git-dir={self.path}", *args, env=env, **kwargs)

    def fetch(self):
        """Fetch the branch and return its newest commit."""
        if not self.path.exists():
            self.git("init", "-q", "--bare")
        self.git(
            "-c", "fetch.fsckObjects=true", "fetch", "-q", "--no-tags", REPO_URL,
            f"+refs/heads/{BRANCH}:refs/remotes/origin/{BRANCH}", timeout=300,
        )
        head = self.git("rev-parse", "--verify", f"refs/remotes/origin/{BRANCH}^{{commit}}")
        return head.stdout.decode().strip()

    def is_ancestor(self, old, new):
        return self.git("merge-base", "--is-ancestor", old, new, check=False).returncode == 0

    def commits(self, old, new):
        return self.git("rev-list", "--reverse", f"{old}..{new}").stdout.decode().split()

    def verify_signature(self, commit, gnupg_home):
        """Raise unless the commit has one good signature by the trusted key."""
        result = self.git(
            "verify-commit", "--raw", commit, env={"GNUPGHOME": str(gnupg_home)}, check=False
        )
        lines = [
            line.split()[1:]
            for line in result.stderr.decode(errors="replace").splitlines()
            if line.startswith("[GNUPG:] ")
        ]
        good = [line for line in lines if line[0] == "GOODSIG"]
        # The last VALIDSIG field is the primary key's fingerprint.
        valid = [line[-1] for line in lines if line[0] == "VALIDSIG"]
        if result.returncode != 0 or len(good) != 1 or valid != [TRUSTED_KEY]:
            raise DeployError(f"commit {commit} is not signed by {TRUSTED_KEY}")

    def changed_stacks(self, old, new):
        output = self.git(
            "diff", "--name-only", "--no-renames", "-z", old, new, "--", "stacks", "secrets"
        ).stdout.decode()
        names = set()
        for path in filter(None, output.split("\0")):
            match = re.fullmatch(r"stacks/([^/]+)/.+|secrets/([^/]+)\.env", path, re.DOTALL)
            if match:
                names.add(match[1] or match[2])
        return names

    def files(self, commit, folder):
        """Return {path relative to folder: (mode, object)} for every file under it."""
        output = self.git("ls-tree", "-r", "-z", commit, "--", f"{folder}/").stdout.decode()
        found = {}
        for entry in filter(None, output.split("\0")):
            meta, path = entry.split("\t", 1)
            mode, _, blob = meta.split()
            if mode not in ("100644", "100755"):
                raise DeployError(f"{path} is not a regular file")
            found[path.removeprefix(f"{folder}/")] = (0o755 if mode == "100755" else 0o644, blob)
        return found

    def stack_names(self, commit):
        """Return the folders in stacks/ that have a compose.yaml."""
        output = self.git("ls-tree", "-r", "-z", "--name-only", commit, "stacks/").stdout.decode()
        folders = (path.split("/")[1] for path in output.split("\0")
                   if re.fullmatch(r"stacks/[^/]+/compose\.yaml", path))
        return {name for name in folders if STACK_NAME.fullmatch(name)}

    def read(self, blob):
        return self.git("cat-file", "blob", blob).stdout


def load_state():
    try:
        return json.loads((STATE / "state.json").read_text())
    except FileNotFoundError:
        return None


def save_state(accepted, pending):
    content = json.dumps({"accepted": accepted, "pending": sorted(pending)}) + "\n"
    write_file(STATE / "state.json", content.encode(), 0o600)


def write_file(path, content, mode):
    """Write a file atomically, and return whether anything changed."""
    if path.is_symlink():
        raise DeployError(f"{path} is a symlink")
    if path.is_file() and path.read_bytes() == content and path.stat().st_mode & 0o7777 == mode:
        return False
    handle, temporary = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(handle, "wb") as file:
            file.write(content)
            os.fchmod(file.fileno(), mode)
            file.flush()
            os.fsync(file.fileno())
        os.replace(temporary, path)
    except BaseException:
        os.unlink(temporary)
        raise
    return True


def verify_history(repo, old, new):
    """Raise unless master moved forward from old, and every commit since is signed."""
    if not repo.is_ancestor(old, new):
        raise DeployError(f"{BRANCH} ({new}) doesn't contain the last accepted commit {old}")
    commits = repo.commits(old, new)
    # Built from the installed key every time, so it can only ever hold that one.
    with tempfile.TemporaryDirectory(prefix="homelab-deploy-") as home:
        run(
            "gpg", "--batch", "--quiet", "--no-autostart", "--import",
            str(CONFIG / "signing-key.asc"), env={"GNUPGHOME": home},
        )
        for commit in commits:
            repo.verify_signature(commit, home)
    log(f"Verified {len(commits)} new commit(s), up to {new}")


def decrypt(content):
    """Decrypt an Ansible Vault file. Plain text is refused: it was committed by mistake."""
    if not content.startswith(b"$ANSIBLE_VAULT;"):
        raise DeployError("the secrets file isn't encrypted")
    with tempfile.TemporaryDirectory(prefix="homelab-deploy-") as folder:
        source = pathlib.Path(folder, "secrets")
        source.write_bytes(content)
        settings = pathlib.Path(folder, "ansible.cfg")  # empty: use the defaults
        settings.touch()
        return run(
            "ansible-vault", "decrypt", "--output", "-",
            "--vault-password-file", str(CONFIG / "vault-password"), str(source),
            env={"ANSIBLE_CONFIG": str(settings), "ANSIBLE_LOCAL_TEMP": folder}, cwd=folder,
        ).stdout


def compose(folder, *args, **kwargs):
    # Named explicitly, so a leftover compose.override.yaml is never picked up.
    return run(
        "docker", "compose", "--ansi", "never", "--progress", "plain",
        "--project-directory", str(folder), "-f", str(folder / "compose.yaml"), *args, **kwargs,
    )


def deploy(repo, commit, name, recreate):
    """Copy one stack from the commit and bring it up, or down if it's disabled."""
    files = repo.files(commit, f"stacks/{name}")
    disabled = files.pop(".disabled", None) is not None
    if ".env" in files:
        raise DeployError("secrets belong in secrets/, not in the stack folder")
    secret = repo.files(commit, "secrets").get(f"{name}.env")
    # Read everything first, so a bad secret leaves the running stack alone.
    contents = {path: (repo.read(blob), mode) for path, (mode, blob) in files.items()}
    if secret:
        contents[".env"] = (decrypt(repo.read(secret[1])), 0o600)

    folder = STACKS / name
    folder.mkdir(mode=0o755, exist_ok=True)
    for path, (content, mode) in contents.items():
        target = folder / path
        target.parent.mkdir(mode=0o755, parents=True, exist_ok=True)
        recreate |= write_file(target, content, mode)

    if disabled:
        compose(folder, "down", capture=False, timeout=300)
        return

    config = json.loads(compose(folder, "config", "--format", "json").stdout)
    for service, options in config["services"].items():
        if not PINNED.fullmatch(options.get("image", "")):
            raise DeployError(f"the image of service {service} isn't pinned by digest")
    # Compose can't see changes inside bind-mounted files, so force a recreate.
    force = ["--force-recreate"] if recreate else []
    compose(
        folder, "up", "--detach", "--quiet-pull", "--wait", "--wait-timeout", "120", *force,
        capture=False, timeout=1800,
    )


def deploy_master(args):
    repo = Repo(STATE / "repo.git")
    head = repo.fetch()

    if args.trust:
        if not COMMIT.fullmatch(args.trust):
            raise DeployError("--trust needs a full commit hash")
        if not repo.is_ancestor(args.trust, head):
            raise DeployError(f"{args.trust} isn't on {BRANCH}")
        state = load_state() or {"pending": []}
        save_state(args.trust, state["pending"])
        log(f"Trusting history up to {args.trust}")
        return

    state = load_state()
    if state is None:
        raise DeployError("no trusted commit yet: run homelab-deploy --trust COMMIT")
    accepted, retry = state["accepted"], set(state["pending"])
    verify_history(repo, accepted, head)

    existing = repo.stack_names(head)
    requested = existing if args.all else set(args.stack)
    if unknown := requested - existing:
        raise DeployError(f"no such stack: {', '.join(sorted(unknown))}")
    # Stacks deleted from the repo are left running.
    pending = (retry | repo.changed_stacks(accepted, head) | requested) & existing
    save_state(head, pending)
    if not pending:
        log("Nothing to deploy")

    failed = []
    for name in sorted(pending):
        log(f"Deploying {name}")
        try:
            # A failed deploy may have copied files without recreating the containers.
            deploy(repo, head, name, recreate=name in retry)
        except (DeployError, OSError) as error:
            log(f"FAILED {name}: {error}")
            failed.append(name)
        else:
            pending = pending - {name}
            save_state(head, pending)
    if failed:
        raise DeployError(f"failed, will retry on the next deploy: {', '.join(failed)}")


def main(argv=None):
    parser = argparse.ArgumentParser(prog="homelab-deploy", description="Deploy signed stacks.")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--stack", action="append", default=[], help="also deploy this stack")
    group.add_argument("--all", action="store_true", help="also deploy every stack")
    group.add_argument("--trust", metavar="COMMIT", help="accept history up to COMMIT")
    args = parser.parse_args(argv)

    for command in ("git", "gpg", "docker", "ansible-vault"):
        if not shutil.which(command):
            sys.exit(f"homelab-deploy: {command} isn't installed")
    os.umask(0o022)
    try:
        with open(STATE / "lock", "w", encoding="utf-8") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            deploy_master(args)
    except (DeployError, OSError) as error:
        sys.exit(f"homelab-deploy: {error}")


if __name__ == "__main__":
    main()
