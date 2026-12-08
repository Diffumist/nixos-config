{
  secretspec,
  sops,
  writeShellApplication,
}:
writeShellApplication {
  name = "secretspec-push";
  runtimeInputs = [
    secretspec
    sops
  ];
  text = ''
    host="''${1:-$(hostname)}"
    if [ -z "''${SOPS_AGE_KEY:-}" ] && [ -z "''${SOPS_AGE_KEY_FILE:-}" ]; then
      export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
    fi
    manifest="./.secretspec.''${host}.$$.toml"
    trap 'rm -f "$manifest"' EXIT
    nix build ".#nixosConfigurations.''${host}.config.secretspec.manifestFile" -o "$manifest"
    if [ "$host" = "$(hostname)" ]; then
      secretspec export -f "$manifest" -P "$host" --format json | sudo secretspec-nix-seal
    else
      secretspec export -f "$manifest" -P "$host" --format json | ssh "$host" secretspec-nix-seal
    fi
  '';
}
