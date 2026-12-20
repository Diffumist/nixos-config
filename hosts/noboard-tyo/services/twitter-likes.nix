{
  config,
  helpers,
  pkgs,
  ...
}:
let
  stitchSplits = pkgs.writers.writePython3Bin "stitch-twitter-splits" {
    libraries = [ pkgs.python3Packages.pillow ];
    flakeIgnore = [
      "E203"
      "E501"
    ];
  } (builtins.readFile ./stitch-twitter-splits.py);
in
{
  secretspec.secrets.twitter_cookies = {
    description = "X session cookies for syncing diffumist's liked photos";
    providers = [ "sops-host" ];
  };

  systemd.services.twitter-likes = helpers.systemd.mkService {
    description = "Download photos from X likes to Dufs";
    startAt = "hourly";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      User = "dufs";
      StateDirectory = [
        "dufs"
        "twitter-likes"
      ];
      UMask = "0027";
      LoadCredential = "cookies.txt:${config.secretspec.secrets.twitter_cookies.path}";
    };
    script = ''
      ${pkgs.gallery-dl}/bin/gallery-dl \
        --cookies "$CREDENTIALS_DIRECTORY/cookies.txt" -o cookies-update=false \
        --download-archive /var/lib/twitter-likes/archive.sqlite3 --abort 20 \
        --filter "type == 'photo'" \
        -P python -O event=post-after -O 'expression=tweet_id == 1760180840070631652 and abort()' \
        -D /var/lib/dufs/twitter -f '{author[name]}_{tweet_id}_{num}of{count}.{extension}' \
        https://x.com/diffumist/likes
      ${stitchSplits}/bin/stitch-twitter-splits \
        --stamp /var/lib/twitter-likes/stitch.stamp \
        /var/lib/dufs/twitter
    '';
  };
  systemd.timers.twitter-likes.timerConfig.Persistent = true;
}
