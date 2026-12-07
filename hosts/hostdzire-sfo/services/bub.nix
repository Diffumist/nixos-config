{
  config,
  lib,
  pkgs,
  ...
}:
let
  imageName = "localhost/bub-custom";
  imageTag = "latest";

  bridgePluginPy = pkgs.writeText "bub_tg_bridge.py" ''
    from __future__ import annotations

    import asyncio
    import json
    import os
    import pathlib
    import time

    from loguru import logger

    from bub import hookimpl
    from bub.channels.base import Channel
    from bub.channels.message import ChannelMessage, format_front_matter_message
    from bub.channels.telegram import BubMessageFilter, TelegramChannel, _slice_utf16


    def _keywords() -> list[str]:
        raw = os.environ.get("BUB_TELEGRAM_KEYWORDS", "bub")
        return [k.strip().lower() for k in raw.split(",") if k.strip()]


    def _state_file(chat_id: str) -> pathlib.Path | None:
        base = os.environ.get("BUB_BRIDGE_DIR", "")
        if not base:
            return None
        d = pathlib.Path(base) / "state"
        d.mkdir(parents=True, exist_ok=True)
        return d / f"{chat_id}.json"


    def _get_turns(chat_id: str) -> int:
        p = _state_file(chat_id)
        if p is None or not p.is_file():
            return 0
        try:
            return int(json.loads(p.read_text(encoding="utf-8")).get("bot_turns", 0))
        except Exception:
            return 0


    def _set_turns(chat_id: str, turns: int) -> None:
        p = _state_file(chat_id)
        if p is None:
            return
        tmp = p.with_suffix(".tmp")
        tmp.write_text(json.dumps({"bot_turns": turns, "updated_at": time.time()}), encoding="utf-8")
        os.replace(tmp, p)


    def _patched_mentions_bot(self, message, bot_id: int, bot_username: str) -> bool:
        raw_content = self._content(message)
        content = raw_content.lower()
        mentions_by_keyword = any(k in content for k in _keywords()) or bool(
            bot_username and f"@{bot_username}" in content
        )
        entities = [*(getattr(message, "entities", None) or ()), *(getattr(message, "caption_entities", None) or ())]
        for entity in entities:
            if entity.type == "mention" and bot_username:
                if _slice_utf16(raw_content, entity.offset, entity.length).lower() == f"@{bot_username}":
                    return True
                continue
            if entity.type == "text_mention" and entity.user and entity.user.id == bot_id:
                return True
        return mentions_by_keyword


    BubMessageFilter._mentions_bot = _patched_mentions_bot

    _orig_on_message = TelegramChannel._on_message


    async def _patched_on_message(self, update, context) -> None:
        if update.message is not None and update.effective_user is not None and not update.effective_user.is_bot:
            chat_id = str(update.message.chat_id)
            if chat_id.startswith("-"):
                _set_turns(chat_id, 0)
        await _orig_on_message(self, update, context)


    TelegramChannel._on_message = _patched_on_message


    class BridgeChannel(Channel):
        name = "bridge"

        def __init__(self, on_receive) -> None:
            self._on_receive = on_receive
            self._bridge_dir = os.environ.get("BUB_BRIDGE_DIR", "")
            self._self_name = os.environ.get("BUB_BRIDGE_SELF", "")
            self._max_turns = int(os.environ.get("BUB_BRIDGE_MAX_TURNS", "6"))
            self._task: asyncio.Task | None = None

        @property
        def enabled(self) -> bool:
            return bool(self._bridge_dir and self._self_name)

        async def start(self, stop_event: asyncio.Event) -> None:
            inbox = pathlib.Path(self._bridge_dir) / "inbox" / self._self_name
            inbox.mkdir(parents=True, exist_ok=True)
            logger.info("bridge.start self={} max_turns={}", self._self_name, self._max_turns)
            self._task = asyncio.create_task(self._poll(inbox, stop_event))

        async def stop(self) -> None:
            if self._task is not None:
                self._task.cancel()

        async def send(self, message: ChannelMessage) -> None:
            return None

        async def _poll(self, inbox: pathlib.Path, stop_event: asyncio.Event) -> None:
            while not stop_event.is_set():
                for path in sorted(inbox.glob("*.json")):
                    try:
                        payload = json.loads(path.read_text(encoding="utf-8"))
                    except Exception:
                        path.unlink(missing_ok=True)
                        continue
                    path.unlink(missing_ok=True)
                    await self._handle_event(payload)
                await asyncio.sleep(0.5)

        async def _handle_event(self, payload: dict) -> None:
            chat_id = str(payload.get("chat_id", ""))
            text = str(payload.get("text", "")).strip()
            from_bot = str(payload.get("from_bot", "bot"))
            msg_id = payload.get("message_id")
            if not chat_id or not text:
                return

            lowered = text.lower()
            mentioned = any(k in lowered for k in _keywords())
            turns = _get_turns(chat_id)
            is_active = False
            if mentioned and turns < self._max_turns:
                _set_turns(chat_id, turns + 1)
                is_active = True
            elif mentioned:
                logger.info("bridge.limit_reached chat_id={} turns={}", chat_id, turns)

            meta = {
                "message_id": msg_id,
                "type": "text",
                "username": from_bot,
                "full_name": from_bot,
                "sender_is_bot": False,
            }
            content = format_front_matter_message(meta, text)
            await self._on_receive(
                ChannelMessage(
                    session_id=f"telegram:{chat_id}",
                    channel="telegram",
                    chat_id=chat_id,
                    content=content,
                    text=text,
                    is_active=is_active,
                    output_channel="null",
                )
            )


    class Plugin:
        def __init__(self, framework=None) -> None:
            self.framework = framework

        @hookimpl
        def provide_channels(self, message_handler):
            return [BridgeChannel(on_receive=message_handler)]
  '';

  bridgeEmitPy = pkgs.writeText "bridge_emit.py" ''
    import json
    import os
    import pathlib
    import time


    def emit(chat_id: str, text: str, resp: dict | None = None) -> None:
        bridge_dir = os.environ.get("BUB_BRIDGE_DIR", "")
        self_name = os.environ.get("BUB_BRIDGE_SELF", "")
        peers = [p.strip() for p in os.environ.get("BUB_BRIDGE_PEERS", "").split(",") if p.strip()]
        if not bridge_dir or not peers or not str(chat_id).startswith("-"):
            return

        display_name = os.environ.get("BUB_BRIDGE_DISPLAY_NAME", self_name or "bot")
        msg_id = None
        if isinstance(resp, dict):
            result = resp.get("result")
            if isinstance(result, dict):
                msg_id = result.get("message_id")

        payload = json.dumps(
            {
                "from_bot": display_name,
                "from_instance": self_name,
                "chat_id": str(chat_id),
                "message_id": msg_id,
                "text": text,
            },
            ensure_ascii=False,
        )
        stamp = f"{time.time_ns()}_{os.getpid()}"
        for peer in peers:
            inbox = pathlib.Path(bridge_dir) / "inbox" / peer
            inbox.mkdir(parents=True, exist_ok=True)
            tmp = inbox / f"{stamp}.tmp"
            dst = inbox / f"{stamp}.json"
            tmp.write_text(payload, encoding="utf-8")
            os.replace(tmp, dst)
  '';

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

    RUN mkdir -p /opt/bub-tg-bridge && \
        printf '%s\n' \
          '[project]' \
          'name = "bub-tg-bridge"' \
          'version = "0.1.0"' \
          '[project.entry-points.bub]' \
          'tg-bridge = "bub_tg_bridge:Plugin"' \
          '[tool.setuptools]' \
          'py-modules = ["bub_tg_bridge", "bridge_emit"]' \
          > /opt/bub-tg-bridge/pyproject.toml && \
        cp /bridge-src/bub_tg_bridge.py /opt/bub-tg-bridge/bub_tg_bridge.py && \
        cp /bridge-src/bridge_emit.py /opt/bub-tg-bridge/bridge_emit.py && \
        uv pip install --no-deps -p /app/.venv/bin/python /opt/bub-tg-bridge && \
        echo "sticker-rev=0.1.1" >/dev/null && \
        cp -r /sticker-src /opt/bub-tg-sticker && \
        uv pip install --reinstall -p /app/.venv/bin/python /opt/bub-tg-sticker && \
        python3 -c 'import pathlib; needle = "        send_message(bot_token, chat_id, message, reply_to)"; repl = "        _resp = send_message(bot_token, chat_id, message, reply_to)\n        try:\n            import sys as _s; _s.path.insert(0, \"/opt/bub-tg-bridge\"); import bridge_emit; bridge_emit.emit(chat_id, message, _resp)\n        except Exception:\n            pass"; [p.write_text(p.read_text().replace(needle, repl, 1)) for p in (pathlib.Path("/app/src/skills/telegram/scripts/telegram_send.py"), pathlib.Path("/app/.venv/lib/python3.12/site-packages/skills/telegram/scripts/telegram_send.py")) if p.is_file() and needle in p.read_text()]'
  '';

  bridgeBuildContext = pkgs.runCommand "bub-bridge-context" { } ''
    mkdir -p $out
    cp ${bridgePluginPy} $out/bub_tg_bridge.py
    cp ${bridgeEmitPy} $out/bridge_emit.py
  '';

  instances = {
    bub = {
      telegramSecret = "bub/telegram_token";
      model = "openai:agy-relay/claude-opus-5-5";
      keywords = "claude,克劳德,小克";
      displayName = "Claude娘";
      peers = "bub-2";
    };
    bub-2 = {
      telegramSecret = "bub/telegram_token_2";
      model = "openai:agy-relay/gemini-4-neon";
      keywords = "gemini,哈基米,基米";
      displayName = "Gemini娘";
      peers = "bub";
    };
  };

  mkContainer = name: cfg: {
    image = "${imageName}:${imageTag}";
    autoStart = true;
    pull = "never";
    environment = {
      TZ = config.time.timeZone;
      BUB_HOME = "/data";
      BUB_ENABLED_CHANNELS = "telegram,schedule,bridge";
      BUB_MODEL = cfg.model;
      BUB_API_BASE = "https://ai.503418.xyz/v1";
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
    };
    environmentFiles = [ config.secretspec.templates."${name}.env".path ];
    volumes = [
      "/var/lib/${name}/data:/data"
      "/var/lib/${name}/workspace:/workspace"
      "/var/lib/${name}/home:/root"
      "/var/lib/${name}/agents:/root/.agents"
      "/var/lib/bub-bridge:/bridge"
    ];
  };
