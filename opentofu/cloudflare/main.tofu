terraform {
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.26.0"
    }
  }

  backend "s3" {
    bucket   = "homelab-infra"
    key      = "tf-state/cloudflare.tfstate"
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

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}
