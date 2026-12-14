# Globe captive-portal failover. When the Globe prepaid load runs out, Globe still answers ICMP
# and redirects HTTP to a top-up page, so dpinger's ICMP check alone never fails the gateway.
# globe-probe (../../ansible/install_globe_probe.yaml) runs on the firewall and fetches
# https://<probe IP>/cdn-cgi/trace through Globe. After repeated failures it puts the GLOBE
# monitor IP into the globe_captive table, and the floating rule in firewall.tofu then drops
# dpinger's pings. Recovery reverses this.

locals {
  # Must match globe_probe_ip in ../../ansible/install_globe_probe.yaml.
  globe_probe_ip = "1.0.0.1"
}

# Pins the probe to the Globe uplink whatever the gateway group is doing.
resource "opnsense_route" "globe_probe" {
  network     = "${local.globe_probe_ip}/32"
  gateway     = "GLOBE_WAN"
  description = "globe-probe target via Globe (managed by OpenTofu)"
}

# External alias: OPNsense never touches its contents; globe-probe edits it with pfctl.
resource "opnsense_firewall_alias" "globe_captive" {
  name        = "globe_captive"
  type        = "external"
  description = "GLOBE monitor IP while Globe is captive, filled by globe-probe (managed by OpenTofu)"
}
