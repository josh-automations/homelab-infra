# homelab-infra

Infrastructure as code for a single-node Proxmox homelab.

- **OpenTofu** provisions the VMs and configures Cloudflare and OPNsense.
- **Ansible** configures the hosts and deploys the core services.
- **Gitea Actions** deploys application stacks whenever they change on `master`.

## What it runs

| Host (`*.internal.joshquinto.com`) | VM ID | VLAN | Role |
|---|---|---|---|
| `ubuntu.dev` | 100 | dev (10) | Development box |
| `docker` | 120 | prod (20) | Docker host for Gitea, Nginx Proxy Manager, Portainer, cloudflared and the CD stacks |
| `android` | 130 | prod (20) | redroid + ws-scrcpy |
| `runner` | 140 | prod (20) | Gitea Actions runner, isolated because CI jobs run third-party code. It can reach only `docker` (443, 22) and the internet |
| `nfs` | 400 | prod (20) | NFS shares on `docker`: backups at `/mnt/backups`, Jellyfin media at `/mnt/media`. Also the apt cache (`apt-cache`, port 3142) |

**Dashboard.** `homepage.internal.joshquinto.com` shows the health of every service and the CPU and memory of each VM (`stacks/homepage`).

The Proxmox node (`pve`) and the OPNsense firewall (`opnsense`) are managed too, but not provisioned here.

**Network.** LAN can reach everything. DEV can reach the internet and PROD. PROD can reach only the internet. The Proxmox VM firewall denies prod → prod traffic by default, with explicit exceptions.

**Remote access.** Public apps are served through a Cloudflare Tunnel. Internal services have no public hostnames. They resolve under `internal.joshquinto.com` through OPNsense Unbound and are reachable only from enrolled Cloudflare WARP devices.

## Repository layout

```
opentofu/
  proxmox/      VMs on node pve, plus the prod VM firewall
  cloudflare/   Tunnel, WARP device enrollment, Gateway policies
  opnsense/     Unbound DNS overrides and inter-VLAN firewall rules
  modules/      Reusable Proxmox modules (VM, LXC, cloud-init)
  catalog/      Shared data: internal DNS names (services.yaml), subnets (networks.yaml)
ansible/        Inventory, install_*.yaml playbooks, config/ files, deploy script
stacks/         Application compose stacks deployed by CD (one folder per stack)
secrets/        Ansible Vault–encrypted .env files for stacks
scripts/        Pin and scan every image the repo uses
docs/           Runbooks
.gitea/         CD and collection check workflows
```

Each folder has a `DOX.md` that holds its rules, commands and feature map. **Read the `DOX.md` before changing anything in a folder.** The root [DOX.md](DOX.md) is the entry point.

## Prerequisites

