{
  config,
  helpers,
  pkgs,
  ...
}:
{
  secretspec = {
    secrets.pixiv_refresh_token = {
      description = "Pixiv OAuth refresh token for bookmarked illustrations";
      providers = [ "sops-host" ];
    };
    templates."pixiv.json" = {
      mode = "0400";
      content = builtins.toJSON {
        extractor.pixiv.refresh-token = config.secretspec.placeholder.pixiv_refresh_token;
      };
    };
  };

  systemd.services.pixiv-bookmarks = helpers.systemd.mkService {
    description = "Download bookmarked Pixiv images to Dufs";
    startAt = "hourly";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    environment.XDG_CACHE_HOME = "/var/lib/pixiv-bookmarks";
    path = [ pkgs.gallery-dl ];
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      User = "dufs";
      StateDirectory = [
        "dufs"
        "pixiv-bookmarks"
      ];
      UMask = "0027";
      LoadCredential = "pixiv.json:${config.secretspec.templates."pixiv.json".path}";
    };
    script = ''
      for url in https://www.pixiv.net/bookmark.php 'https://www.pixiv.net/bookmark.php?rest=hide'; do
        # The cursor points backwards. Find the first older work before scanning newest first.
        stop=$(gallery-dl -c "$CREDENTIALS_DIRECTORY/pixiv.json" -o ugoira=false \
          -o cursor=27790630931 --post-range 1 --print 'post:{id}' "$url")
        gallery-dl -c "$CREDENTIALS_DIRECTORY/pixiv.json" -o ugoira=false \
          --post-filter "id != ''${stop:-0} or abort()" \
          --download-archive /var/lib/pixiv-bookmarks/archive.sqlite3 --abort 20 \
          -D /var/lib/dufs/pixiv "$url"
      done
    '';
  };
  systemd.timers.pixiv-bookmarks.timerConfig.Persistent = true;
}
