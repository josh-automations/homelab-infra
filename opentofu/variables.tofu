variable "endpoint" {
  type        = string
  description = "Endpoint of the proxmox node to be configured"
  default     = "https://192.168.0.5:8006/"
}

variable "node_name" {
  type        = string
  description = "Name of node to be configured"
  default     = "pve"
}

variable "pbkdf2_passphrase" {
  type        = string
  description = "Passphrase to be used for encrypting the state file. At least 16 characters."
  sensitive   = true
}

variable "api_token" {
  type        = string
  description = "API Token for endpoint access. In the format of `user@realm!tokenname=secret`"
  sensitive   = true
}

variable "dev_vlan" {
  type        = number
  description = "Dev environment VLAN tag"
  default     = 10
}

variable "prod_vlan" {
  type        = number
  description = "Prod environment VLAN tag"
  default     = 20
}

variable "mgmt_vlan" {
  type        = number
  description = "Management environment VLAN tag"
  default     = 30
}

variable "dev_pubkey" {
  type        = string
  description = "SSH Public Key to be used for accessing dev instances"
}

variable "pve_ssh_key_path" {
  type        = string
  description = "Path to SSH private key for pve"
}
