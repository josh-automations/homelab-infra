# opentofu/modules

## Purpose
Reusable OpenTofu modules consumed by `../main.tofu` to build Proxmox guests.

## Ownership
Owns every module folder below. Which guests exist and their sizing is owned by ../ (`main.tofu`).

## Local Contracts
- Each module declares inputs in `variables.tofu` and exports file/resource IDs as `id` in `outputs.tofu`. Changing a variable or output is an interface change: update callers in `../main.tofu` in the same pass.
- Each module pins `bpg/proxmox` to the same version as the root config.
- Guests use DHCP on bridge `vmbr0` with a VLAN tag; OS disks/EFI/TPM default to `local-zfs`, snippets/images to `local`.
- VMs import the Ubuntu 24.04 cloud image `noble-server-cloudimg-amd64.raw`; LXCs use template `ubuntu-24.04-standard_24.04-2_amd64.tar.zst`. Both must already exist on the node.

## Feature Map
- **Ubuntu VM** — q35/OVMF VM with qemu agent, TPM, ballooning, cloud-init user+meta data. Start: `ubuntu_vm/main.tofu`. Files: `ubuntu_vm/variables.tofu`, `metadata_base/`.
- **Ubuntu LXC container** — unprivileged nested container with optional extra mount points. Start: `ubuntu_cont/main.tofu`. Files: `ubuntu_cont/variables.tofu`.
- **Generic cloud-init userdata** — uploads userdata that installs qemu-guest-agent and creates the passwordless-sudo `ansible` user with the given SSH key. Start: `userdata_generic/main.tofu`. Files: `userdata_generic/config/userdata_generic.yaml`, `userdata_generic/outputs.tofu`. (`config/install_docker.sh` and `config/install_qemu_agent.sh` are not referenced by the module.)
- **Per-host cloud-init metadata** — uploads a `local-hostname` metadata file per VM. Start: `metadata_base/main.tofu`. Files: `metadata_base/outputs.tofu`.

## Child DOX Index
- (none)
