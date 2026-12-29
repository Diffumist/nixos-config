{
  config,
  lib,
  pkgs,
  ...
}:
let
  downloadDir = "/persist/var/storage/openlist/files";
in
{
  secretspec = {
    enable = true;
    providers.sops-tgfetch-bot = "sops:../nixos-secrets/hosts/liteserver-ams/services/tgfetch-bot.yaml";
    secrets.tg_bot_token = {
      description = "Telegram Bot API token for tgfetch_bot";
      providers = [ "sops-tgfetch-bot" ];
    };
    templates."tgfetch-bot.env" = {
      mode = "0400";
      restartUnits = [ "tgfetch-bot.service" ];
      content = ''
        TG_BOT_TOKEN=${config.secretspec.placeholder.tg_bot_token}
      '';
    };
  };

  users.groups.tgfetch-bot = { };
  users.users.tgfetch-bot = {
    isSystemUser = true;
    group = "tgfetch-bot";
    extraGroups = [ "openlist" ];
    home = "/var/lib/tgfetch-bot";
  };

  my.systemd.harden = [ "tgfetch-bot" ];

  systemd.services.tgfetch-bot = {
    description = "tgfetch_bot Telegram media downloader";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    environment = {
      TG_DATA_DIR = "/var/lib/tgfetch-bot";
      TG_DOWNLOAD_DIR = downloadDir;
      TG_ALLOWED_USER_IDS = "6386942012,892149635";
    };
    serviceConfig = {
      Type = "simple";
      User = "tgfetch-bot";
      Group = "tgfetch-bot";
      UMask = "0002";
      StateDirectory = "tgfetch-bot";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/var/lib/tgfetch-bot";
      EnvironmentFile = config.secretspec.templates."tgfetch-bot.env".path;
      ExecStart = lib.getExe pkgs.tgfetch-bot;
      Restart = "on-failure";
      RestartSec = "5s";
      ReadWritePaths = [ downloadDir ];
    };
  };
}
