variable "endpoint" {
  type = string
  description = "Endpoint of the proxmox node to be configured"
  default = "https://192.168.0.5:8006/"
}


variable "node_name" {
  type = string
  description = "Name of node to be configured"
  default = "pve"
}
