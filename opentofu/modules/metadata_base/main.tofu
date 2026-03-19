terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.98.1"
    }
  }
}

resource "proxmox_virtual_environment_file" "metadata_base" {
  node_name    = var.node_name
  datastore_id = "local"

  source_raw {
    data = <<-EOF
        #cloud-config
        local-hostname: ${var.hostname}
        EOF

    file_name = "metadata_${var.hostname}.yaml"
  }
}
