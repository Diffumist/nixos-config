{
  description = "diffumist's NixOS configuration";
  nixConfig = {
    extra-substituters = [
      "https://attic.diffumist.me/nixos-config"
      "https://cache.numtide.com"
      "https://cache.lantian.pub/lantian"
      "https://umbriel.cachix.org"
      "https://noctalia.cachix.org"
    ];
    extra-trusted-public-keys = [
      "nixos-config:rU8MVfJPcTuFqpL7Ezl4oVthnMEkH1VGG0ctfM68ue4="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
      "umbriel.cachix.org-1:JfNq/2yg2S6D6z4Z2dVSZrZlDPQTKtexB6GAVLD98nw="
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
    ];
  };
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";
    preservation.url = "github:nix-community/preservation/main";
    git-hooks-nix = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    colmena = {
      url = "github:nix-community/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    umbriel.url = "github:noctalia-dev/umbriel";
    noctalia.url = "github:noctalia-dev/noctalia";
    luciole.url = "github:noctalia-dev/luciole";
    llm-agents.url = "github:numtide/llm-agents.nix";
    iets.url = "github:numtide/iets";
    jail-nix.url = "sourcehut:~alexdavid/jail.nix";
    nur-xddxdd.url = "github:xddxdd/nur-packages";
    nix-alien.url = "github:thiagokokada/nix-alien";
    rimsort.url = "github:RimSort/RimSort";
    bootvine.url = "git+https://codeberg.org/wvhulle/bootvine";
    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    gaze = {
      url = "github:GunduLabs/gaze";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-dn42 = {
      url = "git+https://git.418.cat/DiftFork/nix-dn42.git?ref=sing-tun";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    autopeer = {
      url = "git+https://git.418.cat/DiftLab/e-peering.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    secretspec-nix = {
      url = "git+https://git.418.cat/DiftLab/secretspec-nix.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dn42-registry = {
      url = "git+https://git.418.cat/DiftFork/registry.git";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      nixpkgs,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ inputs.git-hooks-nix.flakeModule ];

      systems = [
        "x86_64-linux"
      ];

      perSystem =
        { config, system, ... }:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
            overlays = [ self.overlays.default ];
          };
          localPackages = import ./pkgs { lib = nixpkgs.lib; };
          localPackageSet = nixpkgs.lib.genAttrs localPackages.packageNames (name: pkgs.${name});
          availableLocalPackages = nixpkgs.lib.filterAttrs (
            _: package: nixpkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform package
          ) localPackageSet;
          updatePackage =
            package:
            let
              useUpdateScript = localPackageSet.${package}.nixUpdateUseUpdateScript or false;
              updateScriptFlag = nixpkgs.lib.optionalString useUpdateScript "--use-update-script";
            in
            ''
              echo "==> ${package}"
              nix-update --flake ${updateScriptFlag} "$@" ${nixpkgs.lib.escapeShellArg package}
            '';
          updatePackageHashes = pkgs.writeShellApplication {
            name = "nix-update-hashes";
            runtimeInputs = [ pkgs.nix-update ];
            text = nixpkgs.lib.concatMapStrings updatePackage localPackages.updateablePackageNames;
          };
          secretspecPush = pkgs.writeShellApplication {
            name = "secretspec-push";
            runtimeInputs = [
              pkgs.secretspec
              pkgs.sops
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
          };
        in
        {
          pre-commit.settings = {
            hooks = {
              detect-private-keys.enable = true;
              keep-sorted.enable = true;
              nixfmt.enable = true;
              pre-commit-hook-ensure-sops = {
                enable = true;
                files = "^(hosts/[^/]+/.*|profiles/common/secrets/.*)\.(json|ya?ml|keytab)$";
                excludes = [ "^hosts/hostdzire-sfo/services/dashboards/[^/]+\\.json$" ];
              };
            };
          };

          devShells.default =
            with pkgs;
            mkShell {
              shellHook = config.pre-commit.shellHook;
              nativeBuildInputs = [
                age
                sops
                ninja
                nix-update
                secretspec
                bashInteractive
                updatePackageHashes
                secretspecPush
                inputs.colmena.packages.${system}.colmena
              ]
              ++ config.pre-commit.settings.enabledPackages;
            };
          formatter = pkgs.nixfmt;
          legacyPackages = pkgs;
          packages =
            availableLocalPackages
            // nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
              bootstrap-image = self.nixosConfigurations.bootstrap.config.system.build.diskoImages;
            };
        };

      flake =
        let
          hostOutputs = import ./hosts { inherit inputs self; };
        in
        {
          overlays.default = import ./overlay inputs;
          inherit (hostOutputs) colmena nixosConfigurations;
          colmenaHive = inputs.colmena.lib.makeHive hostOutputs.colmena;
          lib.ciHostNames = hostOutputs.ciHostNames;
        };
    };
}
