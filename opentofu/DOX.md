# opentofu

## Purpose
OpenTofu root configuration that provisions the homelab's Proxmox VMs on node `pve`.

## Ownership
Owns `main.tofu`, `variables.tofu`, and `.terraform.lock.hcl`. Reusable module internals are owned by ./modules. Cloudflare config is a separate root owned by ./cloudflare.

## Local Contracts
- Run from this folder: `tofu init`, `tofu plan`, `tofu apply`.
- Provider: `bpg/proxmox`, pinned to the same version here and in every module's `required_providers`. Bump them together.
- State lives in the Backblaze B2 S3 backend (`homelab-infra` bucket, key `tf-state/proxmox.tfstate`) with client-side encryption enforced via `pbkdf2_passphrase`. Never disable `enforced` or commit local state.
- Secrets (`api_token`, `pbkdf2_passphrase`, `dev_pubkey`, `pve_ssh_key_path`) come from `*.tfvars` or env (`.envrc`), which are gitignored. Never commit them.
- VM IDs: 1xx = workload VMs (100 dev, 120 docker prod), 4xx = infrastructure (400 nfs, 410 reserved for proton bridge LXC). VLANs: dev 10, prod 20, mgmt 30.
- `startup_order`: lower boots first; nfs (0) must start before the docker host (2), which mounts it.

## Verification
- `tofu fmt -check -recursive` and `tofu validate` should pass; review `tofu plan` before any apply.

## Feature Map
- **Dev VM** — Ubuntu dev box (VM 100, dev VLAN, CPU-limited). Start: `main.tofu` (`module "ubuntu_dev_vm"`). Files: `modules/ubuntu_vm/`.
- **Docker prod VM** — Docker host for services (VM 120, prod VLAN). Start: `main.tofu` (`module "docker_prod_vm"`). Files: `modules/ubuntu_vm/`.
- **NFS VM** — backup storage server on the `hdd` datastore (VM 400, prod VLAN). Start: `main.tofu` (`module "nfs_vm"`). Files: `modules/ubuntu_vm/`.
- **Proton Mail Bridge LXC** — currently commented out. Start: `main.tofu` (`module "protonmail_bridge_lxc"`). Files: `modules/ubuntu_cont/`.
- **State backend & encryption** — B2 S3 backend with AES-GCM state encryption. Start: `main.tofu` (`terraform` block). Files: `variables.tofu`.

## Child DOX Index
- cloudflare/ — separate root (own state): Cloudflare Tunnel and Zero Trust WARP device access.
- modules/ — reusable modules: VM, LXC container, and cloud-init userdata/metadata files.
