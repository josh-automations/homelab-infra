variable "pbkdf2_passphrase" {
  type        = string
  description = "Passphrase to be used for encrypting the state file. At least 16 characters."
  sensitive   = true
}
