variable "pbkdf2_passphrase" {
  type        = string
  description = "Passphrase to be used for encrypting the state file. At least 16 characters."
  sensitive   = true
}

variable "cloudflare_api_token" {
  type        = string
  description = "Cloudflare API token. Needs Account: Cloudflare Tunnel Edit, Zero Trust Edit, Access: Apps and Policies Edit; Zone: DNS Edit."
  sensitive   = true
}

variable "account_id" {
  type        = string
  description = "Cloudflare account ID"
}

variable "zone_id" {
  type        = string
  description = "Cloudflare zone ID of the public domain"
}

variable "tunnel_name" {
  type        = string
  description = "Name of the cloudflared tunnel"
  default     = "homelab"
}

variable "public_ingress" {
  type = map(object({
    service       = string
    no_tls_verify = optional(bool)
  }))
  description = "Public hostnames served by the tunnel, keyed by FQDN. Example: { \"app.example.com\" = { service = \"http://app:8080\" } }"
  default     = {}
}

variable "private_routes" {
  type = map(object({
    cidr  = string
    ports = list(number)
  }))
  description = "Hosts reachable through WARP, keyed by a short description. Only the listed ports are allowed; everything else on the host is blocked. Keep these to single hosts (NPM, internal DNS); never whole VLANs."
}

variable "internal_domain" {
  type        = string
  description = "Internal DNS suffix resolved by the LAN DNS server via Local Domain Fallback"
  default     = "internal.joshquinto.com"
}

variable "internal_dns_servers" {
  type        = list(string)
  description = "LAN DNS server IPs that resolve internal_domain. Each must also be covered by private_routes."
}

variable "allowed_emails" {
  type        = list(string)
  description = "Emails allowed to enroll WARP devices and reach private_routes"
}

variable "device_serials" {
  type        = list(string)
  description = "Serial numbers of devices allowed to reach private_routes. Empty disables the serial check. Phones count too: Android reports a serial and is blocked unless listed."
  default     = []
}

variable "home_network" {
  type = object({
    tls_sockaddr = string
    sha256       = string
  })
  description = "LAN-only HTTPS beacon (host:port and SHA-256 of its certificate). When reachable, WARP switches to posture-only mode and traffic goes straight over the LAN. Null disables it."
  default     = null
}

variable "access_apps" {
  type = map(object({
    emails           = optional(list(string))
    session_duration = optional(string, "24h")
  }))
  description = "Public hostnames (keys of public_ingress) gated by Cloudflare Access, keyed by FQDN. emails defaults to allowed_emails."
  default     = {}

  validation {
    condition     = alltrue([for hostname in keys(var.access_apps) : contains(keys(var.public_ingress), hostname)])
    error_message = "Every access_apps key must also be a public_ingress hostname."
  }
}
