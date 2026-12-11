{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  domain = "ai.503418.xyz";
  oauthHost = "oauth.503418.xyz";
  port = 8317;
  stateDir = "/var/lib/cli-proxy-api";
  runtimeConfig = "${stateDir}/config.yaml";
  managementStaticDir = "${stateDir}/static";
  pluginDir = "${stateDir}/plugins";
in
{
  secretspec = {
    enable = true;
    secrets = {
      "cliproxyapi/passwd" = {
        description = "CLIProxyAPI management password";
        providers = [ "sops-host" ];
        owner = "cli-proxy-api";
        group = "cli-proxy-api";
        mode = "0400";
      };
      "cliproxyapi/api_key" = {
        description = "CLIProxyAPI API key";
        providers = [ "sops-host" ];
        owner = "cli-proxy-api";
        group = "cli-proxy-api";
        mode = "0400";
      };
    };
    templates = {
      "cli-proxy-api.env" = {
        owner = "cli-proxy-api";
        group = "cli-proxy-api";
        mode = "0400";
        restartUnits = [ "cli-proxy-api.service" ];
        content = ''
          MANAGEMENT_PASSWORD=${config.secretspec.placeholder."cliproxyapi/passwd"}
        '';
      };
      "cliproxyapi-config.yaml" = {
        owner = "cli-proxy-api";
        group = "cli-proxy-api";
        mode = "0400";
        content = ''
          host: "127.0.0.1"
          port: ${toString port}
          auth-dir: "${stateDir}/auth"
          api-keys:
            - "${config.secretspec.placeholder."cliproxyapi/api_key"}"
          debug: false
          remote-management:
            allow-remote: true
            secret-key: ""
            disable-control-panel: false
          plugins:
            enabled: true
            dir: "${pluginDir}"
        '';
      };
    };
  };

  users.groups.cli-proxy-api = { };
  users.users.cli-proxy-api = {
    isSystemUser = true;
    group = "cli-proxy-api";
    home = stateDir;
  };

  # OAuth credentials are mutable runtime state and must survive rebuilds.
  systemd.tmpfiles.rules = [
    "d ${stateDir} 0750 cli-proxy-api cli-proxy-api -"
    "d ${stateDir}/auth 0700 cli-proxy-api cli-proxy-api -"
    "d ${managementStaticDir} 0750 cli-proxy-api cli-proxy-api -"
    "d ${pluginDir} 0750 cli-proxy-api cli-proxy-api -"
  ];

  systemd.services.cli-proxy-api = helpers.systemd.mkService {
    confinement = {
      enable = true;
      binSh = "${pkgs.bash}/bin/sh";
      packages = [
        pkgs.bash
        pkgs.llm-agents.antigravity-cli
      ];
    };
    path = [
      pkgs.bash
      pkgs.llm-agents.antigravity-cli
    ];
    description = "CLIProxyAPI service";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      BindReadOnlyPaths = [ config.secretspec.templates."cliproxyapi-config.yaml".path ];
      Type = "simple";
      User = "cli-proxy-api";
      Group = "cli-proxy-api";
      WorkingDirectory = stateDir;
      # The management API must write config changes without making secrets mutable state.
      ExecStartPre = "${pkgs.bash}/bin/bash -eu -c 'if [[ ! -e ${runtimeConfig} ]]; then ${pkgs.coreutils}/bin/install -m 0600 ${
        config.secretspec.templates."cliproxyapi-config.yaml".path
      } ${runtimeConfig}; fi'";
      ExecStart = "${lib.getExe pkgs.llm-agents.cli-proxy-api} --config ${runtimeConfig}";
      EnvironmentFile = config.secretspec.templates."cli-proxy-api.env".path;
      Environment = "MANAGEMENT_STATIC_PATH=${managementStaticDir}";
      Restart = "on-failure";
      RestartSec = "5s";
      StateDirectory = "cli-proxy-api";
      StateDirectoryMode = "0750";
      UMask = "0077";
    };
  };

  my.services.caddy = {
    enable = true;
    virtualHosts.${domain} = {
      useCloudflareOriginCert = true;
      cloudflareOnly = true;
    };
  };
  services.caddy.virtualHosts.${domain}.extraConfig = ''
    @legacyManagement path /management.html
    @managementRoot path /
    @managementApi path /v0/management /v0/management/* /v8/management /v8/management/* /v0/resource/plugins/* /v8/resource/plugins/*
    @api path /v1 /v1/*

    route {
      request_body {
        max_size 128MB
      }

      redir @legacyManagement / 308

      handle @managementRoot {
        import oauth2_forward_auth ${oauthHost}
        reverse_proxy 127.0.0.1:${toString port} {
          rewrite /management.html
        }
      }

      handle @managementApi {
        import oauth2_forward_auth ${oauthHost}
        reverse_proxy 127.0.0.1:${toString port}
      }

      handle @api {
        reverse_proxy 127.0.0.1:${toString port} {
          health_uri /healthz
          health_interval 30s
          health_timeout 5s
        }
      }

      respond 404
    }
  '';
}
