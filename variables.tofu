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

variable "pbkdf2_passphrase" {
	type = string
	description = "Passphrase to be used for encrypting the state file. At least 16 characters."
	sensitive = true
}

variable "api_token" {
	type = string
	description = "API Token for endpoint access. In the format of `user@pve!xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`"
	sensitive = true
}
