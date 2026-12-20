locals {
  networks = yamldecode(file("${path.module}/../catalog/networks.yaml"))
  hosts    = yamldecode(file("${path.module}/../catalog/services.yaml")).hosts

  # Prod -> private-network exceptions, evaluated before the prod private-net block.
  # Same-VLAN (prod -> prod) traffic never reaches OPNsense; see ../proxmox/firewall.tofu for that.
  # Example: "dev-runner-ssh" = { source = "192.168.7.22", destination = "192.168.5.140", protocol = "TCP", port = "22" }
  # source defaults to "any" (every PROD host); set it to limit an exception to one host.
  prod_exceptions = {
    # Homepage dashboard (stacks/homepage) on docker reads VM stats from the Proxmox API (nginx on pve).
    "homepage-pve" = { source = local.hosts.docker, destination = local.hosts.pve, protocol = "TCP", port = "443" }
  }

  # OPNsense interface IDs: lan = LAN, opt1 = OPT1 (Proxmox host), opt2 = DEV, opt3 = PROD.
  # interface = "" makes a floating rule (all interfaces).
  # Net tokens: "<if>" = interface net, "<if>ip" = interface address, "(self)" = every firewall address.
  # Rules are ordered by seq; order only matters within one interface.
  rule_defaults = {
    action      = "pass"
    direction   = "in"
    source      = "any"
    ip_protocol = "inet"
    protocol    = "any"
    destination = "any"
    port        = ""
    log         = false
    gateway     = ""
  }

  rule_specs = merge(
    {
      # LAN and OPT1: allow anything (pre-existing rules).
      lan_allow_any  = { seq = 1, interface = "lan", ip_protocol = "inet46", description = "Default allow LAN to any rule" }
      opt1_allow_any = { seq = 21, interface = "opt1", ip_protocol = "inet46", description = "Default allow OPT1 to any rule" }

      # Globe captive-portal failover: drops the gateway monitor's pings while globe-probe has the
      # monitor IP in the globe_captive table, so dpinger marks GLOBE down. See globe_probe.tofu.
      floating_globe_captive = { seq = 50, interface = "", direction = "out", action = "block", protocol = "ICMP", destination = opnsense_firewall_alias.globe_captive.name, description = "Fail GLOBE monitor while Globe is captive (globe-probe)" }

      # DEV: internet, dev and prod; no LAN, OPT1, MGMT or firewall management.
      dev_dns           = { seq = 100, interface = "opt2", protocol = "TCP/UDP", destination = "opt2ip", port = "53", description = "Allow DEV DNS to gateway" }
      dev_ntp           = { seq = 101, interface = "opt2", protocol = "UDP", destination = "opt2ip", port = "123", description = "Allow DEV NTP to gateway" }
      dev_block_self    = { seq = 110, interface = "opt2", action = "block", destination = "(self)", log = true, description = "Block DEV to firewall" }
      dev_allow_prod    = { seq = 111, interface = "opt2", destination = "opt3", description = "Allow DEV to PROD" }
      dev_block_private = { seq = 112, interface = "opt2", action = "block", destination = opnsense_firewall_alias.private_nets.name, log = true, description = "Block DEV to private networks" }
      dev_allow_any     = { seq = 113, interface = "opt2", ip_protocol = "inet46", description = "Allow DEV to internet" }

      # PROD: internet only, plus prod_exceptions.
      prod_dns           = { seq = 200, interface = "opt3", protocol = "TCP/UDP", destination = "opt3ip", port = "53", description = "Allow PROD DNS to gateway" }
      prod_ntp           = { seq = 201, interface = "opt3", protocol = "UDP", destination = "opt3ip", port = "123", description = "Allow PROD NTP to gateway" }
      prod_block_self    = { seq = 250, interface = "opt3", action = "block", destination = "(self)", log = true, description = "Block PROD to firewall" }
      prod_block_private = { seq = 251, interface = "opt3", action = "block", destination = opnsense_firewall_alias.private_nets.name, log = true, description = "Block PROD to private networks" }
      prod_allow_any     = { seq = 252, interface = "opt3", ip_protocol = "inet46", description = "Allow PROD to internet" }
    },
    {
      for i, name in sort(keys(local.prod_exceptions)) : "prod_exception_${name}" => merge(
        { seq = 210 + i, interface = "opt3", description = "PROD exception: ${name}" },
        local.prod_exceptions[name],
      )
    },
  )

  rules = { for k, v in local.rule_specs : k => merge(local.rule_defaults, v) }
}

# WAN and GLOBE (uplinks) and MGMT have no pass rules: OPNsense's default deny covers them.

resource "opnsense_firewall_alias" "private_nets" {
  name        = "private_nets"
  type        = "network"
  content     = local.networks.private
  description = "RFC1918: everything that is not the internet (managed by OpenTofu)"
}

resource "opnsense_firewall_filter" "rule" {
  for_each = local.rules

  description = each.value.description
  sequence    = each.value.seq

  interface = {
    interface = each.value.interface == "" ? [] : [each.value.interface]
  }

  filter = {
    action      = each.value.action
    direction   = each.value.direction
    ip_protocol = each.value.ip_protocol
    protocol    = each.value.protocol
    log         = each.value.log

    source = {
      net = each.value.source
    }

    destination = {
      net  = each.value.destination
      port = each.value.port
    }
  }

  source_routing = {
    gateway = each.value.gateway
  }
}
