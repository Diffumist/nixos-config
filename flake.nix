{
  description = "diffumist's NixOS configuration";
  nixConfig = {
    extra-substituters = [
      "https://attic.diffumist.me/diffumist"
      "https://cache.numtide.com?priority=50"
      "https://cache.lantian.pub/lantian"
      "https://noctalia.cachix.org"
      "https://nix-community.cachix.org"
    ];
    extra-trusted-public-keys = [
      "diffumist:rU8MVfJPcTuFqpL7Ezl4oVthnMEkH1VGG0ctfM68ue4="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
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
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    colmena = {
      url = "github:nix-community/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    niri-nix.url = "https://codeberg.org/BANanaD3V/niri-nix/archive/main.tar.gz";
    noctalia.url = "github:noctalia-dev/noctalia";
    luciole.url = "github:noctalia-dev/luciole";
    llm-agents.url = "github:numtide/llm-agents.nix";
    iets.url = "github:numtide/iets";
    jail-nix.url = "sourcehut:~alexdavid/jail.nix";
    nur-xddxdd.url = "github:xddxdd/nur-packages";
    bootvine.url = "https://codeberg.org/wvhulle/bootvine/archive/main.tar.gz";
    gaze.url = "github:GunduLabs/gaze";
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    direnv-instant = {
      url = "github:Mic92/direnv-instant";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    nix-dn42 = {
      url = "git+https://git.418.cat/DiftFork/nix-dn42.git?ref=sing-tun";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    autopeer = {
      url = "git+https://git.418.cat/DiftLab/e-peering.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    secretspec-nix = {
      url = "git+https://git.418.cat/DiftLab/secretspec-nix.git";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    dn42-registry = {
      url = "git+https://git.418.cat/DiftFork/registry.git";
      flake = false;
    };
    agent-skills.url = "git+https://git.418.cat/DiftLab/skills.git";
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
          colmena = pkgs.symlinkJoin {
            name = "colmena";
            paths = [ inputs.colmena.packages.${system}.colmena ];
            nativeBuildInputs = [ pkgs.makeBinaryWrapper ];
            postBuild = ''
              # iets's classic `nix eval --apply` does not register .drv files in the store.
              wrapProgram $out/bin/colmena --set IETS_NIX_FALLBACK always
            '';
          };
        in
        {
          pre-commit.settings = {
            hooks = {
              detect-private-keys.enable = true;
              nixfmt.enable = true;
            };
          };

          devShells.default =
            with pkgs;
            mkShell {
              shellHook = config.pre-commit.shellHook;
              nativeBuildInputs = [
                age
                sops
                nix-enkidu
                secretspec
                (opentofu.withPlugins (
                  ps: with ps; [
                    carlpett_sops
                    cloudflare_cloudflare
                    pocket-id_pocketid
                  ]
                ))
                (pkgs.callPackage "${inputs.secretspec-nix}/nix/secretspec-push.nix" { })
                colmena
              ]
              ++ config.pre-commit.settings.enabledPackages;
            };
          formatter = pkgs.nixfmt;
          legacyPackages = pkgs;
          packages = nixpkgs.lib.getAttrs localPackages.packageNames pkgs;
        };

      flake =
        let
          hostOutputs = import ./hosts { inherit inputs self; };
        in
        {
          overlays.default = import ./overlay;
          inherit (hostOutputs) colmena nixosConfigurations;
          colmenaHive = inputs.colmena.lib.makeHive hostOutputs.colmena;
          lib.ciHostNames = hostOutputs.ciHostNames;
        };
    };
}
