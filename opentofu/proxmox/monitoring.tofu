# Read-only API access for the Homepage dashboard (../../stacks/homepage), which shows
# each VM's status, CPU and memory. PVEAuditor can read everything and change nothing.
resource "proxmox_virtual_environment_user" "homepage" {
  user_id = "homepage@pve"
  comment = "Homepage dashboard, read-only (managed by OpenTofu)"

  acl {
    path      = "/"
    propagate = true
    role_id   = "PVEAuditor"
  }
}

# Without privilege separation the token has exactly the user's PVEAuditor rights.
resource "proxmox_virtual_environment_user_token" "homepage" {
  user_id               = proxmox_virtual_environment_user.homepage.user_id
  token_name            = "dashboard"
  comment               = "Homepage dashboard (managed by OpenTofu)"
  privileges_separation = false
}

locals {
  # `value` is "<user>!<token>=<secret>"; keep only the secret.
  homepage_token_parts = split("=", proxmox_virtual_environment_user_token.homepage.value)
}

# Contents of ../../secrets/homepage.env (encrypt it with ansible-vault):
#   tofu output -raw homepage_env > ../../secrets/homepage.env
output "homepage_env" {
  sensitive = true
  value     = <<-EOT
    HOMEPAGE_VAR_PVE_TOKEN_ID=${proxmox_virtual_environment_user.homepage.user_id}!${proxmox_virtual_environment_user_token.homepage.token_name}
    HOMEPAGE_VAR_PVE_TOKEN_SECRET=${element(local.homepage_token_parts, length(local.homepage_token_parts) - 1)}
  EOT
}
