# Rebuild `docker_prod` after a suspected compromise

Replaces VM 120 (`docker`) with a clean one, restores its data, and rotates every secret it could read.

Written for the December 2026 Ansible Galaxy breach. CD installed collections from Galaxy during the attack window, and the `deploy` user is root-equivalent on this VM. For another incident, change the cutoff.

**Cutoff: 2026-12-14 21:19 UTC (2026-12-15 05:19 Manila)**, the first CD run that installed from Galaxy after the breach.

## Rules

- Run everything from your laptop **on the LAN**, unless a step names another host. Gitea, CD, the tunnel and WARP access are all down during the rebuild.
- Enter no new secret anywhere until the old VM is off (end of phase 2).
- Never copy executables, compose files or `/opt` from the old VM. They come from this repo.
- Commands start at the repo root. `<...>` is a value you fill in.

## 1. Prepare (nothing changes yet)

- [ ] You know the restic password of every Backrest repo, **stored off this VM**. Without it the backups are useless.
- [ ] A test restore works on another machine. Don't continue until it does.
- [ ] You have the OpenTofu `terraform.tfvars`, `cloudflare.tfvars` and `.envrc` files, and the current vault password.
- [ ] You have local clones of every repo you need from Gitea, including the sources of `gtd`, `meal-planner`, `redroid` and `ws-scrcpy`.
- [ ] Your own commits since the cutoff are all yours and signed (`G`):

  ```sh
  git log --since=2026-12-07 --format='%h %G? %an %s'
  ```

- [ ] You've written down what isn't in this repo: NPM proxy hosts, Backrest plans, Syncthing folders and devices, Gitea users and mirrors.
- [ ] On `pve`, note the VM's current MAC address and pick a backup storage with enough free space:

  ```sh
  qm config 120 | grep net0
  pvesm status --content backup
  ```

- [ ] The Ansible tooling is current: `ansible/install_collections.sh --force`

## 2. Final backup, then shut down

1. On the old VM, stop everything except Backrest and the proxy that serves its UI:

   ```sh
   docker ps --format '{{.Names}}' | grep -vxE 'backrest|nginxpm' | xargs docker stop
   ```

2. In Backrest, run a backup of every plan and wait for it to succeed.
3. On `pve`, shut the VM down and stop it from starting again:

   ```sh
   qm shutdown 120 --timeout 180
   qm status 120          # must say "stopped"
   qm set 120 --onboot 0
   ```

4. On `pve`, save the whole disk. This is your evidence and your way back:

   ```sh
   vzdump 120 --mode stop --compress zstd --storage <backup-storage>
   ```

   Check that it ends with `Backup job finished successfully`. The archive contains every old secret. If you ever boot it, restore it to a new VM ID and remove its network card first.

5. On `nfs`, freeze a copy of the backups, outside the NFS exports. Check the free space first:

   ```sh
   sudo du -sh /srv/data/backups; df -h /srv
   sudo cp -a /srv/data/backups /srv/backups-frozen
   ```

**The old VM stays off from here.**

## 3. Create the new VM

1. Replace the VM and its firewall. Proxmox deletes a VM's firewall config along with the VM, so all three go together:

   ```sh
   cd opentofu/proxmox
   tofu plan -out=rebuild.tfplan \
     -replace='module.docker_prod_vm.proxmox_virtual_environment_vm.vm' \
     -replace='proxmox_virtual_environment_firewall_rules.prod["docker"]' \
     -replace='proxmox_virtual_environment_firewall_options.prod["docker"]'
   ```

   **Stop if the plan replaces or destroys anything else**, above all `nfs_vm`, which holds the backups.

   ```sh
   tofu apply rebuild.tfplan
   rm rebuild.tfplan
   tofu plan              # must show no changes
   ```

2. The new VM has a new MAC address. DNS and firewall rules expect **192.168.7.22**, so update its DHCP reservation in OPNsense (not managed in this repo), then on `pve`:

   ```sh
   qm config 120 | grep net0
   qm reboot 120
   ```

3. Read the new SSH host key through the guest agent on `pve`, so you don't have to trust the network:

   ```sh
   qm guest exec 120 -- cat /etc/ssh/ssh_host_ed25519_key.pub
   ```

4. On your laptop, replace the old host key with that one:

   ```sh
   ssh-keygen -R docker.internal.joshquinto.com
   echo 'docker.internal.joshquinto.com ssh-ed25519 <key>' | tee -a ~/.ssh/known_hosts
   ssh ansible@docker.internal.joshquinto.com 'hostname -I; cloud-init status --wait'
   ```

## 4. Base setup

