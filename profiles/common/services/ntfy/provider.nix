{
  secretspec = {
    enable = true;
    providers.sops-ntfy = "sops:../nixos-secrets/profiles/common/secrets/ntfy.yaml";
  };
}
