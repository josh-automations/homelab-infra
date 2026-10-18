terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.98.1"
    }
  }
}

resource "proxmox_virtual_environment_file" "userdata_generic" {
  node_name    = var.node_name
  datastore_id = "local"

  source_raw {
    data = templatefile("${path.module}/config/userdata_generic.yaml", {
      ssh_pubkey = var.ssh_pubkey
    })
    file_name = "userdata_generic.yaml"
  }
}