- [OpenTofu](https://opentofu.org/)
- Python 3, for Ansible:
  ```sh
  python3 -m venv venv
  venv/bin/pip install -r requirements.txt
  ansible/install_collections.sh
  ```
- A Backblaze B2 bucket (`homelab-infra`) for OpenTofu state. Each root has its own state key and enforces client-side state encryption.
- On the Proxmox node: the Ubuntu 24.04 cloud image and LXC template (see [opentofu/modules/DOX.md](opentofu/modules/DOX.md)).

Secrets are never committed. OpenTofu reads them from each root's `*.tfvars` or `.envrc`. Ansible reads them from environment variables. Stack secrets live in `secrets/` and are encrypted with Ansible Vault. Each folder's `DOX.md` lists what it needs.

## Usage

### OpenTofu

Each root is applied on its own, from its folder:

```sh
cd opentofu/proxmox      # or cloudflare/, opnsense/
tofu init
tofu plan                # cloudflare: add -var-file=cloudflare.tfvars
tofu apply
```

Add or rename internal DNS names in `opentofu/catalog/services.yaml`, then apply `opnsense/`. Don't edit them by hand in OPNsense.

### Ansible

Run playbooks from `ansible/`:

```sh
cd ansible
../venv/bin/ansible-playbook -i inventory.yaml install_docker.yaml   # run first on Docker hosts
../venv/bin/ansible-playbook -i inventory.yaml install_<service>.yaml
../venv/bin/ansible-playbook -i inventory.yaml update_servers.yaml   # apt upgrade on all hosts
```

### Bootstrap order

1. `opentofu/proxmox`: create the VMs. Cloud-init adds the `ansible` user with the dev SSH key.
2. `opentofu/opnsense`: internal DNS and firewall rules. Apply from a LAN host.
3. Ansible: `install_docker.yaml`, `install_nfs.yaml`, then the core services (`install_gitea.yaml`, `install_gitea_runner.yaml`, `install_nginxpm.yaml`, `install_portainer.yaml`, `install_deploy_user.yaml`).
   Then `install_apt_cache.yaml`, so every host downloads apt packages through the cache on `nfs`.
   On the Proxmox node: `install_pve_nginx.yaml` (web UI on 443, nginx reloaded after each certificate renewal).
4. `opentofu/cloudflare`, then `install_cloudflared.yaml` with `CLOUDFLARE_TUNNEL_TOKEN` set from `tofu output -raw tunnel_token`.
5. Optional: `install_binder.yaml` then `install_android.yaml`, and `install_warp_beacon.yaml` for LAN-only WARP fallback.

To rebuild the `docker` VM and rotate its secrets, follow [docs/rebuild-docker-prod.md](docs/rebuild-docker-prod.md).

### Application stacks (CD)

On a push to `master` that changes `stacks/**` or `secrets/*.env`, [.gitea/workflows/deploy.yaml](.gitea/workflows/deploy.yaml) asks `docker` to deploy. That is all CI can do: its SSH key only starts [homelab-deploy](ansible/config/homelab-deploy/homelab_deploy.py), a root-owned script on `docker`. The script fetches `master`, checks that every new commit is signed by the trusted key, and deploys the changed stacks to `/opt/stacks/<name>/`.

- **Every commit needs that signature**, including merges, so don't merge with Gitea's buttons.
- To redeploy by hand: `ssh ansible@docker.internal.joshquinto.com sudo homelab-deploy --stack <name>`
- To roll back, push a signed `git revert`. The script refuses rewritten history.
- CD never updates the script itself. After changing it, rerun `install_deploy_user.yaml`.

To add a stack:

1. Create `stacks/<name>/compose.yaml`. Add a `healthcheck`, and pin the images with `scripts/pin_images.py`.
2. If it needs secrets, add `secrets/<name>.env` encrypted with `ansible-vault encrypt`.
3. Add a tile for it to the dashboard, `stacks/homepage/config/services.yaml`.
4. Push a signed commit to `master`.

To disable a stack, commit `stacks/<name>/.disabled` containing the reason. See [stacks/DOX.md](stacks/DOX.md) for the full rules.

The core services (Gitea, the runner, cloudflared, NPM, Portainer) are deployed by hand with Ansible, not by CD, because CD depends on them.

## Images

```sh
scripts/check_updates.py       # list images that have a newer version
scripts/bump_image.py gtd 1.41.0   # change an image's tag and digest (or `latest`)
scripts/pin_images.py          # pin new images by digest, and check existing pins
scripts/trivy_scan.sh          # scan every image for HIGH/CRITICAL vulnerabilities
scripts/trivy_scan.sh -l       # list images and whether each is pinned
```

Every image is written as `name:tag@sha256:...`, so a tag that someone moves can't change what runs. To bump one, run `bump_image.py`, or `/bump-version <name> <version>` in Claude Code, which also scans it and gives you the commit commands. If you edit a tag by hand, **delete the old digest** and run `pin_images.py`; otherwise the old version keeps running.

If the Gitea registry asks for a login, set `GITEA_REGISTRY_USER` and `GITEA_REGISTRY_TOKEN`.

## License

[MIT](LICENSE)
