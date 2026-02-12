terraform {
    required_providers {
        proxmox = {
            source = "bpg/proxmox"
            version = "0.91.0"
        }
    }
}

resource "proxmox_virtual_environment_file" "userdata_docker" {
    node_name = var.node_name
    datastore_id = "local"

    source_raw {
        data = templatefile("${path.module}/config/userdata_docker.yaml", {
            ssh_pubkey = var.ssh_pubkey
        })
        file_name = "userdata_docker.yaml"
    }
}