```sh
cd ansible
../venv/bin/ansible-playbook -i inventory.yaml install_swap.yaml
../venv/bin/ansible-playbook -i inventory.yaml install_docker.yaml --limit docker_prod
../venv/bin/ansible-playbook -i inventory.yaml install_nfs.yaml --limit docker_prod
../venv/bin/ansible-playbook -i inventory.yaml install_apt_cache.yaml --limit docker_prod
```

On the new VM, check that both networks and both mounts exist:

```sh
docker network ls | grep -E 'external|exposed'
findmnt /mnt/backups /mnt/media
```

## 5. Restore data

| Volumes | Restore from |
|---|---|
| `gitea_data`, `gitea_config` | **Before the cutoff** |
| `nginxpm_mariadb`, `nginxpm_letsencrypt` | **Before the cutoff**, or recreate by hand |
| `gtd_gtd-data`, `gtd_auth`, `gtd_handoff`, `gtd_strata-data` | Latest |
| `meal-planner_meal-planner-data` | Latest |
| `ols-couchdb_data-1`, `ols-couchdb_data-2` | Latest |
| `filebrowser_config`, `filebrowser_database` | Latest |
| `jellyfin_config` | Before the cutoff if you can lose the newer watch history (it holds plugins, which are code) |
| `syncthing_data` | Latest, **synced folders only** (see below) |
| `ols-couchdb_etc-1`, `ols-couchdb_etc-2` | Don't restore. Create them empty, or the old passwords stay in force |
| Portainer, Backrest, Docker certificates, WARP beacon | Don't restore. Start fresh |

"Latest" is lower risk because it is mostly data, but it was written while the VM was suspect.

1. On the new VM, open a root shell and find your snapshots. The leading space keeps the password out of the shell history:

   ```sh
   sudo -i
   apt install -y restic
   HISTCONTROL=ignorespace
    export RESTIC_PASSWORD='<repo password>'
   export RESTIC_REPOSITORY=/mnt/backups/<repo>
   restic check
   restic snapshots
   restic ls <snapshot> /userdata/docker    # confirms the volume names and path
   ```

2. Define a helper. It labels each volume the way Compose does, and refuses to touch one that already has data. It restores from the folder above `_data`, because restic doesn't restore the owner of the folder you name, and apps that don't run as root can't write to a `_data` owned by root:

   ```sh
   new_volume() { # <volume>
     docker volume create "$1" \
       --label com.docker.compose.project="${1%%_*}" \
       --label com.docker.compose.volume="${1#*_}"
   }
   restore_volume() { # <volume> <snapshot>
     local dir="/var/lib/docker/volumes/$1"
     if [ -n "$(ls -A "$dir/_data" 2>/dev/null)" ]; then
       echo "$1 already has data, skipped" >&2; return 1
     fi
     new_volume "$1" && restic restore "$2:/userdata/docker/$1" --target "$dir"
   }
   ```

3. Restore each volume in the table, before starting any service:

   ```sh
   restore_volume gitea_data <pre-cutoff snapshot>
   restore_volume gtd_gtd-data <latest snapshot>
   # ...and so on
   new_volume ols-couchdb_etc-1
   new_volume ols-couchdb_etc-2
   ```

4. Syncthing's device key was exposed, so restore everything except its config. It then creates a new device ID on first start:

   ```sh
   new_volume syncthing_data
   restic restore "<latest snapshot>:/userdata/docker/syncthing_data" \
     --target /var/lib/docker/volumes/syncthing_data --exclude /_data/config
   ls -A /var/lib/docker/volumes/syncthing_data/_data    # must not list "config"
   ```

5. Look for unexpected Git hooks, which run as code. This should print nothing:

   ```sh
   find /var/lib/docker/volumes/gitea_data/_data -path '*.git/hooks/*' -type f \
     ! -name '*.sample' ! -path '*.d/gitea' \
     ! -regex '.*/hooks/\(pre-receive\|update\|post-receive\|proc-receive\)'
   ```

6. Look for custom nginx config you didn't write:

   ```sh
   find /var/lib/docker/volumes/nginxpm_mariadb/_data/nginx/custom -type f 2>/dev/null
   ```

7. Leave the root shell with `exit`.

## 6. Nginx Proxy Manager and Gitea

```sh
cd ansible
../venv/bin/ansible-playbook -i inventory.yaml install_nginxpm.yaml
../venv/bin/ansible-playbook -i inventory.yaml install_gitea.yaml
```

**Nginx Proxy Manager** (`http://docker.internal.joshquinto.com:81`)

