{
  config,
  lib,
  pkgs,
  ...
}:
let
  imageName = "localhost/bub-custom";
  imageTag = "latest";
  monitoringDir = "/run/bub-monitoring";
  apiBase = "https://ai.503418.xyz/v1";
  ntfyEndpoint = "https://ntfy.diffumist.me";
  ntfyTopics = [
    "in-job"
    "in-svc"
    "in-net"
    "in-change"
  ];
  barkEndpoint = "https://bark.diffumist.me/push";

  dockerfile = pkgs.writeText "bub.Dockerfile" ''
    FROM ghcr.io/bubbuild/bub:latest

    RUN apt-get update && \
        apt-get install -y --no-install-recommends \
          chromium \
          dnsutils \
          ffmpeg \
          fonts-wqy-zenhei \
          imagemagick \
          iputils-ping \
          mtr-tiny \
          netcat-openbsd \
          pandoc \
          poppler-utils \
          ripgrep \
          sqlite3 \
          whois && \
        rm -rf /var/lib/apt/lists/*

    RUN curl -fsSL https://github.com/nxtrace/NTrace-core/releases/latest/download/nexttrace_linux_amd64 -o /usr/local/bin/nexttrace && \
        chmod +x /usr/local/bin/nexttrace

    RUN npm install -g agent-browser tsx

    RUN mkdir -p /opt/bub-skills-deps && \
        cd /opt/bub-skills-deps && \
        npm init -y && \
        npm install --omit=dev \
          @renmu/bili-api \
          he \
          yahoo-finance2 \
          @octokit/rest \
          @neteasecloudmusicapienhanced/api \
          qrcode \
          jsqr \
          jimp \
          sagiri \
          @tavily/core \
          trace.moe.ts \
          youtube.ts

    RUN uv pip install -p /app/.venv/bin/python \
          yt-dlp \
          yq \
          "markitdown[docx,pptx,xlsx]" \
          bub-schedule \
          bub-web-search \
          bub-mcp \
          bub-walkman \
          "git+https://github.com/bubbuild/bub-contrib.git#subdirectory=packages/bub-session-prompt" \
          "git+https://github.com/bubbuild/bub-contrib.git#subdirectory=packages/bub-env" \
          "git+https://github.com/bubbuild/bub-contrib.git#subdirectory=packages/bub-context-budget" \
          "git+https://github.com/bubbuild/bub-contrib.git#subdirectory=packages/bub-tapestore-sqlite"

    RUN echo "local-plugins-rev=2026-12-11-1" >/dev/null && \
        cp -r /bridge-src /opt/bub-tg-bridge && \
        uv pip install --reinstall --no-deps -p /app/.venv/bin/python /opt/bub-tg-bridge && \
        cp -r /sticker-src /opt/bub-tg-sticker && \
        uv pip install --reinstall -p /app/.venv/bin/python /opt/bub-tg-sticker && \
        cp -r /ntfy-src /opt/bub-ntfy && \
        uv pip install --reinstall --no-deps -p /app/.venv/bin/python /opt/bub-ntfy && \
        python3 -c 'import pathlib; needle = "        send_message(bot_token, chat_id, message, reply_to)"; repl = "        _resp = send_message(bot_token, chat_id, message, reply_to)\n        try:\n            from bub_tg_bridge.emit import emit; emit(chat_id, message, _resp)\n        except Exception:\n            pass"; [p.write_text(p.read_text().replace(needle, repl, 1)) for p in (pathlib.Path("/app/src/skills/telegram/scripts/telegram_send.py"), pathlib.Path("/app/.venv/lib/python3.12/site-packages/skills/telegram/scripts/telegram_send.py")) if p.is_file() and needle in p.read_text()]'
  '';

  instances = {
    bub = {
      telegramSecret = "bub/telegram_token";
      model = "openai:agy-relay/claude-opus-5-5";
      keywords = "claude,克劳德,小克";
      displayName = "Claude娘";
      peers = "bub-2";
      ntfy = true;
    };
    bub-2 = {
      telegramSecret = "bub/telegram_token_2";
      model = "openai:agy-relay/gemini-4-neon";
      keywords = "gemini,哈基米,基米";
      displayName = "Gemini娘";
      peers = "bub";
      ntfy = false;
    };
  };

  mkContainer = name: cfg: {
    image = "${imageName}:${imageTag}";
    autoStart = true;
    pull = "never";
    environment = {
      TZ = config.time.timeZone;
      BUB_HOME = "/data";
      BUB_MONITORING_SOCKET = "${monitoringDir}/api.sock";
      BUB_ENABLED_CHANNELS =
        if cfg.ntfy then "telegram,schedule,bridge,ntfy" else "telegram,schedule,bridge";
      BUB_MODEL = cfg.model;
      BUB_API_BASE = apiBase;
      BUB_TELEGRAM_ALLOW_USERS = "Diffumist";
      BUB_TELEGRAM_ALLOW_CHATS = "892149635,-1003821539493";
      BUB_TELEGRAM_KEYWORDS = cfg.keywords;
      BUB_BRIDGE_DIR = "/bridge";
      BUB_BRIDGE_SELF = name;
      BUB_BRIDGE_PEERS = cfg.peers;
      BUB_BRIDGE_DISPLAY_NAME = cfg.displayName;
      BUB_BRIDGE_MAX_TURNS = "6";
      BUB_SEARCH_PROVIDER = "searxng";
      BUB_SEARCH_SEARXNG_BASE_URL = "https://search.503418.xyz";
      BUB_SEARCH_SEARXNG_AUTH_HEADER = "Authorization";
      AGENT_BROWSER_EXECUTABLE_PATH = "/usr/bin/chromium";
      AGENT_BROWSER_ARGS = "--no-sandbox,--disable-dev-shm-usage";
      NPM_CONFIG_PREFIX = "/root/.npm-global";
      PATH = "/root/.local/bin:/root/.npm-global/bin:/app/.venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin";
    }
    // lib.optionalAttrs cfg.ntfy {
      BUB_NTFY_ENDPOINT = ntfyEndpoint;
      BUB_NTFY_TOPICS = lib.concatStringsSep "," ntfyTopics;
      BUB_NTFY_DB = "/data/ntfy/events.sqlite3";
      BUB_NTFY_TRIAGE_PROMPT_FILE = "/data/ntfy/triage_prompt.md";
      BUB_NTFY_COOLDOWN_SECONDS = "300";
      BARK_ENDPOINT = barkEndpoint;
    };
    environmentFiles = [ config.secretspec.templates."${name}.env".path ];
    volumes = [
      "/var/lib/${name}/data:/data"
      "/var/lib/${name}/workspace:/workspace"
      "/var/lib/${name}/home:/root"
      "/var/lib/${name}/agents:/root/.agents"
      "/var/lib/bub-bridge:/bridge"
      "${monitoringDir}:${monitoringDir}:ro"
    ];
  };
in
{
  secretspec = {
    enable = true;
    providers = {
      sops-bub = "sops:../nixos-secrets/hosts/hostdzire-sfo/services/bub.yaml";
      sops-ntfy = "sops:../nixos-secrets/profiles/common/secrets/ntfy.yaml";
    };
    secrets = {
      "bub/api_key" = {
        description = "Bub LLM API key";
        providers = [ "sops-bub" ];
      };
      "bub/telegram_token" = {
        description = "Bub Telegram bot token";
        providers = [ "sops-bub" ];
      };
      "bub/telegram_token_2" = {
        description = "Bub-2 Telegram bot token";
        providers = [ "sops-bub" ];
      };
      "bub/bilibili_cookie" = {
        description = "Bilibili cookie for Bub skills";
        providers = [ "sops-bub" ];
      };
      "ntfy/bub_token" = {
        description = "ntfy read-only access token for bub (in-*)";
        providers = [ "sops-ntfy" ];
      };
      bark_device_key = {
        description = "Bark push notification device key";
        providers = [ "sops-host" ];
      };
    };
    templates = lib.mapAttrs' (
      name: cfg:
      lib.nameValuePair "${name}.env" {
        content = ''
          BUB_API_KEY=${config.secretspec.placeholder."bub/api_key"}
          BUB_TELEGRAM_TOKEN=${config.secretspec.placeholder.${cfg.telegramSecret}}
          BUB_SEARCH_SEARXNG_AUTH_VALUE=Bearer ${config.secretspec.placeholder."searxng/agent_token"}
          BILIBILI_COOKIE=${config.secretspec.placeholder."bub/bilibili_cookie"}
        ''
        + lib.optionalString cfg.ntfy ''
          BUB_NTFY_TOKEN=${config.secretspec.placeholder."ntfy/bub_token"}
          BARK_DEVICE_KEY=${config.secretspec.placeholder.bark_device_key}
        '';
        restartUnits = [ "podman-${name}.service" ];
      }
    ) instances;
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/bub-bridge 0750 root root -"
    "d ${monitoringDir} 0700 caddy caddy -"
  ]
  ++ lib.concatLists (
    lib.mapAttrsToList (name: _cfg: [
      "d /var/lib/${name} 0750 root root -"
      "d /var/lib/${name}/data 0750 root root -"
      "d /var/lib/${name}/workspace 0750 root root -"
      "d /var/lib/${name}/home 0750 root root -"
      "d /var/lib/${name}/agents 0750 root root -"
    ]) instances
  );

  virtualisation.oci-containers.containers = lib.mapAttrs mkContainer instances;

  services.caddy.virtualHosts."http://localhost".extraConfig = ''
    bind unix/${monitoringDir}/api.sock
    route {
      @metrics {
        method GET POST
        path /api/v1/query /api/v1/query_range
      }
      reverse_proxy @metrics ${config.services.victoriametrics.listenAddress}

      @logs {
        method GET POST
        path /loki/api/v1/query /loki/api/v1/query_range
      }
      reverse_proxy @logs https://logs.diffumist.dev

      respond 404
    }
  '';

  systemd.services = {
    caddy.serviceConfig.BindPaths = [ monitoringDir ];

    bub-image-build = {
      description = "Build custom Bub container image";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      restartTriggers = [ dockerfile ];
      environment.TMPDIR = "/var/lib/bub-build-tmp";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "bub-build-tmp";
        StateDirectoryMode = "0700";
        ExecStart = "${lib.getExe pkgs.podman} build --pull=newer --tag ${imageName}:${imageTag} --volume /var/lib/bub-bridge/bub-tg-bridge:/bridge-src:ro --volume /var/lib/bub-bridge/bub-tg-sticker:/sticker-src:ro --volume /var/lib/bub-bridge/bub-ntfy:/ntfy-src:ro --file ${dockerfile} /tmp";
      };
    };
  }
  // lib.mapAttrs' (
    name: _cfg:
    lib.nameValuePair "podman-${name}" {
      after = [
        "network-online.target"
        "bub-image-build.service"
      ];
      wants = [ "network-online.target" ];
      requires = [ "bub-image-build.service" ];
      restartTriggers = [ dockerfile ];
      serviceConfig.Restart = lib.mkForce "always";
    }
  ) instances;
}
