# stacks

## Purpose
Compose stacks for applications, deployed by CD. One folder per stack.

## Ownership
Owns everything under stacks/ and the matching encrypted files in ../secrets/. Deployment logic is owned by ../ansible (`deploy_stack.yaml`). Bootstrap services (Gitea, runner, cloudflared, Nginx Proxy Manager, Portainer, WARP beacon) never go here: CD depends on them, so they stay in ../ansible/config.

## Local Contracts
- Each stack is `stacks/<name>/compose.yaml` plus any config files it bind-mounts with relative paths. `<name>` uses lowercase letters, digits, `-` and `_`.
- The folder name becomes the Compose project name. When migrating under a new name, pin each existing volume with `external: true` and `name:`, or the stack starts on new, empty volumes.
- A stack deploys to `/opt/stacks/<name>/` as user `deploy`.
- Never put secrets in stacks/. Put them in `../secrets/<name>.env`, encrypted with Ansible Vault; they deploy as `.env` with mode `0600`.
- Pin image tags; never use `latest`.
- Add a `healthcheck` where the image allows it, or a failed start won't fail the deploy.
- To disable a stack, commit `stacks/<name>/.disabled` containing the reason. Deploys then remove its containers and keep its volumes. Delete the file to re-enable it.
- Deleting a file here doesn't delete it from the host.
- Backrest backs up every Docker volume (`/var/lib/docker/volumes`) but no host bind mount. Keep state worth restoring in named volumes, and bulk data that must not be backed up in host paths. An image-declared `VOLUME` you don't map becomes an anonymous volume and gets backed up too: override it (e.g. `tmpfs`).

## Verification
- `docker compose -f stacks/<name>/compose.yaml config --quiet`
- When adding or bumping an image: `scripts/trivy_scan.sh <image-substring>` from the repo root. Report any CRITICAL or HIGH finding to the user before committing, and prefer a tag that fixes it.

## Feature Map
- **Backrest** — restic backup UI for Docker volumes, storing repositories on the NFS share at `/mnt/backups`. Start: `backrest/compose.yaml`.
- **Obsidian CouchDB** — two CouchDB instances for Obsidian LiveSync, reached through cloudflared on network `exposed`; needs `COUCHDB_PASSWORD_1` and `COUCHDB_PASSWORD_2`. Start: `obsidian-couchdb/compose.yaml`. Files: `../secrets/obsidian-couchdb.env`, `../ansible/init_ols_couchdb.sh`.
- **GTD** — self-built GTD app (`gtdd`) plus Strata, its outliner (same image, `stratad` entrypoint), reached through cloudflared on network `exposed` at `gtd.` and `strata.joshquinto.com`. Strata signs in with the GTD account through the shared `auth` volume (`auth.db`). gtdd hands references off as files into the shared `handoff` volume, which stratad imports as `#inbox` pages. SilverBullet (`notes` volume, needs `SB_USER`) is legacy and read-only. It stays only until its pages are imported with `stratad import`. Start: `gtd/compose.yaml`. Files: `../secrets/gtd.env`.
- **Jellyfin** — media server at `jellyfin.internal.joshquinto.com` (NPM → `jellyfin:8096` on network `external`, with no published ports). Its config/metadata named volume is backed up. Media is the NFS bind mount `/mnt/media` at `/media` (read-only, never backed up). `/cache` is tmpfs. The admin account is created in the first-run web wizard. Start: `jellyfin/compose.yaml`.
- **File Browser** — web upload/manage UI for the Jellyfin media share at `filebrowser.internal.joshquinto.com` (NPM → `filebrowser:80` on network `external`). It mounts `/mnt/media` read-write at `/srv` and runs as uid 1000, which owns the share. Users and settings live in named volumes, which are backed up. On first run, the `admin` password is printed in the container log. Start: `filebrowser/compose.yaml`.
- **Syncthing** — one always-on Syncthing node for every household user's synced folders, with its GUI public at `syncthing.joshquinto.com` (cloudflared on network `exposed` → `syncthing:8384`), behind Cloudflare Access (`access_apps` in ../opentofu/cloudflare) and the GUI login; no internal NPM host. The GUI host check is disabled (`syncthing cli config gui insecure-skip-host-check set true`) so it works behind the tunnel. It publishes 22000/tcp+udp so LAN devices connect directly. Off-LAN devices go through Syncthing's public relays. Each folder lives at `/var/syncthing/<user>/<folder>` and is shared only with that user's devices. Leave the introducer setting off, so devices never learn about each other or about folders not shared with them. Config, keys and folders live in the named volume `data`, which is backed up. Folders use staggered versioning on this node. Start: `syncthing/compose.yaml`.

## Child DOX Index
- (none)