- [ ] Change the admin password. Check the users, proxy hosts and each host's Advanced tab.
- [ ] If certificates use a DNS challenge, create a new DNS API token and revoke the old one.
- [ ] Issue new certificates (new private keys), switch the hosts to them, then revoke and delete the old ones.

**Gitea**

1. On the VM, rewrite the standard hooks and list the users:

   ```sh
   docker exec gitea gitea admin regenerate hooks
   docker exec gitea gitea admin user list
   ```

2. Replace the internal signing secrets. Generate one value for each, put them in `app.ini` in the `gitea_config` volume, then run `docker restart gitea`:

   ```sh
   docker exec gitea gitea generate secret INTERNAL_TOKEN     # [security] INTERNAL_TOKEN
   docker exec gitea gitea generate secret JWT_SECRET         # [oauth2] JWT_SECRET
   docker exec gitea gitea generate secret LFS_JWT_SECRET     # [server] LFS_JWT_SECRET
   ```

   Leave `SECRET_KEY` alone: changing it breaks two-factor logins and stored mirror credentials.

3. In the web UI:
   - [ ] Change every user's password and re-enroll two-factor.
   - [ ] Delete all access tokens, OAuth apps, and any SSH key, deploy key or webhook you don't recognize.
   - [ ] Replace push-mirror credentials, and revoke the old ones on GitHub.
   - [ ] Delete the old runner and reset the runner registration token.
   - [ ] Replace the Actions secrets of **every** repo. This repo's are set in phase 7.

4. Push each repo from your laptop to bring back commits made after the cutoff. Never force: a rejected push means the histories differ, so find out why. **Leave this repo until phase 9**, because pushing it triggers CD.

5. Build and push the `gtd` and `meal-planner` images by hand on `ubuntu.dev`, at the versions in their compose files. Phase 9 needs them, and the runner that normally builds them doesn't exist yet. For each one:

   ```sh
   git clone --branch v<version> ssh://git@gitea.internal.joshquinto.com:2222/josh/<repo>.git
   cd <repo>
   git rev-parse v<version>    # must match your trusted clone
   docker build --pull --no-cache -t gitea.internal.joshquinto.com/josh/<repo>:<version> .
   docker push gitea.internal.joshquinto.com/josh/<repo>:<version>
   ```

   `redroid` and `ws-scrcpy` can wait until the runner is up: `android` already has its images.

## 7. Rotate the CD secrets

1. Create a new deploy key and a new vault password. Store both in your password manager:

   ```sh
   ssh-keygen -t ed25519 -N '' -C homelab-cd -f ~/.ssh/homelab_deploy_2
   (umask 077; openssl rand -base64 32 > ~/.vault_pass_new)
   ```

2. Change the values **first**. The old ones stay readable in Git history to anyone with the old vault password, so changing only that password protects nothing:

   ```sh
   # New COUCHDB_PASSWORD_1 and COUCHDB_PASSWORD_2
   venv/bin/ansible-vault edit secrets/obsidian-couchdb.env
   # MP_INITIAL_* are ignored once an account exists, so remove their values
   venv/bin/ansible-vault edit secrets/meal-planner.env
   ```

3. Then change the vault password:

   ```sh
   venv/bin/ansible-vault rekey --new-vault-password-file ~/.vault_pass_new secrets/*.env
   ```

4. Replace the dashboard's Proxmox token, encrypting it with the new password:

   ```sh
   cd opentofu/proxmox
   tofu apply -replace=proxmox_virtual_environment_user_token.homepage
   tofu output -raw homepage_env | ../../venv/bin/ansible-vault encrypt \
     --vault-password-file ~/.vault_pass_new --output ../../secrets/homepage.env
   cd ../..
   ```

5. In Gitea, set this repo's Actions secrets:
   - `DEPLOY_SSH_KEY`: the contents of `~/.ssh/homelab_deploy_2`
   - `DEPLOY_KNOWN_HOSTS`: `docker.internal.joshquinto.com ssh-ed25519 <key from phase 3>`
   - `VAULT_PASSWORD`: the contents of `~/.vault_pass_new`

## 8. Remaining core services

1. **Deploy user**

   ```sh
   cd ansible
   DEPLOY_SSH_PUBKEY="$(cat ~/.ssh/homelab_deploy_2.pub)" \
     ../venv/bin/ansible-playbook -i inventory.yaml install_deploy_user.yaml
   ```

2. **Portainer**: create its admin account right away, because setup times out after a few minutes.

   ```sh
   ../venv/bin/ansible-playbook -i inventory.yaml install_portainer.yaml
   ```

