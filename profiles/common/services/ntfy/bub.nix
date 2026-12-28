{
  imports = [ ./provider.nix ];

  secretspec.secrets."ntfy/bub_token" = {
    description = "ntfy read-only access token for bub (in-*)";
    providers = [ "sops-ntfy" ];
  };
}
