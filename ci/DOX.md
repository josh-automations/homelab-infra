# ci

## Purpose
The container image that the deploy workflow runs in, so a deploy needs nothing from PyPI, GitHub or Ansible Galaxy.

## Ownership
Owns `Dockerfile`. The workflows that build and use the image are in ../.gitea/workflows. Its contents are pinned by ../requirements.txt and ../ansible/collections.txt.

## Local Contracts
- Image: `gitea.internal.joshquinto.com/josh/homelab-ci`. `stable` is what deploys use, and only `ci-image.yaml` moves it, after a build passes its scan. Each build also gets a `<date>-<commit>` tag; to roll back, point `stable` at an older one.
- Build from the repo root: `docker build -f ci/Dockerfile .`
- No Node and no pip in the image: jobs that use it can't run JavaScript actions such as `actions/checkout`, or install packages.
- `ci-image.yaml` needs the Actions secret `PAT`, set on this repo with a token that has only `write:package`: Gitea's job token can't push packages. It uses no third-party actions, because that job holds the token.
- CD can't run without `stable`. On a new Gitea, run the CI Image workflow before the first deploy.

## Verification
- The build fails if a module that deploys need is missing. The workflow's scan fails on fixable HIGH or CRITICAL findings.
- `scripts/trivy_scan.sh homelab-ci` from the repo root scans the published image.

## Feature Map
- **CI image** — Ansible and the pinned collections on `python:3.13-slim-trixie`, rebuilt when its inputs change and monthly. Start: `Dockerfile`. Files: `../.gitea/workflows/ci-image.yaml`, `../.gitea/workflows/deploy.yaml`, `../requirements.txt`, `../ansible/collections.txt`, `../ansible/install_collections.sh`.

## Child DOX Index
- (none)
