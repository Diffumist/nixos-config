ephemeral "sops_file" "secrets" {
  source_file = "${path.module}/../../nixos-secrets/profiles/common/secrets/infra.yaml"
}

ephemeral "sops_file" "pocketid" {
  source_file = "${path.module}/../../nixos-secrets/hosts/hostdzire-sfo/services/pocketid.yaml"
}

locals {
  secrets          = yamldecode(ephemeral.sops_file.secrets.raw)
  pocketid_secrets = yamldecode(ephemeral.sops_file.pocketid.raw)
}

provider "cloudflare" {
  api_token = local.secrets.cloudflare.api_token
}

provider "pocketid" {
  base_url  = "https://id.418.cat"
  api_token = local.pocketid_secrets.pocketid.static_api_key
}
