locals {
  # Cloudflare stores single hosts without "/32"; match that to avoid perpetual diffs.
  gateway_ips = { for name, route in var.private_routes : name => trimsuffix(route.cidr, "/32") }

  private_route_traffic = "net.dst.ip in {${join(" ", values(local.gateway_ips))}}"
  allowed_port_traffic = join(" or ", [
    for name, route in var.private_routes :
    "(net.dst.ip in {${local.gateway_ips[name]}} and net.dst.port in {${join(" ", route.ports)}})"
  ])
}

# 1. A device whose serial is not on the list is blocked outright, phones included.
resource "cloudflare_zero_trust_gateway_policy" "block_unknown_serial" {
  count = length(var.device_serials) > 0 ? 1 : 0

  account_id     = var.account_id
  name           = "Homelab: block unknown laptops"
  action         = "block"
  enabled        = true
  precedence     = 1000
  filters        = ["l4"]
  traffic        = local.private_route_traffic
  device_posture = "any(device_posture.checks.failed[*] in {\"${cloudflare_zero_trust_device_posture_rule.serial[0].id}\"})"
}

# 2. Enrolled devices belonging to an allowed email may reach the listed ports.
resource "cloudflare_zero_trust_gateway_policy" "allow_owner" {
  account_id = var.account_id
  name       = "Homelab: allow owner devices"
  action     = "allow"
  enabled    = true
  precedence = 2000
  filters    = ["l4"]
  traffic    = local.allowed_port_traffic
  identity   = "identity.email in {${join(" ", [for email in var.allowed_emails : "\"${email}\""])}}"
}

# 3. Everything else aimed at the private routes is blocked, including other
#    ports on the same hosts (e.g. the LAN-only WARP beacon on 3333).
resource "cloudflare_zero_trust_gateway_policy" "block_rest" {
  account_id = var.account_id
  name       = "Homelab: block everyone else"
  action     = "block"
  enabled    = true
  precedence = 3000
  filters    = ["l4"]
  traffic    = local.private_route_traffic
}
