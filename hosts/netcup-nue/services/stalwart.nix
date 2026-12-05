{ config, ... }:
let
  mailDomain = "mail.mux.im";
  adminDomain = "mail-admin.mux.im";
  webmailDomain = "webmail.mux.im";
  httpPort = 8080;
  bulwarkPort = 3000;
  acmeDir = config.security.acme.certs.${mailDomain}.directory;
in
{
  secretspec = {
    enable = true;
    secrets = {
      stalwart_admin_secret = {
        description = "Stalwart fallback admin password";
        providers = [ "sops-host" ];
        restartUnits = [ "stalwart.service" ];
      };
      bulwark_session_secret = {
        description = "Bulwark session and device-pairing encryption secret";
        providers = [ "sops-host" ];
        restartUnits = [ "bulwark.service" ];
      };
    };
  };

  services.stalwart = {
    enable = true;
    stateVersion = "26.05";
    openFirewall = false;
    credentials = {
      admin_secret = config.secretspec.secrets.stalwart_admin_secret.path;
      tls_cert = "${acmeDir}/fullchain.pem";
      tls_key = "${acmeDir}/key.pem";
    };
    settings = {
      server = {
        hostname = mailDomain;
        listener = {
          smtp = {
            bind = [ "[::]:25" ];
            protocol = "smtp";
          };
          submissions = {
            bind = [ "[::]:465" ];
            protocol = "smtp";
            tls.implicit = true;
          };
          submission = {
            bind = [ "[::]:587" ];
            protocol = "smtp";
          };
          imaps = {
            bind = [ "[::]:993" ];
            protocol = "imap";
            tls.implicit = true;
          };
          http = {
            bind = [ "127.0.0.1:${toString httpPort}" ];
            protocol = "http";
          };
        };
      };
      http = {
        url = "https://${mailDomain}";
        use-x-forwarded = true;
      };
      certificate.default = {
        cert = "%{file:/run/credentials/stalwart.service/tls_cert}%";
        private-key = "%{file:/run/credentials/stalwart.service/tls_key}%";
        default = true;
      };
      authentication.fallback-admin = {
        user = "admin";
        secret = "%{file:/run/credentials/stalwart.service/admin_secret}%";
      };
    };
  };

  systemd.services.stalwart = {
    after = [ "acme-${mailDomain}.service" ];
    wants = [ "acme-${mailDomain}.service" ];
  };

  security.acme.certs.${mailDomain}.reloadServices = [ "stalwart.service" ];

  my.systemd.harden = [
    "stalwart"
    "bulwark"
  ];
  # Bulwark runs on Node.js/V8 JIT, which requires W+X memory pages.
  systemd.services.bulwark.serviceConfig = {
    MemoryDenyWriteExecute = false;
    LoadCredential = [
      "session_secret:${config.secretspec.secrets.bulwark_session_secret.path}"
    ];
  };

  services.bulwark = {
    enable = true;
    hostname = "127.0.0.1";
    port = bulwarkPort;
    settings = {
      jmapServerUrl = "https://${mailDomain}";
      sessionSecretFile = "/run/credentials/bulwark.service/session_secret";
      stalwartAdminAccess = "off";
    };
    policies.features.filesEnabled = false;
  };

  my.services.caddy = {
    enable = true;
    virtualHosts = {
      ${mailDomain} = {
        useCloudflareACME = true;
      };
      ${adminDomain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
        oauth2ForwardAuth = "oauth.mux.im";
      };
      ${webmailDomain} = {
        useCloudflareOriginCert = true;
        cloudflareOnly = true;
      };
    };
  };

  my.services.go-away.backends = {
    ${adminDomain}.target = "http://127.0.0.1:${toString httpPort}";
    ${webmailDomain}.target = "http://127.0.0.1:${toString bulwarkPort}";
  };

  services.caddy.virtualHosts = {
    ${mailDomain}.extraConfig = ''
      @public {
        path /.well-known/* /jmap* /dav* /auth* /oauth* /robots.txt
      }
      @webmailCors {
        path /.well-known/* /jmap* /dav* /auth* /oauth*
        header Origin https://${webmailDomain}
      }
      @webmailPreflight {
        method OPTIONS
        path /.well-known/* /jmap* /dav* /auth* /oauth*
        header Origin https://${webmailDomain}
      }
      handle @webmailPreflight {
        header {
          Access-Control-Allow-Origin "https://${webmailDomain}"
          Access-Control-Allow-Credentials "true"
          Access-Control-Allow-Methods "GET, POST, PUT, DELETE, OPTIONS, PROPFIND, PROPPATCH, MKCOL, REPORT, MOVE, COPY"
          Access-Control-Allow-Headers "Authorization, Content-Type, Accept, Origin, X-Requested-With, Depth, If-Match, If-None-Match"
          Access-Control-Max-Age "86400"
          Vary "Origin"
        }
        respond 204
      }
      handle @public {
        header @webmailCors {
          Access-Control-Allow-Origin "https://${webmailDomain}"
          Access-Control-Allow-Credentials "true"
          Access-Control-Expose-Headers "Content-Disposition, Content-Type, Content-Length, ETag"
          Vary "Origin"
        }
        reverse_proxy 127.0.0.1:${toString httpPort} {
          header_down -Access-Control-Allow-Origin
          header_down -Access-Control-Allow-Credentials
          header_down -Access-Control-Allow-Methods
          header_down -Access-Control-Allow-Headers
        }
      }
      handle {
        respond 404
      }
    '';
    ${adminDomain}.extraConfig = config.my.services.go-away.caddyProxy;
    # Next.js 16 standalone in Bulwark rewrites i18n routes to https://localhost:3000
    # and fails with EPROTO when X-Forwarded-Proto is https.
    ${webmailDomain}.extraConfig = ''
      reverse_proxy 127.0.0.1:${toString config.my.services.go-away.port} {
        header_up X-Real-Ip {client_ip}
        header_up X-Forwarded-Proto http
      }
    '';
  };

  networking.firewall.allowedTCPPorts = [
    25
    465
    587
    993
  ];

  my.networking.usedTCPPorts = {
    stalwart-smtp = 25;
    stalwart-submissions = 465;
    stalwart-submission = 587;
    stalwart-imaps = 993;
    stalwart-http = httpPort;
    bulwark = bulwarkPort;
  };
}
