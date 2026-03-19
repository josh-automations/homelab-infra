terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.98.1"
    }
  }
}

resource "proxmox_virtual_environment_oci_image" "ubuntu_24_04" {
  node_name    = "pve"
  datastore_id = "local"
  reference    = "docker.io/library/ubuntu:24.04"
}

resource "proxmox_virtual_environment_container" "cont" {
  node_name = var.node_name
  vm_id     = var.vm_id

  cpu {
    cores = var.cpu_cores
  }

  disk {
    datastore_id = "local-zfs"
    size = var.disk_size
  }

  initialization {
    hostname = var.name

    ip_config {
      ipv4 {
        address = "dhcp"
      }
    }

    user_account {
      keys = [var.ssh_pubkey]
    }
  }

  memory {
    dedicated = var.memory
  }

  startup {
    order      = var.startup_order
    up_delay   = "60"
    down_delay = "60"
  }

  network_interface {
    name = "veth0"
    bridge  = "vmbr0"
    vlan_id = var.vlan_id
  }

  operating_system {
    template_file_id = proxmox_virtual_environment_oci_image.ubuntu_24_04.id
    type = "ubuntu"
  }

  dynamic mount_point {
    for_each = toset(var.new_volume_mounts)

    content {
      volume = mount_point.value.volume
      path = mount_point.value.path
      size = mount_point.value.size
    }
  }

  unprivileged = true
}
