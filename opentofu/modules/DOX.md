# opentofu/modules

## Purpose
Reusable OpenTofu modules, grouped by provider. `proxmox/` holds the modules `../proxmox/main.tofu` uses to build Proxmox guests.

## Ownership
Owns every module folder below. Which guests exist and their sizing is owned by ../proxmox (`main.tofu`).

## Local Contracts
- Each module declares inputs in `variables.tofu` and exports file/resource IDs as `id` in `outputs.tofu`. Changing a variable or output is an interface change: update callers in `../proxmox/main.tofu` in the same pass.
- Modules live under a folder named for their provider (`proxmox/<module>`). Modules in the same provider folder reference each other as `../<module>`.
- Each Proxmox module pins `bpg/proxmox` to the same version as ../proxmox.
- Guests use DHCP on bridge `vmbr0` with a VLAN tag; OS disks/EFI/TPM default to `local-zfs`, snippets/images to `local`.
- VMs import the Ubuntu 24.04 cloud image `noble-server-cloudimg-amd64.raw`; LXCs use template `ubuntu-24.04-standard_24.04-2_amd64.tar.zst`. Both must already exist on the node.

## Feature Map
- **Ubuntu VM** — q35/OVMF VM with qemu agent, TPM, ballooning, cloud-init user+meta data, and an optional NIC firewall flag (`firewall`). Exports the VM ID as `id`. Start: `proxmox/ubuntu_vm/main.tofu`. Files: `proxmox/ubuntu_vm/variables.tofu`, `proxmox/ubuntu_vm/outputs.tofu`, `proxmox/metadata_base/`.
- **Ubuntu LXC container** — unprivileged nested container with optional extra mount points. Start: `proxmox/ubuntu_cont/main.tofu`. Files: `proxmox/ubuntu_cont/variables.tofu`.
- **Generic cloud-init userdata** — uploads userdata that installs qemu-guest-agent and creates the passwordless-sudo `ansible` user with the given SSH key. Start: `proxmox/userdata_generic/main.tofu`. Files: `proxmox/userdata_generic/config/userdata_generic.yaml`, `proxmox/userdata_generic/outputs.tofu`. (`config/install_docker.sh` and `config/install_qemu_agent.sh` are not referenced by the module.)
- **Per-host cloud-init metadata** — uploads a `local-hostname` metadata file per VM. Start: `proxmox/metadata_base/main.tofu`. Files: `proxmox/metadata_base/outputs.tofu`.

## Child DOX Index
- (none)
