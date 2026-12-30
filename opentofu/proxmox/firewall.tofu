# Prod VM firewall: default-deny between prod VMs. OPNsense can't see same-VLAN traffic, so
# prod -> prod is enforced here. Everything that crosses VLANs is filtered by ../opnsense/firewall.tofu.
locals {
  networks = yamldecode(file("${path.module}/../catalog/networks.yaml"))
  hosts    = yamldecode(file("${path.module}/../catalog/services.yaml")).hosts

  # Networks OPNsense already lets into prod: LAN, OPT1 (Proxmox host) and DEV.
  trusted_nets = {
    lan  = local.networks.subnets.lan
    opt1 = local.networks.subnets.opt1
    dev  = local.networks.subnets.opt2
  }

  # Prod VMs and the prod -> prod traffic each one accepts.
  prod_vms = {
    docker = {
      vm_id = module.docker_prod_vm.id
      allow = {
        # NPM serves every internal site on 443, so this opens all of them to android, not just the registry.
        "HTTPS (registry) from android" = { source = local.hosts.android, proto = "tcp", dport = "443" }
        # Same for the runner: limit it to Gitea with an NPM access list on the other sites.
        "HTTPS (Gitea) from runner"   = { source = local.hosts.runner, proto = "tcp", dport = "443" }
        "SSH (CD deploy) from runner" = { source = local.hosts.runner, proto = "tcp", dport = "22" }
      }
    }
    nfs = {
      vm_id = module.nfs_vm.id
      allow = {
        "NFSv4 from docker"      = { source = local.hosts.docker, proto = "tcp", dport = "2049" }
        "apt cache from docker"  = { source = local.hosts.docker, proto = "tcp", dport = "3142" }
        "apt cache from android" = { source = local.hosts.android, proto = "tcp", dport = "3142" }
      }
    }
    android = {
      vm_id = module.android_vm.id
      allow = {
        "ws-scrcpy from NPM on docker" = { source = local.hosts.docker, proto = "tcp", dport = "8000" }
      }
    }
    # Nothing in prod connects to the runner: it polls Gitea for jobs.
    runner = {
      vm_id = module.runner_vm.id
      allow = {}
    }
  }
}

# Host input stays ACCEPT (as with the firewall off), so 8006/22 on the Proxmox host are unaffected.
resource "proxmox_virtual_environment_cluster_firewall" "this" {
  enabled       = true
  input_policy  = "ACCEPT"
  output_policy = "ACCEPT"
}

resource "proxmox_virtual_environment_firewall_ipset" "trusted" {
  name    = "trusted"
  comment = "Non-prod networks allowed into prod VMs (managed by OpenTofu)"

  dynamic "cidr" {
    for_each = local.trusted_nets
    content {
      name    = cidr.value
      comment = cidr.key
    }
  }
}

resource "proxmox_virtual_environment_cluster_firewall_security_group" "prod_default" {
  name    = "prod-default"
  comment = "Baseline for prod VMs (managed by OpenTofu)"

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = "+${proxmox_virtual_environment_firewall_ipset.trusted.name}"
    comment = "Allow LAN, OPT1 and DEV"
  }
}

resource "proxmox_virtual_environment_firewall_options" "prod" {
  for_each = local.prod_vms

  node_name = var.node_name
  vm_id     = each.value.vm_id

  enabled       = true
  dhcp          = true
  ndp           = true
  input_policy  = "DROP"
  output_policy = "ACCEPT"
  log_level_in  = "info"

  # Turn on DROP only once the VM's allow rules exist.
  depends_on = [
    proxmox_virtual_environment_cluster_firewall.this,
    proxmox_virtual_environment_firewall_rules.prod,
  ]
}

resource "proxmox_virtual_environment_firewall_rules" "prod" {
  for_each = local.prod_vms

  node_name = var.node_name
  vm_id     = each.value.vm_id

  rule {
    security_group = proxmox_virtual_environment_cluster_firewall_security_group.prod_default.name
    comment        = "Prod baseline"
  }

  dynamic "rule" {
    for_each = each.value.allow
    content {
      type    = "in"
      action  = "ACCEPT"
      source  = rule.value.source
      proto   = rule.value.proto
      dport   = rule.value.dport
      comment = rule.key
    }
  }
}
