{
  inputs,
  self,
  hosts,
  defaultSystem,
  mkPkgs,
  mkHostModules,
  specialArgsFor,
}:
let
  lib = inputs.nixpkgs.lib;
  deployHosts = lib.filterAttrs (_: host: host.deploy) hosts;
  tagsOf = host: lib.unique (host.tags ++ lib.optional (lib.elem "dn42" host.roles) "dn42");

  mkColmenaNode = name: host: {
    imports = mkHostModules host ++ [
      (
        { config, ... }:
        lib.mkIf (config.secretspec.enable or false && config.secretspec.secrets != { }) {
          my.systemd.harden = lib.optional (lib.elem "server" host.roles) "secretspec.json-key";
          secretspec.ingestFile = "/run/keys/secretspec.json";
          deployment.keys."secretspec.json" = {
            uploadAt = "pre-activation";
            permissions = "0400";
            keyCommand = [
              "sh"
              "-eu"
              "-c"
              ''
                if [ -z "''${SOPS_AGE_KEY:-}" ] && [ -z "''${SOPS_AGE_KEY_FILE:-}" ]; then
                  export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
                fi
                manifest="./.secretspec.${name}.$$.toml"
                trap 'rm -f "$manifest"' EXIT
                nix build ".#nixosConfigurations.${name}.config.secretspec.manifestFile" -o "$manifest" >/dev/null
                secretspec export -f "$manifest" -P "${name}" --format json
              ''
            ];
          };
        }
      )
    ];
    deployment = {
      inherit (host) buildOnTarget targetHost targetUser;
      tags = tagsOf host;
    }
    // lib.optionalAttrs (host ? targetPort) {
      inherit (host) targetPort;
    };
  };
in
{
  meta = {
    name = "nixos-config";
    nixpkgs = mkPkgs {
      system = defaultSystem;
      roles = [ ];
    };
    nodeNixpkgs = lib.mapAttrs (_: mkPkgs) deployHosts;
    specialArgs = {
      inherit inputs self;
    };
    nodeSpecialArgs = lib.mapAttrs specialArgsFor deployHosts;
  };
}
// lib.mapAttrs mkColmenaNode deployHosts
