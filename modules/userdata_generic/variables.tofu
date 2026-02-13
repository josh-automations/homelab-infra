variable "ssh_pubkey" {
  type        = string
  description = "SSH public key"
}

variable "node_name" {
  type        = string
  description = "Name of node to be configured"
  default     = "pve"
}
