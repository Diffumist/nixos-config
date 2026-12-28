{
  inputs,
  self,
  ...
}:
let
  lib = inputs.nixpkgs.lib;
  helpers = import "${self}/fn/helpers" { inherit lib; };

  hasRole = role: host: lib.elem role host.roles;

  overlaysFor =
    host:
    lib.optional (hasRole "server" host || hasRole "desktop" host) (
      final: _prev: {
        # Preserve upstream dependency pins so the binary cache matches.
        llm-agents = inputs.llm-agents.packages.${final.stdenv.hostPlatform.system};
      }
    )
    ++ lib.optionals (hasRole "desktop" host) [
      inputs.nur-xddxdd.overlays.inSubTree-pinnedNixpkgs
      inputs.nix-cachyos-kernel.overlays.pinned
      # inputs.nix-vscode-extensions.overlays.default
    ]
    ++ lib.optional (hasRole "dn42" host) inputs.nix-dn42.overlays.default
    ++ [ self.overlays.default ];

  insecurePackagesFor =
    host:
    lib.optionals (hasRole "desktop" host) [
      "electron-40.10.5"
    ];

  mkPkgs =
    host:
    import inputs.nixpkgs {
      inherit (host) system;
      overlays = overlaysFor host;
      config.allowUnfree = true;
      config.permittedInsecurePackages = insecurePackagesFor host;
    };

  defaultSystem = "x86_64-linux";
  defaultExternalModules = [
    inputs.disko.nixosModules.disko
    inputs.preservation.nixosModules.preservation
    inputs.autopeer.nixosModules.default
    inputs.nix-dn42.nixosModules.default
    inputs.secretspec-nix.nixosModules.default
  ];

  allowedHostFields = [
    "buildOnTarget"
    "ciBuild"
    "deploy"
    "externalModules"
    "modules"
    "path"
    "roles"
    "system"
    "tags"
    "targetHost"
    "targetPort"
    "targetUser"
  ];
  allowedRoles = [
    "container"
    "desktop"
    "dn42"
    "server"
  ];
  allowedTags = [
    "asia"
    "eu"
    "google"
    "us"
    "tunnel"
    "web"
  ];
  allowedSystems = [
    "aarch64-linux"
    "x86_64-linux"
  ];
  inventory = import ./inventory.nix { inherit inputs; };

  normalizeHost =
    name: host:
    let
      unknownFields = lib.subtractLists allowedHostFields (lib.attrNames host);
      roles = host.roles or [ ];
      tags = host.tags or [ ];
      system = host.system or defaultSystem;
      path = host.path or (./. + "/${name}");
      deploy = host.deploy or true;
      ciBuild = host.ciBuild or deploy;
      buildOnTarget = host.buildOnTarget or false;
      externalModules = host.externalModules or defaultExternalModules;
      modules = host.modules or [ ];
      targetHost = host.targetHost or name;
      targetUser = host.targetUser or "root";
      requiresServer = lib.any (role: lib.elem role roles) [
        "container"
        "dn42"
      ];
    in
    assert lib.assertMsg (unknownFields == [ ]) (
      "host ${name} has unknown fields: ${lib.concatStringsSep ", " unknownFields}"
    );
    assert lib.assertMsg (builtins.isList roles) "host ${name} roles must be a list";
    assert lib.assertMsg (builtins.isList tags) "host ${name} tags must be a list";
    assert lib.assertMsg (lib.all builtins.isString roles) "host ${name} roles must contain strings";
    assert lib.assertMsg (lib.all builtins.isString tags) "host ${name} tags must contain strings";
    assert lib.assertMsg (lib.unique roles == roles) "host ${name} has duplicate roles";
    assert lib.assertMsg (lib.unique tags == tags) "host ${name} has duplicate tags";
    assert lib.assertMsg (lib.subtractLists allowedRoles roles == [ ]) (
      "host ${name} has unknown roles: ${lib.concatStringsSep ", " (lib.subtractLists allowedRoles roles)}"
    );
    assert lib.assertMsg (lib.subtractLists allowedTags tags == [ ]) (
      "host ${name} has unknown tags: ${lib.concatStringsSep ", " (lib.subtractLists allowedTags tags)}"
    );
    assert lib.assertMsg (lib.elem system allowedSystems)
      "host ${name} has unsupported system ${system}";
    assert lib.assertMsg (builtins.isPath path) "host ${name} path must be a Nix path";
    assert lib.assertMsg (builtins.pathExists path)
      "host ${name} path does not exist: ${toString path}";
    assert lib.assertMsg (builtins.isBool deploy) "host ${name} deploy must be a boolean";
    assert lib.assertMsg (builtins.isBool ciBuild) "host ${name} ciBuild must be a boolean";
    assert lib.assertMsg (builtins.isBool buildOnTarget) "host ${name} buildOnTarget must be a boolean";
    assert lib.assertMsg (builtins.isList externalModules)
      "host ${name} externalModules must be a list";
    assert lib.assertMsg (builtins.isList modules) "host ${name} modules must be a list";
    assert lib.assertMsg (builtins.isString targetHost) "host ${name} targetHost must be a string";
    assert lib.assertMsg (builtins.isString targetUser) "host ${name} targetUser must be a string";
    assert lib.assertMsg (!deploy || lib.elem "server" roles) (
      "deployable host ${name} must have the server role"
    );
    assert lib.assertMsg (!requiresServer || lib.elem "server" roles) (
      "host ${name} roles container and dn42 require the server role"
    );
    host
    // {
      inherit
        buildOnTarget
        ciBuild
        deploy
        externalModules
        modules
        path
        roles
        system
        tags
        targetHost
        targetUser
        ;
    };

  hosts = lib.mapAttrs normalizeHost inventory;
  roleProfiles = {
    container = "${self}/profiles/roles/container.nix";
    dn42 = "${self}/profiles/roles/dn42.nix";
    server = "${self}/profiles/base/server.nix";
  };

  mkHostModules =
    host:
    [
      "${self}/modules/system/hostname.nix"
      "${self}/modules/system/used-ports.nix"
      {
        system.stateVersion = "26.05";
      }
    ]
    ++ lib.optional (lib.elem inputs.secretspec-nix.nixosModules.default host.externalModules) {
      secretspec = {
        project = lib.mkDefault "hosts";
        ingestFile = lib.mkDefault "/persist/var/lib/secretspec-nix/bootstrap-ingest.json";
        providers = {
          sops-host = lib.mkDefault "sops:../nixos-secrets/{project}/{profile}/secrets.yaml";
          sops-common = lib.mkDefault "sops:../nixos-secrets/profiles/common/secrets/server.yaml";
        };
      };
    }
    ++ lib.optional (lib.elem "server" host.roles) "${self}/modules/default.nix"
    ++ lib.concatMap (
      role: lib.optional (builtins.hasAttr role roleProfiles) roleProfiles.${role}
    ) host.roles
    ++ [ host.path ]
    ++ host.externalModules
    ++ host.modules;

  specialArgsFor = name: host: {
    inherit helpers inputs self;
    hostName = name;
    hostPath = host.path;
  };

  mkHost =
    name: host:
    lib.nixosSystem {
      pkgs = mkPkgs host;
      inherit (host) system;
      modules = mkHostModules host;
      specialArgs = specialArgsFor name host;
    };

  ciHosts = lib.filterAttrs (_: host: host.ciBuild) hosts;
in
{
  inherit hosts;
  ciHostNames = lib.attrNames ciHosts;
  colmena = import ./colmena.nix {
    inherit
      inputs
      self
      hosts
      defaultSystem
      mkPkgs
      mkHostModules
      specialArgsFor
      ;
  };
  nixosConfigurations = lib.mapAttrs mkHost hosts;
}