3. **Cloudflare tunnel**: in the Cloudflare dashboard, open the tunnel and refresh its token. Then run this and check that the token differs from the old one:

   ```sh
   cd ../opentofu/cloudflare
   tofu apply -refresh-only -var-file=cloudflare.tfvars
   export CLOUDFLARE_TUNNEL_TOKEN="$(tofu output -raw tunnel_token)"
   cd ../../ansible
   ../venv/bin/ansible-playbook -i inventory.yaml install_cloudflared.yaml
   unset CLOUDFLARE_TUNNEL_TOKEN
   ```

4. **WARP beacon**, only if `home_network` is set in `cloudflare.tfvars`. It gets a new certificate, so copy the printed `sha256` there and apply `opentofu/cloudflare`:

   ```sh
   ../venv/bin/ansible-playbook -i inventory.yaml install_warp_beacon.yaml
   ```

## 9. Stacks, runner and CD

1. Create a Gitea token with only `read:package`, then deploy every stack from your laptop. This also logs the `deploy` user in to the registry, which later CD runs may need:

   ```sh
   cd ansible
   export GITEA_REGISTRY_USER=<user>
   read -rs GITEA_REGISTRY_TOKEN; export GITEA_REGISTRY_TOKEN
   for stack in backrest gtd meal-planner obsidian-couchdb filebrowser jellyfin syncthing homepage; do
     ../venv/bin/ansible-playbook -i inventory.yaml deploy_stack.yaml -e "stack=$stack" \
       --private-key ~/.ssh/homelab_deploy_2 \
       --vault-password-file ~/.vault_pass_new || break
   done
   unset GITEA_REGISTRY_TOKEN
   ```

2. Set up CouchDB again, because its config volumes are new. Do this once per instance, then update the password in Obsidian on every device:

   ```sh
   hostname=https://<public hostname> username=obsidian password='<new password>' bash init_ols_couchdb.sh
   ```

3. Finish each app:
   - [ ] GTD (also covers Strata), Meal Planner, File Browser and Jellyfin: change passwords and sign out other sessions.
   - [ ] Syncthing: set a GUI password, re-add the folders and pair every device with the new device ID. Remove the old ID from each device. Then turn off the GUI host check again (see `stacks/DOX.md`).
   - [ ] Backrest: set a login and create **new repos with new passwords**. The old password was exposed.

4. Register the runner again. It lives on its own VM (`runner`), so remove its old registration there first. If you suspect that VM too, rebuild it instead (`tofu apply -replace=module.runner_vm.proxmox_virtual_environment_vm.vm`), then run `install_docker.yaml --limit runner_prod`:

   ```sh
   ssh ansible@runner.internal.joshquinto.com \
     'cd /opt/gitea-runner && docker compose down --volumes'
   ```

   Then start it with the new registration token:

   ```sh
   read -rs GITEA_RUNNER_REGISTER_TOKEN; export GITEA_RUNNER_REGISTER_TOKEN
   ../venv/bin/ansible-playbook -i inventory.yaml install_gitea_runner.yaml
   unset GITEA_RUNNER_REGISTER_TOKEN
   ```

5. Build the image CD runs in, because the restored registry may not have it. Set this repo's Actions secret `PAT` to a Gitea token with `write:package`, then in the web UI run the **CI Image** workflow and wait for it to pass.

6. Commit the changed secrets and push. The push is also the test of CD:

   ```sh
   cd ..
   git add secrets
   git commit -S -m "Rotate stack secrets and vault password"
   git push
   ```

## 10. Check and clean up

- [ ] The CD run succeeds, and the CI Image run's log shows the collections coming from Gitea or GitHub, not Galaxy.
- [ ] Every tile on `homepage.internal.joshquinto.com` is healthy.
- [ ] Public apps load from outside your network, and internal ones load over WARP.
- [ ] The old deploy key is refused: `ssh -i <old key> deploy@docker.internal.joshquinto.com`
- [ ] A new Backrest backup succeeds, and you can restore a file from it.
- [ ] The new vault password is in your password manager, and `~/.vault_pass_new` is deleted.
- [ ] If the `android` VM holds any accounts, review it: the old VM could control it through ws-scrcpy.

Keep the disk archive and `/srv/backups-frozen` until the Galaxy investigation has published its findings and you're sure nothing is missing. Then delete both, along with the old Backrest repos: they contain the old secrets.

## If you need to go back

Before phase 7, you can restore the archive from phase 2 on `pve`. This **overwrites the new VM** and brings back the suspect one, so use it only to recover data or service in an emergency:

```sh
qm stop 120
qmrestore <archive> 120 --force
```

Its MAC address also returns, so change the DHCP reservation back. OpenTofu may then show differences.
