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
  default     = 2048
}

variable "cpu_cores" {
  type        = number
  description = "Number of CPU cores allocated"
  default     = 1
}

variable "cpu_limit" {
  type        = number
  description = "CPU limit (0-128). A value of X limits the CPU to (X/128)% usage. A value of 0 corresponds to no limit."
  default     = 0
}

variable "userdata_file_id" {
  type        = string
  description = "File ID of the cloud-init userdata file"
}

variable "vlan_id" {
  type        = number
  description = "VLAN ID"
  default     = 0
}

variable "disk_size" {
  type        = number
  description = "Storage size (in GB)"
  default     = 8
}

variable "datastore_id" {
  type        = string
  description = "Datastore ID for the disk"
  default     = "local-zfs"
}

variable "firewall" {
  type        = bool
  description = "Enable the Proxmox firewall on the NIC. VM rules only apply when this is true."
  default     = false
}
