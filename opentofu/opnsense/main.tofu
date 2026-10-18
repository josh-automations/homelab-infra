terraform {
  required_providers {
    opnsense = {
      source  = "browningluke/opnsense"
      version = "0.26.0"
    }
  }

  backend "s3" {
    bucket   = "homelab-infra"
    key      = "tf-state/opnsense.tfstate"
    region   = "us-east-005"
    endpoint = "https://s3.us-east-005.backblazeb2.com"

    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
    encrypt                     = true
  }

  encryption {
    key_provider "pbkdf2" "_keyprovider" {
      passphrase = var.pbkdf2_passphrase
    }

    method "aes_gcm" "_method" {
      keys = key_provider.pbkdf2._keyprovider
    }

    state {
      method   = method.aes_gcm._method
      enforced = true
    }
  }
}

# uri, api_key and api_secret come from OPNSENSE_URI, OPNSENSE_API_KEY and OPNSENSE_API_SECRET.
provider "opnsense" {}
