{
  description = "diffumist's NixOS configuration";
  nixConfig = {
    extra-substituters = [
      "https://attic.diffumist.me/nixos-config"
      "https://cache.numtide.com?priority=50"
      "https://cache.lantian.pub/lantian"
      "https://noctalia.cachix.org"
    ];
    extra-trusted-public-keys = [
      "nixos-config:rU8MVfJPcTuFqpL7Ezl4oVthnMEkH1VGG0ctfM68ue4="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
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
    niri-nix.url = "git+https://codeberg.org/BANanaD3V/niri-nix";
    noctalia.url = "github:noctalia-dev/noctalia";
    luciole.url = "github:noctalia-dev/luciole";
    llm-agents.url = "github:numtide/llm-agents.nix";
    iets.url = "github:numtide/iets";
    jail-nix.url = "sourcehut:~alexdavid/jail.nix";
    nur-xddxdd.url = "github:xddxdd/nur-packages";
    nix-alien.url = "github:thiagokokada/nix-alien";
    rimsort.url = "github:RimSort/RimSort";
    bootvine.url = "git+https://codeberg.org/wvhulle/bootvine";
    # nix-vscode-extensions = {
    #   url = "github:nix-community/nix-vscode-extensions";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };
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
              # Why: a broken update must not stop the other packages or stay in the tree;
              # local edits are only kept out of the rollback, never discarded.
              dirty="$(git status --porcelain -- pkgs/${package})"
              if ! nix-update --flake ${updateScriptFlag} "$@" ${nixpkgs.lib.escapeShellArg package} \
                || ! nix eval --raw .#${package}.drvPath > /dev/null; then
                failed+=(${package})
                [[ -n "$dirty" ]] || git checkout -- pkgs/${package}
              fi
            '';
          updatePackageHashes = pkgs.writeShellApplication {
            name = "nix-update-hashes";
            runtimeInputs = [ pkgs.nix-update ];
            text = ''
              failed=()
              ${nixpkgs.lib.concatMapStrings updatePackage localPackages.updateablePackageNames}
              if [[ ''${#failed[@]} -gt 0 ]]; then
                echo "Failed to update: ''${failed[*]}" >&2
                exit 1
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
                inputs.secretspec-nix.packages.${system}.secretspec-push
                inputs.colmena.packages.${system}.colmena
              ]
              ++ config.pre-commit.settings.enabledPackages;
            };
          formatter = pkgs.nixfmt;
          legacyPackages = pkgs;
          packages = availableLocalPackages;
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
