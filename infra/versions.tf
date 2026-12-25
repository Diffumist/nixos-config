terraform {
  required_version = ">= 1.11.0"

  backend "s3" {
    bucket              = "nixos-config-tfstate"
    key                 = "infra/terraform.tfstate"
    endpoints           = { s3 = "https://s3.418.cat" }
    region              = "garage"
    profile             = "garage"
    shared_config_files = ["./aws.config"]
    use_path_style      = true
    use_lockfile        = true

    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
  }

  required_providers {
    cloudflare = {
      source = "cloudflare/cloudflare"
    }
    pocketid = {
      source = "pocket-id/pocketid"
    }
    sops = {
      source = "carlpett/sops"
    }
  }

  encryption {
    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state_v2
    }
    state {
      method   = method.aes_gcm.state
      enforced = true
    }
    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}
