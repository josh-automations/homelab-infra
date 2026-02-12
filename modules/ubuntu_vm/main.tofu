terraform {
    required_providers {
        proxmox = {
            source = "bpg/proxmox"
            version = "0.91.0"
        }
    }
}

data "proxmox_virtual_environment_file" "ubuntu_24_04_3_server_amd64_raw" {
  node_name    = "pve"
  datastore_id = "local"
  content_type = "import"
  file_name    = "noble-server-cloudimg-amd64.raw"
}

module "metadata" {
    source = "../metadata_base"
    hostname = var.name
    node_name = var.node_name
}

resource "proxmox_virtual_environment_vm" "vm" {
    name = var.name

    node_name = var.node_name
    vm_id = var.vm_id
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
        order = var.startup_order
        up_delay = "60"
        down_delay = "60"
    }

    cpu {
        cores = var.cpu_cores
        type = "x86-64-v2-AES"  # recommended for modern CPUs
        limit = var.cpu_limit
    }

    memory {
        dedicated = var.memory
        floating  = var.memory # set equal to dedicated to enable ballooning
    }

    disk {
        datastore_id = "local-zfs"
        import_from = data.proxmox_virtual_environment_file.ubuntu_24_04_3_server_amd64_raw.id
        interface = "scsi0"
        discard = "on"
        size = var.disk_size
    }

    efi_disk {
        datastore_id = "local-zfs"
        type = "4m"
    }

    initialization {
        datastore_id = "local-zfs"
        interface = "scsi1"

        ip_config {
            ipv4 {
                address = "dhcp"
            }
        }

        user_data_file_id = var.userdata_file_id
        meta_data_file_id = module.metadata.id
    }

    network_device {
        bridge = "vmbr0"
        vlan_id = var.vlan_id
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