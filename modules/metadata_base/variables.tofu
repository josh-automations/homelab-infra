variable "node_name" {
  type        = string
  description = "Name of node to be configured"
  default     = "pve"
}

variable "hostname" {
  type        = string
  description = "Hostname of the VM"
}
