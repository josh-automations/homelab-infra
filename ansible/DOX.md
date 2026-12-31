# ansible

## Purpose
Configures the provisioned hosts and deploys services onto them with Ansible playbooks.

## Ownership
Owns the inventory, all `install_*.yaml` playbooks, `update_servers.yaml`, `init_ols_couchdb.sh`, `collections.txt`, `install_collections.sh`, `check_collections.py`, `tests/`, and every file under `config/` (deployed by the playbooks). Guest creation is owned by ../opentofu.

## Local Contracts
- Run from this folder so relative `src: ./config/...` paths resolve: `ansible-playbook -i inventory.yaml install_<name>.yaml`.
- Tooling: from the repo root, `python3 -m venv venv && venv/bin/pip install -r requirements.txt`, then `ansible/install_collections.sh`. Recreate the venv rather than moving it; its scripts hard-code the absolute path.
- Default remote user is `ansible` (created by cloud-init in ../opentofu/modules/proxmox/userdata_generic); `pve` and `opnsense` use `root`.
- CD connects as `deploy`, whose key can only start `/usr/local/sbin/homelab-deploy` as root, without arguments. Never give it Docker access, a shell, or write access to `/opt/stacks/`. Bootstrap services stay in `/opt/<service>/` and are deployed by hand as `ansible`.
- Hosts live under `*.internal.joshquinto.com`; group `docker` = every host that gets Docker Engine (`docker_prod`, `ubuntu_dev`, `android_prod`, `runner_prod`).
- Compose services install to `/opt/<service>/` owned by `ansible`, and join the shared Docker network `external`; services published through cloudflared join `exposed` instead (both created by `install_docker.yaml`). Run `install_docker.yaml` before any service playbook.
- Pin container images in compose files as `name:tag@sha256:...`; bump them with `../scripts/bump_image.py` (see ../stacks/DOX.md).
- Secrets come from the environment (e.g. `GITEA_RUNNER_REGISTER_TOKEN`), never committed. Files needing them are Jinja templates (`*.j2`) deployed with `ansible.builtin.template`.

## Verification
- `ansible-playbook --syntax-check -i inventory.yaml <playbook>`; use `--check --diff` before applying where modules support it.
- After changing the deploy script: `venv/bin/python -m unittest discover -s ansible/tests` from the repo root. CD never updates the script; rerun `install_deploy_user.yaml`.
- When adding or bumping an image under `config/`: `scripts/trivy_scan.sh <image-substring>` from the repo root. Report any CRITICAL or HIGH finding to the user before committing.

