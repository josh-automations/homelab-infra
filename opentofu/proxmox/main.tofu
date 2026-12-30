terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.98.1"
    }
  }

  backend "s3" {
    bucket   = "homelab-infra"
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
      method   = method.aes_gcm._method
      enforced = true
    }
  }
}

provider "proxmox" {
  endpoint  = var.endpoint
  api_token = var.api_token
  insecure  = true

  ssh {
    agent       = false
    username    = "root"
    private_key = file(var.pve_ssh_key_path)
  }
}

module "userdata_generic" {
  source     = "../modules/proxmox/userdata_generic"
  ssh_pubkey = var.dev_pubkey
}

module "ubuntu_dev_vm" {
  source           = "../modules/proxmox/ubuntu_vm"
  node_name        = var.node_name
  name             = "ubuntu"
  userdata_file_id = module.userdata_generic.id
  vm_id            = 100
  cpu_cores        = 2
  cpu_limit        = 32
  memory           = 8192
  disk_size        = 120
  vlan_id          = var.dev_vlan
}

module "docker_prod_vm" {
  source           = "../modules/proxmox/ubuntu_vm"
  node_name        = var.node_name
  name             = "docker"
  userdata_file_id = module.userdata_generic.id
  vm_id            = 120
  cpu_cores        = 4
  memory           = 12288
  disk_size        = 100
  vlan_id          = var.prod_vlan
  startup_order    = 2
  firewall         = true
}

module "nfs_vm" {
  source           = "../modules/proxmox/ubuntu_vm"
  node_name        = var.node_name
  name             = "nfs"
  userdata_file_id = module.userdata_generic.id
  vm_id            = 400
  cpu_cores        = 2
  memory           = 1024
  disk_size        = 1000
  vlan_id          = var.prod_vlan
  startup_order    = 0
  datastore_id     = "hdd"
  firewall         = true
}

# CI jobs run code from every repo's dependencies, so the runner gets its own VM,
# with only the prod access listed in firewall.tofu.
module "runner_vm" {
  source           = "../modules/proxmox/ubuntu_vm"
  node_name        = var.node_name
  name             = "runner"
  userdata_file_id = module.userdata_generic.id
  vm_id            = 140
  cpu_cores        = 4
  memory           = 6144
  disk_size        = 64
  vlan_id          = var.prod_vlan
  firewall         = true
}

module "android_vm" {
  source           = "../modules/proxmox/ubuntu_vm"
  node_name        = var.node_name
  name             = "android"
  userdata_file_id = module.userdata_generic.id
  vm_id            = 130
  cpu_cores        = 4
  memory           = 4096
  disk_size        = 32
  vlan_id          = var.prod_vlan
  firewall         = true
}
