{
  config,
  ...
}:
let
  domain = "git.418.cat";
  port = 3000;
in
{
  my.services.postgresql.enable = true;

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

  my.systemd.harden = [ "forgejo" ];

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
        conditions = [
          "($is-forgejo-heavy)"
          ''host == "${domain}" && path.matches("^/[^/]+/[^/]+/archive(/|$)") && ($is-generic-browser)''
        ];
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
      path_regexp('^/[^/]+/[^/]+/(info/refs$|git-(upload|receive)-pack$|info/lfs/|raw/|media/|releases/(download|attachments)/)')`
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
