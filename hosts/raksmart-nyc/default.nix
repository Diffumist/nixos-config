{ config, pkgs, ... }:
{
  my.hardware.ephemeralBtrfs.device = "/dev/vda";
  my.hardware.ephemeralBtrfs.firmware = "uefi";

  my.networking.static = {
    enable = true;
    macAddress = "52:54:1f:ea:f7:63";
    ipv4.prefixLength = 24;
    dns = [
      "1.1.1.1"
      "8.8.8.8"
    ];
  };

  my.services.sing-box = {
    enable = true;
    domain = "luminous-observer-embassy-untaxed.503418.xyz";
  };

  secretspec = {
    enable = true;
    secrets.bark_device_key = {
      description = "Bark push notification device key";
      providers = [ "sops-host" ];
    };
  };
  systemd.services.ip-reputation = {
    description = "Check public IPv4 reputation";
    startAt = "*-*-* 04:00:00 Asia/Shanghai";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      LoadCredential = "bark_device_key:${config.secretspec.secrets.bark_device_key.path}";
    };
    path = with pkgs; [
      curl
      iproute2
      jq
    ];
    script = ''
      set -eo pipefail
      ip=$(ip -j -4 route get 1.1.1.1 | jq -er '.[0].prefsrc')
      status=0
      alerts=()
      while read -r source rule; do
        if result=$(curl -4fsS --max-time 20 "https://ipinfo.check.place/$ip?db=$source" | jq -er "$rule | @tsv"); then
          IFS=$'\t' read -r score notify <<< "$result"
          echo "ip=$ip source=$source score=$score"
          if [[ $notify == true ]]; then
            alerts+=("$source $score")
          fi
        else
          echo "ip=$ip source=$source query failed" >&2
          status=1
        fi
      done <<'SOURCES'
      abuseipdb .data.abuseConfidenceScore | numbers | [., . >= 25]
      scamalytics .scamalytics.scamalytics_score | numbers | [., . >= 20]
      ip2location .fraud_score | numbers | [., . >= 33]
      ipapi .company.abuser_score | strings | ["网段 \(.)", test(" \\((Elevated|High|Very High)\\)$")]
      SOURCES
      if (( ''${#alerts[@]} )); then
        body=$(printf '%s\n' "${config.networking.hostName}" "''${alerts[@]}")
        jq -n --rawfile key "$CREDENTIALS_DIRECTORY/bark_device_key" --arg body "$body" \
          '{device_key: ($key | rtrimstr("\n")), level: "passive", title: "raksmart-nyc IP 信誉风险", body: $body}' |
          curl -fsS --max-time 20 --json @- https://bark.diffumist.me/push |
          jq -e '.code == 200' >/dev/null
      fi
      exit "$status"
    '';
  };
  systemd.timers.ip-reputation.timerConfig.Persistent = true;
}
