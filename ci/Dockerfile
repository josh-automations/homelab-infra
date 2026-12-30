# Image that the deploy workflow runs in: Ansible and the pinned collections, so a
# deploy needs nothing from PyPI, GitHub or Ansible Galaxy. Built, scanned and
# published by .gitea/workflows/ci-image.yaml. Build from the repo root:
#   docker build -f ci/Dockerfile .
FROM python:3.13-slim-trixie

RUN apt-get update \
  && apt-get upgrade -y \
  && apt-get install -y --no-install-recommends ca-certificates git openssh-client \
  && rm -rf /var/lib/apt/lists/*

# Same layout as the repo, because install_collections.sh expects ../venv.
WORKDIR /opt/ci
COPY requirements.txt ./
COPY ansible/install_collections.sh ansible/collections.txt ansible/
# pip isn't needed after this, and the libraries bundled in it fail the scan.
RUN python3 -m venv venv \
  && venv/bin/pip install --no-cache-dir -r requirements.txt \
  && ansible/install_collections.sh -p /usr/share/ansible/collections \
  && venv/bin/pip uninstall -y pip \
  && python3 -m pip uninstall -y --root-user-action=ignore pip

ENV PATH="/opt/ci/venv/bin:$PATH"

# Fail the build if a module that deploys need is missing. ansible-doc exits 0 even
# then, but prints an empty JSON object.
RUN ansible-playbook --version \
  && for module in docker_login docker_compose_v2; do \
    ansible-doc --json "community.docker.$module" | grep -q "\"community.docker.$module\"" || exit 1; \
  done
