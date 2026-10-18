variable "node_name" {
  type        = string
  description = "Name of node to be configured"
  default     = "pve"
}

variable "name" {
  type        = string
  description = "VM name"
}

variable "vm_id" {
  type        = number
  description = "VM ID (100-1000000)"
}

variable "startup_order" {
  type        = number
  description = "Startup order (0-3), 3 being the last to startup and first to shutdown"
  default     = 3
}

variable "memory" {
  type        = number
  description = "Memory allocated (in MB)"
  default     = 512
}

variable "cpu_cores" {
  type        = number
  description = "Number of CPU cores allocated"
  default     = 1
}

variable "vlan_id" {
  type        = number
  description = "VLAN ID"
  default     = 1
}

variable "disk_size" {
  type        = number
  description = "Storage size (in GB)"
  default     = 4
}

variable "ssh_pubkey" {
  type        = string
  description = "SSH public key"
}

variable "volume_mounts" {
  type = list(object({
    volume = optional(string, "local-zfs")
    path   = string
    size   = optional(string)
  }))

  description = "New volumes to create and mount"
  default     = []
}
