terraform {
    required_providers {
        proxmox = {
            source = "bpg/proxmox"
            version = "0.91.0"
        }
    }

    backend "s3" {
        bucket = "homelab-infra"
        key      = "tf-state/proxmox.tfstate"
        region   = "us-east-005"
        endpoint = "https://s3.us-east-005.backblazeb2.com"

        skip_credentials_validation = true
        skip_metadata_api_check     = true
        skip_region_validation      = true
        skip_requesting_account_id  = true
        skip_s3_checksum            = true # May be required depending on version
        encrypt                     = true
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

resource "proxmox_virtual_environment_file" "userdata_base" {
    node_name = "pve"
    datastore_id = "local"
    content_type = "snippets"

    source_raw {
        data = templatefile("${path.module}/files/userdata_base.yaml", {
            ssh_pubkeys = var.dev_pubkeys
        })
        file_name = "userdata_base.yaml"
    }
}

data "proxmox_virtual_environment_file" "ubuntu_24_04_3_server_amd64_raw" {
  node_name    = "pve"
  datastore_id = "local"
  content_type = "import"
  file_name    = "noble-server-cloudimg-amd64.raw"
}

resource "proxmox_virtual_environment_vm" "ubuntu_dev_vm" {
    name = "ubuntu"

    node_name = var.node_name
    vm_id = 100
    machine = "q35"

    agent {
        enabled = true
        trim = true
        wait_for_ip {
            ipv4 = true
        }
        type = "virtio"
    }

    # if agent is not enabled, the VM may not be able to shutdown properly, and may need to be forced off
    stop_on_destroy = true

    bios = "ovmf"

    startup {
        order = "3"
        up_delay = "60"
        down_delay = "60"
    }

    cpu {
        cores = 2
        type = "x86-64-v2-AES"  # recommended for modern CPUs
    }

    memory {
        dedicated = 2048
        floating  = 2048 # set equal to dedicated to enable ballooning
    }

    disk {
        datastore_id = "local-zfs"
        import_from = data.proxmox_virtual_environment_file.ubuntu_24_04_3_server_amd64_raw.id
        interface = "scsi0"
        discard = "on"
        size = 40
    }

    efi_disk {
        datastore_id = "local-zfs"
        type = "4m" 
    }

    initialization {
        datastore_id = "local-zfs"

        ip_config {
            ipv4 {
                address = "dhcp"
            }
        }

        # user_account {
        #     keys = var.dev_pubkeys
        #     password = random_password.ubuntu_dev_password.result
        #     username = "ubuntu"
        # }

        user_data_file_id = proxmox_virtual_environment_file.userdata_base.id
    }

    network_device {
        bridge = "vmbr0"
        vlan_id = var.dev_vlan
    }

    operating_system {
        type = "l26"
    }

    tpm_state {
        datastore_id = "local-zfs"
        version = "v2.0"
    }
    
    serial_device {}
}

resource "proxmox_virtual_environment_vm" "docker_vm" {
    name = "dockervm"

    node_name = var.node_name
    vm_id = 120
    machine = "q35"

    agent {
        enabled = true
        trim = true
        wait_for_ip {
            ipv4 = true
        }
        type = "virtio"
    }

    # if agent is not enabled, the VM may not be able to shutdown properly, and may need to be forced off
    stop_on_destroy = true

    bios = "ovmf"

    startup {
        order = "2"
        up_delay = "60"
        down_delay = "60"
    }

    cpu {
        cores = 1
        type = "x86-64-v2-AES"  # recommended for modern CPUs
    }

    memory {
        dedicated = 2048
        floating  = 2048 # set equal to dedicated to enable ballooning
    }

    disk {
        datastore_id = "local-zfs"
        import_from = data.proxmox_virtual_environment_file.ubuntu_24_04_3_server_amd64_raw.id
        interface = "scsi0"
        discard = "on"
        size = 20
    }

    efi_disk {
        datastore_id = "local-zfs"
        type = "4m" 
    }

    initialization {
        datastore_id = "local-zfs"

        ip_config {
            ipv4 {
                address = "dhcp"
            }
        }

        user_account {
            keys = var.dev_pubkeys
            password = random_password.ubuntu_dev_password.result
            username = "ubuntu"
        }
    }

    network_device {
        bridge = "vmbr0"
        vlan_id = var.dev_vlan
    }

    operating_system {
        type = "l26"
    }

    tpm_state {
        datastore_id = "local-zfs"
        version = "v2.0"
    }
    
    serial_device {}
}

resource "proxmox_virtual_environment_vm" "temp" {
    name = "temp"

    node_name = var.node_name
    vm_id = 101
    machine = "q35"

    agent {
        enabled = true
        trim = true
        wait_for_ip {
            ipv4 = true
        }
        type = "virtio"
    }

    # if agent is not enabled, the VM may not be able to shutdown properly, and may need to be forced off
    stop_on_destroy = true

    bios = "ovmf"

    startup {
        order = "3"
        up_delay = "60"
        down_delay = "60"
    }

    cpu {
        cores = 2
        type = "x86-64-v2-AES"  # recommended for modern CPUs
    }

    memory {
        dedicated = 2048
        floating  = 2048 # set equal to dedicated to enable ballooning
    }

    disk {
        datastore_id = "local-zfs"
        import_from = data.proxmox_virtual_environment_file.ubuntu_24_04_3_server_amd64_raw.id
        interface = "scsi0"
        discard = "on"
        size = 4
    }

    efi_disk {
        datastore_id = "local-zfs"
        type = "4m" 
    }

    initialization {
        datastore_id = "local-zfs"

        ip_config {
            ipv4 {
                address = "dhcp"
            }
        }

        user_account {
            keys = var.dev_pubkeys
            password = random_password.ubuntu_dev_password.result
            username = "ubuntu"
        }
    }

    network_device {
        bridge = "vmbr0"
        vlan_id = var.dev_vlan
    }

    operating_system {
        type = "l26"
    }

    tpm_state {
        datastore_id = "local-zfs"
        version = "v2.0"
    }
    
    serial_device {}
}

resource "random_password" "ubuntu_dev_password" {
    length           = 32
    override_special = "_%@"
    special          = true
}