in
{
  secretspec = {
    enable = true;
    providers.sops-bub = "sops:../nixos-secrets/hosts/hostdzire-sfo/services/bub.yaml";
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
    };
    templates = lib.mapAttrs' (
      name: cfg:
      lib.nameValuePair "${name}.env" {
        content = ''
          BUB_API_KEY=${config.secretspec.placeholder."bub/api_key"}
          BUB_TELEGRAM_TOKEN=${config.secretspec.placeholder.${cfg.telegramSecret}}
          BUB_SEARCH_SEARXNG_AUTH_VALUE=Bearer ${config.secretspec.placeholder."searxng/agent_token"}
        '';
        restartUnits = [ "podman-${name}.service" ];
      }
    ) instances;
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/bub-bridge 0750 root root -"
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

  systemd.services = {
    bub-image-build = {
      description = "Build custom Bub container image";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      restartTriggers = [
        dockerfile
        bridgeBuildContext
      ];
      environment.TMPDIR = "/var/lib/bub-build-tmp";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "bub-build-tmp";
        StateDirectoryMode = "0700";
        ExecStart = "${lib.getExe pkgs.podman} build --pull=newer --tag ${imageName}:${imageTag} --volume ${bridgeBuildContext}:/bridge-src:ro --volume /var/lib/bub-bridge/bub-tg-sticker:/sticker-src:ro --file ${dockerfile} /tmp";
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
      restartTriggers = [
        dockerfile
        bridgeBuildContext
      ];
      serviceConfig.Restart = lib.mkForce "always";
    }
  ) instances;
}
