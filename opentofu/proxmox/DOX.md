# opentofu/proxmox

Sub-root: separate OpenTofu root with its own state, applied independently of the other roots in ../.

## Purpose
Provisions the homelab's Proxmox VMs on node `pve`.

## Ownership
Owns `main.tofu`, `firewall.tofu`, `monitoring.tofu`, `variables.tofu`, and `.terraform.lock.hcl`. Module internals are owned by ../modules (`../modules/proxmox/`). Inherits all parent rules and adds the ones below.

## Local Contracts
- Run from this folder: `tofu init`, `tofu plan`, `tofu apply`.
- Provider: `bpg/proxmox`, pinned to the same version here and in every module's `required_providers`. Bump them together.
- State key: `tf-state/proxmox.tfstate`.
- Secrets: `api_token`, `pbkdf2_passphrase`, `dev_pubkey` and `pve_ssh_key_path` go in `terraform.tfvars`; B2 credentials go in `.envrc`.
- VM IDs: 1xx = workload VMs (100 dev, 120 docker prod, 130 android, 140 runner), 4xx = infrastructure (400 nfs, 410 reserved for proton bridge LXC). VLANs: dev 10, prod 20, mgmt 30.
- Prod VM firewall (`firewall.tofu`): prod VMs drop inbound by default and accept the `trusted` ipset (LAN, OPT1, DEV from ../catalog/networks.yaml) plus each VM's `allow` entries in `local.prod_vms`. Add prod → prod exceptions there. A new prod VM needs `firewall = true` on its module and an entry in `local.prod_vms`. The cluster firewall keeps host input ACCEPT, so the Proxmox host itself is unfiltered.
- Monitoring access (`monitoring.tofu`): user `homepage@pve` with `PVEAuditor` on `/` and token `dashboard` (no privilege separation) for ../../stacks/homepage. Its secret is shown only at creation: `tofu output -raw homepage_env` prints the contents of `../../secrets/homepage.env`. Recreating the token changes the secret.
- `startup_order`: lower boots first; nfs (0) must start before the docker host (2), which mounts it.

## Feature Map
- **Dev VM** — Ubuntu dev box (VM 100, dev VLAN, CPU-limited). Start: `main.tofu` (`module "ubuntu_dev_vm"`). Files: `../modules/proxmox/ubuntu_vm/`.
- **Docker prod VM** — Docker host for services (VM 120, prod VLAN). Start: `main.tofu` (`module "docker_prod_vm"`). Files: `../modules/proxmox/ubuntu_vm/`.
- **Android VM** — dedicated redroid host (VM 130, prod VLAN). Start: `main.tofu` (`module "android_vm"`). Files: `../modules/proxmox/ubuntu_vm/`.
- **Runner VM** — isolated host for the Gitea Actions runner (VM 140, prod VLAN), kept apart from `docker` because CI jobs run third-party code. Start: `main.tofu` (`module "runner_vm"`). Files: `firewall.tofu`, `../modules/proxmox/ubuntu_vm/`.
- **NFS VM** — backup and media storage server, plus the apt cache, on the `hdd` datastore (VM 400, prod VLAN). Start: `main.tofu` (`module "nfs_vm"`). Files: `../modules/proxmox/ubuntu_vm/`.
- **Prod VM firewall** — default-deny prod → prod, with per-VM exceptions (docker → nfs 2049, docker and android → nfs 3142 for the apt cache, docker → android 8000, android → docker 443 for image pulls, runner → docker 443 for Gitea and 22 for deploys). Start: `firewall.tofu`. Files: `../catalog/networks.yaml`, `../catalog/services.yaml`.
- **Dashboard API token** — read-only Proxmox user and token for the Homepage dashboard. Start: `monitoring.tofu`. Files: `../../stacks/homepage/config/proxmox.yaml`.
- **State backend & encryption** — B2 S3 backend with AES-GCM state encryption. Start: `main.tofu` (`terraform` block). Files: `variables.tofu`.

## Child DOX Index
- (none)