## Feature Map
- **Docker engine + TLS remote API** — installs Docker, creates `external` and `exposed` networks, self-signed CA/cert, exposes TLS on tcp/2376. Every host in `docker` gets the engine; only `docker_prod` gets the networks and TLS API. Start: `install_docker.yaml`. Files: `config/docker/daemon.json`.
- **Swap** — 2 GB `/swapfile` on `docker_prod`, enabled on boot, as a cushion against short memory spikes. Changing the size means removing the old file first (`swapoff /swapfile && rm /swapfile`). Start: `install_swap.yaml`.
- **Android kernel modules** — installs and loads `binder_linux` and `binfmt_misc` on `android_prod` for redroid, and persists them across reboots and kernel updates. Start: `install_binder.yaml`.
- **Android** — redroid plus ws-scrcpy on `android_prod`, with ufw limiting port 8000 to the `docker` catalog host. Uses host networking and localhost-only adb instead of network `external`. Run `install_binder.yaml` first; manual steps are in the README. Start: `install_android.yaml`. Files: `config/android/`.
- **NFS shares** — NFS server on `nfs_prod` exporting `/srv/data/backups` and `/srv/data/media`, mounted on `docker_prod` at `/mnt/backups` (backrest repos) and `/mnt/media` (Jellyfin media, owned by uid 1000 for File Browser uploads). Start: `install_nfs.yaml`. Files: `config/nfs/exports`.
- **Gitea** — rootless Gitea server (SSH on 2222), SQLite in WAL mode with a 30 s lock timeout. Start: `install_gitea.yaml`. Files: `config/gitea/compose.yaml`.
- **Gitea Actions runner** — dind-rootless act runner registered to Gitea, on its own VM `runner_prod` because CI jobs run third-party code. Never put it on a host with other services: the container is privileged. It joins no shared Docker network, and its prod access is limited by ../opentofu/proxmox/firewall.tofu. Needs env `GITEA_RUNNER_REGISTER_TOKEN`; the token is used only when the `data` volume is empty. Start: `install_gitea_runner.yaml`. Files: `config/gitea-runner/compose.yaml.j2`.
- **Nginx Proxy Manager** — reverse proxy on 80/443, admin on 81. Start: `install_nginxpm.yaml`. Files: `config/nginxpm/compose.yaml`.
- **Cloudflare Tunnel connector** — cloudflared for the tunnel defined in ../opentofu/cloudflare; needs env `CLOUDFLARE_TUNNEL_TOKEN` (`tofu output -raw tunnel_token`). Start: `install_cloudflared.yaml`. Files: `config/cloudflared/compose.yaml.j2`.
- **WARP home beacon** — LAN-only nginx TLS endpoint on 3333 with a 10-year self-signed cert; prints the `home_network` values for ../opentofu/cloudflare. Start: `install_warp_beacon.yaml`. Files: `config/warp-beacon/`.
- **Signed stack deploys** — `homelab-deploy` on `docker_prod` fetches `master` and refuses it unless it moved forward and every new commit is signed by the key in `signing-key.asc`. It then copies the changed stacks to `/opt/stacks/<name>/`, decrypts their secrets, and runs Compose; failed stacks are retried on the next deploy. By hand, as `ansible`: `sudo homelab-deploy --stack <name>` or `--all`. `--trust <commit>` skips the check for older commits, so use it only after reviewing them (e.g. when changing the signing key, which is also set in the script). The playbook needs env `DEPLOY_SSH_PUBKEY` and, on the first run, `DEPLOY_VAULT_PASSWORD`; the first run trusts the local `HEAD`, which must be on `master`. State is in `/var/lib/homelab-deploy/`, the vault password in `/etc/homelab-deploy/`. Start: `config/homelab-deploy/homelab_deploy.py`. Files: `install_deploy_user.yaml`, `config/homelab-deploy/signing-key.asc`, `tests/test_homelab_deploy.py`, `../.gitea/workflows/deploy.yaml`.
- **Globe captive-portal probe** — `/bin/sh` loop on `opnsense` (daemon(8), started by an `rc.syshook.d/start` hook) that fetches `https://1.0.0.1/cdn-cgi/trace` via Globe every 2 s on a fixed schedule (2 s timeout). 7 failures in a row add the GLOBE monitor IP to pf table `globe_captive` and kill its states; 2 successes remove it. Worst-case failover is ~17 s only if the GLOBE_WAN gateway monitor uses Time period 10 s (default 60 s adds ~12 s). Logs as `globe-probe`. `globe_monitor_ip` must match the GLOBE_WAN gateway monitor IP. Needs ../opentofu/opnsense `globe_probe.tofu` applied first. Start: `install_globe_probe.yaml`. Files: `config/globe-probe/`.
- **PVE nginx proxy** — nginx on `pve`: 80 redirects to HTTPS, 443 proxies the web UI on 8006 with pveproxy's certificate (`/etc/pve/local/pveproxy-ssl.*`), started after `pve-cluster`. A drop-in on `pve-daily-update.service` reloads nginx after every run, so it never keeps serving the certificate that ACME renewal just revoked; after ordering a certificate by hand in the GUI, run `systemctl reload nginx`. Start: `install_pve_nginx.yaml`. Files: `config/pve-nginx/`.
- **Server updates** — apt update, upgrade, and dist-upgrade on every host except `opnsense`, one host at a time; reports hosts needing a reboot but does not reboot. Start: `update_servers.yaml`.
- **Apt cache** — apt-cacher-ng on `nfs_prod` (`apt-cache.internal.joshquinto.com:3142`), used by every host except `opnsense`. apt asks `apt-proxy-detect` for the proxy, which answers `DIRECT` when the cache is down and for HTTPS repos (e.g. Docker's), which aren't cached. Needs the DNS name and prod firewall rules from ../opentofu applied first. Start: `install_apt_cache.yaml`. Files: `config/apt-cache/`.
- **Ansible collections** — `collections.txt` pins each collection to a tag and commit. `install_collections.sh` installs them from shallow git clones, not Ansible Galaxy: from the pull mirror in the public Gitea org `mirrors`, or from GitHub if that fails or its commit doesn't match. Dependencies aren't resolved: when bumping a collection, check its `galaxy.yml` and list any dependency too, and give each new one a mirror. Start: `install_collections.sh`. Files: `collections.txt`.
- **Outdated collection check** — compares the pins with the newest release in the mirrors; with `--issue`, opens, updates or closes one Gitea issue. Run monthly by CI, because no vulnerability database covers collections. Start: `check_collections.py`. Files: `collections.txt`, `../.gitea/workflows/collections.yaml`.
- **Portainer** — Docker UI talking to the host over the TLS API. Start: `install_portainer.yaml`. Files: `config/portainer/compose.yaml`.
- **Proton Mail Bridge** — installs bridge + `pass` keyring on host group `proton_bridge` (not yet in inventory). Start: `install_protonmail_bridge.yaml`. Files: `config/protonmail_bridge/README`.
- **CouchDB init for Obsidian LiveSync** — standalone script configuring a CouchDB single node via REST; needs env `hostname`, `username`, `password` (optional `node`). Start: `init_ols_couchdb.sh`.

## Child DOX Index
- (none)
