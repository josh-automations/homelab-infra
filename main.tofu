terraform {
    required_providers {
        proxmox = {
            source = "bpg/proxmox"
            version = "0.91.0"
        }
    }

    encryption {
        key_provider "pbkdf2" "_keyprovider" {
            passphrase = var.pbkdf2_passphrase
        }

        method "aes_gcm" "_method" {
            keys = key_provider.pbkdf2._keyprovider
        }

        state {
            method = method.aes_gcm._method
            enforced = true
        }
    }
}



provider "proxmox" {
    endpoint = var.endpoint
    api_token = var.api_token
    insecure = true
}


resource "proxmox_virtual_environment_download_file" "talos_1_12_0_nocloud_amd64" {
    content_type = "iso"
    datastore_id = "local"
    file_name = "talos-1.12.0-nocloud-amd64.iso"
    node_name = var.node_name
    url = "https://factory.talos.dev/image/376567988ad370138ad8b2698212367b8edcb69b5fd68c80be1f2ec7d603b4ba/v1.12.0/nocloud-amd64.iso"
}

resource "proxmox_virtual_environment_download_file" "ubuntu_24_04_3_server_amd64" {
    content_type = "iso"
    datastore_id = "local"
    file_name = "ubuntu-24-04-3-server-amd64.iso"
    node_name = var.node_name
    url = "https://releases.ubuntu.com/24.04.3/ubuntu-24.04.3-live-server-amd64.iso"
    checksum = "c3514bf0056180d09376462a7a1b4f213c1d6e8ea67fae5c25099c6fd3d8274b"
    checksum_algorithm = "sha256"
    upload_timeout = 1800
}
