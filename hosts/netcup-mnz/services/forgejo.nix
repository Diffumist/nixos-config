{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  domain = "git.418.cat";
  port = 3000;
  runnerService = "forgejo-runner.service";
  runnerUid = 950;
  runnerHome = "/var/lib/forgejo-runner-rootless";
  runnerPodmanSocket = "/run/user/${toString runnerUid}/podman/podman.sock";
  runnerConfig = (pkgs.formats.yaml { }).generate "forgejo-runner.yaml" {
    log.level = "info";
    runner = {
      capacity = 1;
      labels = [
        "node:docker://docker.io/library/node:24-bookworm"
        "nix:docker://docker.io/nixos/nix:2.34.8"
      ];
      timeout = "3h";
      shutdown_timeout = "3h";
    };
    cache.enabled = false;
    container = {
      docker_host = "-";
      # Job containers reach this host's HTTPS listener via Podman's host gateway.
      options = "--add-host=${domain}:host-gateway --add-host=attic.diffumist.me:host-gateway";
      force_pull = true;
      privileged = false;
      valid_volumes = [ ];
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
    providers.sops-forgejo = "sops:../nixos-secrets/hosts/netcup-mnz/services/forgejo.yaml";
    secrets.forgejo_runner_token = {
      description = "Forgejo Actions runner token";
      providers = [ "sops-forgejo" ];
      restartUnits = [ runnerService ];
    };
  };

  my.services.postgresql.enable = true;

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

  services.forgejo = {
    enable = true;
    database = {
      type = "postgres";
      createDatabase = true;
    };
    lfs.enable = true;
    settings = {
      server = {
        DOMAIN = domain;
        ROOT_URL = "https://${domain}/";
        HTTP_ADDR = "127.0.0.1";
        HTTP_PORT = port;
        PROTOCOL = "http";
        SSH_DOMAIN = domain;
        SSH_PORT = 22;
      };
      service.DISABLE_REGISTRATION = true;
      session.COOKIE_SECURE = true;
    };
  };

  environment.systemPackages = [ config.services.forgejo.package ];

  my.systemd.harden = [
    "forgejo"
    "forgejo-runner"
  ];

  systemd.services.forgejo-runner = {
    description = "Forgejo Actions runner";
    wantedBy = [ "multi-user.target" ];
    wants = [
      "network-online.target"
      "linger-users.service"
      "user@${toString runnerUid}.service"
      # Declare fails with 502 while Forgejo is still starting.
      "forgejo.service"
    ];
    after = [
      "network-online.target"
      "linger-users.service"
      "user@${toString runnerUid}.service"
      "forgejo.service"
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

  my.services.go-away = {
    backends.${domain}.target = "http://127.0.0.1:${toString port}";
    extraChallenges.forgejo-cookie-check = {
      runtime = "http";
      parameters = {
        http-url = "http://127.0.0.1:${toString port}/user/stopwatches";
        http-method = "GET";
        http-cookie = "i_like_gitea";
        http-code = 200;
        verify-probability = 0.1;
      };
    };
    extraConditions.is-forgejo-heavy = [
      ''host == "${domain}" && path.startsWith("/explore/")''
      ''host == "${domain}" && path.matches("^/[^/]+/[^/]+/(src/commit|compare|commits/commit|blame|search|find|activity|graph)(/|$)")''
      ''host == "${domain}" && "q" in query && query.q != ""''
    ];
    extraRules = [
      {
        name = "forgejo-heavy-operations";
        conditions = [ "($is-forgejo-heavy)" ];
        action = "challenge";
        settings.challenges = [
          "forgejo-cookie-check"
          "js-pow-sha256"
        ];
      }
      {
        name = "forgejo-standard-browser";
        conditions = [ ''host == "${domain}" && ($is-generic-browser)'' ];
        action = "challenge";
        settings.challenges = [
          "forgejo-cookie-check"
          "preload-link"
          "meta-refresh"
          "resource-load"
          "js-refresh"
        ];
      }
    ];
  };

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain}.acmeWildcardZone = "418.cat";
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    @forgejoClient `path('/api/*', '/v2', '/v2/*', '/twirp/github.actions.results.api.v1.ArtifactService/*', '/attachments/*') ||
      path_regexp('^/[^/]+/[^/]+/(info/refs$|git-(upload|receive)-pack$|info/lfs/|raw/|media/|archive/|releases/(download|attachments)/)')`
    handle @forgejoClient {
      reverse_proxy 127.0.0.1:${toString port} {
        header_up X-Real-IP {client_ip}
      }
    }
    handle {
      ${config.my.services.go-away.caddyProxy}
    }
  '';

  my.services.reaction.webRules.forgejo = {
    unit = "forgejo.service";
    regex = [
      "Failed authentication attempt for .* from <ip>"
      "invalid credentials from <ip>"
    ];
    retry = 5;
  };

  my.networking.usedTCPPorts.forgejo-http = port;
}
