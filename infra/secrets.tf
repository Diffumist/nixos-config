ephemeral "sops_file" "secrets" {
  source_file = "${path.module}/../../nixos-secrets/profiles/common/secrets/infra.yaml"
}

locals {
  secrets = yamldecode(ephemeral.sops_file.secrets.raw)
}

provider "cloudflare" {
  api_token = local.secrets.cloudflare.api_token
}
