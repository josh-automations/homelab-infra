# Who may enroll a WARP device (One-time PIN to an allowed email).
resource "cloudflare_zero_trust_access_policy" "device_enrollment" {
  account_id = var.account_id
  name       = "Device enrollment"
  decision   = "allow"
  include    = [for email in var.allowed_emails : { email = { email = email } }]
}

resource "cloudflare_zero_trust_access_application" "warp_enrollment" {
  account_id = var.account_id
  name       = "Warp Login App"
  type       = "warp"
  policies = [{
    id         = cloudflare_zero_trust_access_policy.device_enrollment.id
    precedence = 1
  }]
}

# Away from home: only private_routes go through WARP; everything else stays local.
resource "cloudflare_zero_trust_device_default_profile" "this" {
  account_id = var.account_id
  include    = [for description, route in var.private_routes : { address = route.cidr, description = description }]
}

resource "cloudflare_zero_trust_device_default_profile_local_domain_fallback" "this" {
  account_id = var.account_id
  domains = [{
    suffix      = var.internal_domain
    description = "Homelab internal services"
    dns_server  = var.internal_dns_servers
  }]
}

# At home: the LAN beacon is reachable, so WARP routes nothing and the LAN is used
# directly. Internal services keep working during an internet outage.
resource "cloudflare_zero_trust_device_managed_networks" "home" {
  count = var.home_network == null ? 0 : 1

  account_id = var.account_id
  name       = "home"
  type       = "tls"
  config     = var.home_network
}

resource "cloudflare_zero_trust_device_custom_profile" "home" {
  count = var.home_network == null ? 0 : 1

  account_id  = var.account_id
  name        = "Home LAN"
  description = "Posture-only while on the home LAN"
  match       = "network == \"${cloudflare_zero_trust_device_managed_networks.home[0].name}\""
  precedence  = 100
  service_mode_v2 = {
    mode = "posture_only"
  }
}

resource "cloudflare_zero_trust_list" "device_serials" {
  count = length(var.device_serials) > 0 ? 1 : 0

  account_id = var.account_id
  name       = "Allowed device serials"
  type       = "SERIAL"
  items      = [for serial in var.device_serials : { value = serial }]
}

# Only runs on desktop platforms, but Gateway still blocks Android devices whose
# serial isn't listed (see gateway.tofu), so list phones too.
resource "cloudflare_zero_trust_device_posture_rule" "serial" {
  count = length(var.device_serials) > 0 ? 1 : 0

  account_id = var.account_id
  name       = "Allowed device serial"
  type       = "serial_number"
  schedule   = "5m"
  input = {
    id = cloudflare_zero_trust_list.device_serials[0].id
  }
  match = [for platform in ["mac", "windows", "linux"] : { platform = platform }]
}
