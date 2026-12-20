{
  config,
  helpers,
  hostName,
  pkgs,
  ...
}:
let
  notify = {
    onFailure = [ "sync-notify@failure:%N.service" ];
    onSuccess = [ "sync-notify@success:%N.service" ];
  };
in
{
  secretspec.secrets."ntfy/in_pub_token" = {
    description = "ntfy write-only access token for in-* topics";
    providers = [ "sops-ntfy" ];
  };

  systemd.services.twitter-likes = notify;
  systemd.services.pixiv-bookmarks = notify;
  systemd.services."sync-notify@" = helpers.systemd.mkService {
    description = "Notify ntfy of sync status changes (%i)";
    environment.SYNC_EVENT = "%i";
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      User = "sync-notify";
      StateDirectory = "sync-notify";
      LoadCredential = "token:${config.secretspec.secrets."ntfy/in_pub_token".path}";
    };
    script = ''
      job="''${SYNC_EVENT#*:}"
      failed="$STATE_DIRECTORY/$job"
      case "$SYNC_EVENT" in
        success:*)
          test -e "$failed" || exit 0
          message="同步已恢复"
          action=rm
          ;;
        failure:*)
          test ! -e "$failed" || exit 0
          message="同步失败''${MONITOR_SERVICE_RESULT:+ ($MONITOR_SERVICE_RESULT''${MONITOR_EXIT_STATUS:+, $MONITOR_EXIT_STATUS})}"
          action=touch
          ;;
      esac

      printf 'Authorization: Bearer %s\n' "$(<"$CREDENTIALS_DIRECTORY/token")" |
        ${pkgs.curl}/bin/curl -fsS --max-time 15 -o /dev/null -H @- \
          --data-binary "${hostName} $job $message" https://ntfy.diffumist.me/in-job
      "$action" "$failed"
    '';
  };
}
