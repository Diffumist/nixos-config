{
  config,
  pkgs,
  ...
}:
let
  domain = "git.418.cat";
  runnerService = "forgejo-runner.service";
  runnerUid = 950;
  runnerHome = "/var/lib/forgejo-runner-rootless";
  runnerPodmanSocket = "/run/user/${toString runnerUid}/podman/podman.sock";
  # Jobs share the host store through the daemon instead of filling a store of their own:
  # the store is read-only to them, and the daemon treats them as an untrusted user.
  hostVolumes = [
    "/nix/store"
    "/nix/var/nix/daemon-socket"
  ];
  # Host binaries placed on the image's PATH; they run off the mounted store.
  hostTools = [
    "${config.nix.package}/bin/nix"
    "${pkgs.attic-client}/bin/attic"
    "${pkgs.jq}/bin/jq"
  ];
  runnerConfig = (pkgs.formats.yaml { }).generate "forgejo-runner.yaml" {
    log.level = "info";
    runner = {
      capacity = 1;
      labels = [
        "node:docker://docker.io/library/node:24-bookworm"
        "nix:docker://docker.io/library/node:24-bookworm"
      ];
      timeout = "3h";
      shutdown_timeout = "3h";
    };
    cache.enabled = false;
    container = {
      docker_host = "-";
      force_pull = true;
      privileged = false;
      valid_volumes = hostVolumes ++ hostTools;
      options = toString (
        [ "-e NIX_REMOTE=daemon" ]
        ++ map (path: "-v ${path}:${path}:ro") hostVolumes
        ++ map (tool: "-v ${tool}:/usr/local/bin/${baseNameOf tool}:ro") hostTools
      );
    };
    server.connections.forgejo = {
      url = "https://${domain}/";
      uuid = "83fb58aa-b5ba-406d-87ac-516d5b43374a";
      token_url = "file:$CREDENTIALS_DIRECTORY/forgejo-token";
    };
  };
in
{
  secretspec = {
    enable = true;
    providers.sops-forgejo-runner = "sops:../nixos-secrets/hosts/berohost-fra/services/forgejo-runner.yaml";
    secrets.forgejo_runner_token = {
      description = "Forgejo Actions runner token";
      providers = [ "sops-forgejo-runner" ];
      restartUnits = [ runnerService ];
    };
  };

  # Jobs are untrusted to the daemon, which ignores the substituters a flake asks for.
  nix.settings = {
    extra-substituters = [ "https://noctalia.cachix.org" ];
    extra-trusted-public-keys = [
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
    ];
  };

  # Dedicated unprivileged user for rootless Podman so forgejo-runner never touches host rootful podman.sock.
  users.groups.forgejo-runner.gid = runnerUid;
  users.users.forgejo-runner = {
    uid = runnerUid;
    isSystemUser = true;
    group = "forgejo-runner";
    home = runnerHome;
    createHome = true;
    linger = true;
    autoSubUidGidRange = true;
  };

  my.systemd.harden = [ "forgejo-runner" ];

  systemd.services.forgejo-runner = {
    description = "Forgejo Actions runner";
    wantedBy = [ "multi-user.target" ];
    wants = [
      "network-online.target"
      "linger-users.service"
      "user@${toString runnerUid}.service"
    ];
    after = [
      "network-online.target"
      "linger-users.service"
      "user@${toString runnerUid}.service"
    ];
    environment = {
      DOCKER_HOST = "unix://${runnerPodmanSocket}";
      HOME = runnerHome;
    };
    path = [ pkgs.coreutils ];
    serviceConfig = {
      User = "forgejo-runner";
      Group = "forgejo-runner";
      WorkingDirectory = runnerHome;
      ReadWritePaths = [ runnerHome ];
      # ProtectHome=true hides /run/user, which blocks access to the rootless Podman user socket.
      ProtectHome = false;
      InaccessiblePaths = [
        "/home"
        "/root"
      ];
      ExecStart = "${pkgs.forgejo-runner}/bin/forgejo-runner daemon --config ${runnerConfig}";
      LoadCredential = [ "forgejo-token:${config.secretspec.secrets.forgejo_runner_token.path}" ];
      Restart = "on-failure";
      RestartSec = "2s";
      UMask = "0077";
    };
  };

  # Rootless Podman egress runs via host-side pasta/slirp4netns under runnerUid,
  # hitting the host output hook instead of ranet's forward drop rules.
  # Match skuid positively via jump: negated `meta skuid != uid return` breaks
  # (and falls through) on socketless kernel packets such as ICMPv6 ND/MLD and TCP RST.
  networking.nftables.tables.forgejo-runner = {
    family = "inet";
    content = ''
      chain output {
        type filter hook output priority filter; policy accept;
        meta skuid ${toString runnerUid} jump runner_output
        # Builds a job asks the daemon for run under its auto-allocated uids (start-id + id-count).
        meta skuid 872415232-880803839 jump runner_output
      }
      chain runner_output {
        oifname "ranet-*" limit rate 5/minute burst 10 packets log prefix "ranet-tripwire kind=runner: "
        oifname "ranet-*" drop
        ip daddr { 10.203.0.0/24, 169.254.0.0/16 } limit rate 5/minute burst 10 packets log prefix "ranet-tripwire kind=runner: "
        ip daddr { 10.203.0.0/24, 169.254.0.0/16 } drop
        ip6 daddr { fd42:203::/64, fe80::/10 } limit rate 5/minute burst 10 packets log prefix "ranet-tripwire kind=runner: "
        ip6 daddr { fd42:203::/64, fe80::/10 } drop
      }
    '';
  };
}
