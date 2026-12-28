{
  imports = [ ./provider.nix ];

  secretspec.secrets."ntfy/in_pub_token" = {
    description = "ntfy write-only access token for in-* topics";
    providers = [ "sops-ntfy" ];
  };
}
