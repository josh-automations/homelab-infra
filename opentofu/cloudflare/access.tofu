# Cloudflare Access in front of public hostnames that must not be open to
# the internet (admin GUIs). Login is One-time PIN to an allowed email.
locals {
  access_emails = {
    for hostname, app in var.access_apps :
    hostname => coalesce(app.emails, var.allowed_emails)
  }
}

resource "cloudflare_zero_trust_access_policy" "app" {
  for_each = var.access_apps

  account_id = var.account_id
  name       = "Allow ${each.key}"
  decision   = "allow"
  include    = [for email in local.access_emails[each.key] : { email = { email = email } }]
}

resource "cloudflare_zero_trust_access_application" "app" {
  for_each = var.access_apps

  account_id       = var.account_id
  name             = each.key
  type             = "self_hosted"
  domain           = each.key
  session_duration = each.value.session_duration
  policies = [{
    id         = cloudflare_zero_trust_access_policy.app[each.key].id
    precedence = 1
  }]
}
