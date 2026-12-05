{
  config,
  helpers,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.go-away;
  yaml = pkgs.formats.yaml { };

  configFile = yaml.generate "go-away-config.yml" {
    bind = {
      address = "127.0.0.1:${toString cfg.port}";
      network = "tcp";
      passthrough = true;
    };
    challenge-template = cfg.challengeTemplate;
    backends = lib.mapAttrs (_: backend: {
      url = backend.target;
    }) cfg.backends;
  };

  policyFile = yaml.generate "go-away-policy.yml" {
    challenges = {
      cookie.runtime = "cookie";
      preload-link = {
        condition = ''"Sec-Fetch-Mode" in headers && headers["Sec-Fetch-Mode"] == "navigate"'';
        runtime = "preload-link";
        parameters.preload-early-hint-deadline = "2s";
      };
      header-refresh = {
        runtime = "refresh";
        parameters.refresh-via = "header";
      };
      meta-refresh = {
        runtime = "refresh";
        parameters.refresh-via = "meta";
      };
      resource-load.runtime = "resource-load";
      js-refresh = {
        runtime = "refresh";
        parameters.refresh-via = "javascript";
      };
      js-pow-sha256 = {
        runtime = "js";
        parameters = {
          path = "js-pow-sha256";
          js-loader = "load.mjs";
          wasm-runtime = "runtime.wasm";
          wasm-runtime-settings.difficulty = 20;
          verify-probability = 0.02;
        };
      };
    }
    // cfg.extraChallenges;

    conditions = {
      is-well-known-asset = [
        ''path == "/robots.txt" || path == "/security.txt"''
        ''path == "/favicon.ico"''
        ''path.startsWith("/.well-known/")''
      ];
      is-static-asset = [
        ''path == "/apple-touch-icon.png"''
        ''path == "/apple-touch-icon-precomposed.png"''
        ''path.matches("\\.(manifest|ttf|woff|woff2|jpg|jpeg|gif|png|webp|avif|svg|mp4|webm|css|js|mjs|wasm)$")''
      ];
      is-generic-browser = [
        ''userAgent.startsWith("Mozilla/") || userAgent.startsWith("Opera/")''
      ];
      is-headless-chromium = [
        ''userAgent.contains("HeadlessChrome") || userAgent.contains("HeadlessChromium")''
        ''"Sec-Ch-Ua" in headers && (headers["Sec-Ch-Ua"].contains("HeadlessChrome") || headers["Sec-Ch-Ua"].contains("HeadlessChromium"))''
      ];
      is-suspicious-crawler = [
        ''userAgent.contains("Presto/") || userAgent.contains("Trident/")''
        ''userAgent.matches("MSIE ([2-9]|10|11)\\.")''
        ''userAgent.matches("Linux i[63]86") || userAgent.matches("FreeBSD i[63]86")''
        ''userAgent.matches("Windows (3|95|98|CE)") || userAgent.matches("Windows NT [1-5]\\.")''
        ''userAgent.matches("Android [1-5]\\.") || userAgent.matches("(iPad|iPhone) OS [1-9]_")''
        ''userAgent.startsWith("Opera/")''
        ''userAgent.matches("^Mozilla/[1-4]")''
      ];
    }
    // cfg.extraConditions;

    rules = [
      {
        name = "allow-well-known-resources";
        conditions = [ "($is-well-known-asset)" ];
        action = "pass";
      }
      {
        name = "allow-static-resources";
        conditions = [ "($is-static-asset)" ];
        action = "pass";
      }
      {
        name = "undesired-crawlers";
        conditions = [
          "($is-headless-chromium)"
          ''userAgent.startsWith("Lightpanda/")''
          ''userAgent.startsWith("masscan/")''
          ''userAgent.matches("^Opera/[0-9.]+\\.\\(")''
          ''userAgent.contains("Bytedance") || userAgent.contains("Bytespider") || userAgent.contains("TikTokSpider")''
          ''userAgent.contains("meta-externalagent/") || userAgent.contains("meta-externalfetcher/") || userAgent.contains("FacebookBot")''
          ''userAgent.contains("ClaudeBot") || userAgent.contains("Claude-User") || userAgent.contains("Claude-SearchBot")''
          ''userAgent.contains("CCBot")''
          ''userAgent.contains("GPTBot") || userAgent.contains("OAI-SearchBot") || userAgent.contains("ChatGPT-User")''
          ''userAgent.contains("Amazonbot") || userAgent.contains("Google-Extended") || userAgent.contains("PanguBot") || userAgent.contains("AI2Bot") || userAgent.contains("Diffbot") || userAgent.contains("cohere-training-data-crawler") || userAgent.contains("Applebot-Extended")''
          ''userAgent.contains("BLEXBot")''
        ];
        action = "drop";
      }
      {
        name = "unknown-crawlers";
        conditions = [ ''userAgent == ""'' ];
        action = "deny";
      }
      {
        name = "non-get-request";
        conditions = [ ''!(method == "HEAD" || method == "GET")'' ];
        action = "pass";
      }
      {
        name = "suspicious-crawlers";
        conditions = [ "($is-suspicious-crawler)" ];
        action = "challenge";
        settings.challenges = [
          "js-refresh"
          "js-pow-sha256"
        ];
      }
    ]
    ++ cfg.extraRules
    ++ [
      {
        name = "plaintext-browser";
        conditions = [ ''userAgent.startsWith("Lynx/")'' ];
        action = "challenge";
        settings.challenges = [
          "meta-refresh"
          "cookie"
        ];
      }
      {
        name = "standard-browser";
        conditions = [ "($is-generic-browser)" ];
        action = "challenge";
        settings.challenges = [
          "preload-link"
          "meta-refresh"
          "resource-load"
          "js-refresh"
        ];
      }
    ];
  };

  checkedConfig =
    pkgs.runCommand "go-away-config"
      {
        nativeBuildInputs = [ pkgs.go-away ];
      }
      ''
        mkdir -p "$out" "$TMPDIR/cache"
        cp ${configFile} "$out/config.yml"
        cp ${policyFile} "$out/policy.yml"
        go-away -check -config "$out/config.yml" -policy "$out/policy.yml" -cache "$TMPDIR/cache"
      '';
in
{
  options.my.services.go-away = {
    port = lib.mkOption {
      type = lib.types.port;
      default = 8923;
      description = "Loopback port go-away listens on.";
    };

    challengeTemplate = lib.mkOption {
      type = lib.types.str;
      default = "anubis";
      description = "Built-in or custom challenge template name (e.g. anubis, forgejo).";
    };

    backends = lib.mkOption {
      default = { };
      description = "Domain-to-upstream mappings protected by the host's go-away instance.";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            target = lib.mkOption {
              type = lib.types.str;
              example = "http://127.0.0.1:3000";
              description = "Upstream URL that passing requests are forwarded to.";
            };
          };
        }
      );
    };

    extraChallenges = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Additional challenge definitions merged into policy.yml.";
    };

    extraConditions = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      description = "Additional reusable CEL conditions merged into policy.yml.";
    };

    extraRules = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      description = "Additional rules inserted before the default browser challenge rule.";
    };

    caddyProxy = lib.mkOption {
      type = lib.types.lines;
      readOnly = true;
      description = "Caddy reverse_proxy directive that sends traffic through go-away.";
      default = ''
        reverse_proxy 127.0.0.1:${toString cfg.port} {
          header_up X-Real-Ip {client_ip}
        }
      '';
    };
  };

  config = lib.mkIf (cfg.backends != { }) {
    systemd.services.go-away = helpers.systemd.mkService {
      description = "go-away anti-scraper proxy";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        DynamicUser = true;
        CacheDirectory = "go-away";
        # wazero JIT compiles WASM challenges (js-pow-sha256) using W+X mappings.
        MemoryDenyWriteExecute = false;
        ExecStart = lib.concatStringsSep " " [
          (lib.getExe pkgs.go-away)
          "-config ${checkedConfig}/config.yml"
          "-policy ${checkedConfig}/policy.yml"
          "-cache /var/cache/go-away"
          "-client-ip-header X-Real-Ip"
        ];
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };

    my.networking.usedTCPPorts.go-away = cfg.port;
  };
}
