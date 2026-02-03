terraform {
    required_providers {
        proxmox = {
            source = "bpg/proxmox"
            version = "0.91.0"
        }
    }
}

provider "proxmox" {
    endpoint = var.endpoint
    username = "root@pam"
    password = "abcde12345"
    insecure = true
}


resource "proxmox_virtual_environment_download_file" "talos_1_12_0_nocloud_amd64" {
    content_type       = "iso"
    datastore_id       = "local"
    file_name          = "talos-1.12.0-nocloud-amd64.iso"
    node_name          = var.node_name
    url                = "https://factory.talos.dev/image/376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba/v1.12.0/nocloud-amd64.iso"
}
