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
    providers.sops-ntfy = "sops:../nixos-secrets/profiles/common/secrets/ntfy.yaml";
    secrets = {
      "ntfy/in_pub_token" = {
        description = "ntfy write-only access token for in-* topics";
        providers = [ "sops-ntfy" ];
      };
      abuseipdb_api_key = {
        description = "AbuseIPDB API v2 key";
        providers = [ "sops-host" ];
      };
      ipapi_api_key = {
        description = "ipapi.is API key";
        providers = [ "sops-host" ];
      };
      scamalytics_api_key = {
        description = "Scamalytics API v3 key";
        providers = [ "sops-host" ];
      };
      scamalytics_api_url = {
        description = "Scamalytics API v3 base URL";
        providers = [ "sops-host" ];
      };
      ipregistry_api_key = {
        description = "Ipregistry API key";
        providers = [ "sops-host" ];
      };
    };
  };
  systemd.services.ip-reputation = {
    description = "Check public IPv4 reputation";
    startAt = "*-*-01/5 08:00:00 Asia/Shanghai";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      LoadCredential = [
        "ntfy_token:${config.secretspec.secrets."ntfy/in_pub_token".path}"
        "abuseipdb_api_key:${config.secretspec.secrets.abuseipdb_api_key.path}"
        "ipapi_api_key:${config.secretspec.secrets.ipapi_api_key.path}"
        "scamalytics_api_key:${config.secretspec.secrets.scamalytics_api_key.path}"
        "scamalytics_api_url:${config.secretspec.secrets.scamalytics_api_url.path}"
        "ipregistry_api_key:${config.secretspec.secrets.ipregistry_api_key.path}"
      ];
    };
    path = with pkgs; [
      curl
      iproute2
      jq
    ];
    script = ''
      set -eo pipefail
      ip=$(ip -j -4 route get 1.1.1.1 | jq -er '.[0].prefsrc')
      abuseipdb_key=$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/abuseipdb_api_key")
      ipapi_key=$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/ipapi_api_key")
      scamalytics_key=$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/scamalytics_api_key")
      scamalytics_url=$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/scamalytics_api_url")
      ipregistry_key=$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/ipregistry_api_key")

      status=0
      alerts=()
      run_check() {
        local source=$1 rule=$2
        shift 2
        if result=$(curl -4fsS --max-time 20 "$@" | jq -er "$rule | @tsv"); then
          IFS=$'\t' read -r score notify <<< "$result"
          echo "ip=$ip source=$source score=$score"
          if [[ $notify == true ]]; then
            alerts+=("$source $score")
          fi
          return
        fi
        echo "ip=$ip source=$source query failed" >&2
        status=1
      }

      run_check abuseipdb '.data.abuseConfidenceScore | numbers | [., . >= 25]' \
        -K - <<EOF
      url = "https://api.abuseipdb.com/api/v2/check?ipAddress=$ip&maxAgeInDays=90"
      header = "Key: $abuseipdb_key"
      header = "Accept: application/json"
      EOF

      run_check scamalytics 'select(.scamalytics.status == "ok") | .scamalytics.scamalytics_score | numbers | [., . >= 20]' \
        -K - <<EOF
      url = "$scamalytics_url?key=$scamalytics_key&ip=$ip"
      EOF

      run_check ipapi '.company.abuser_score | strings | ["网段 \(.)", test(" \\((Elevated|High|Very High)\\)$")]' \
        -K - <<EOF
      url = "https://api.ipapi.is/?q=$ip&key=$ipapi_key"
      EOF

      run_check ipregistry '.security | objects | {attacker:50,abuser:40,tor_exit:35,residential_proxy:30,tor:25,proxy:25,vpn:20,relay:10,cloud_provider:10,bogon:5} as $w | [to_entries[] | select(.value == true) | (.key | sub("^is_"; "")) | select($w[.])] as $hits | ([($hits | map($w[.]) | add // 0), 100] | min) as $s | [if ($hits | length) == 0 then "0" else "\($s) (\($hits | join(",")))" end, $s >= 20]' \
        -K - <<EOF
      url = "https://api.ipregistry.co/$ip"
      header = "Authorization: ApiKey $ipregistry_key"
      EOF

      if (( ''${#alerts[@]} )); then
        body=$(printf '%s\n' "${config.networking.hostName}" "''${alerts[@]}")
        token=$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/ntfy_token")
        jq -n --arg body "$body" \
          '{topic: "in-net", priority: 2, tags: ["ip-reputation"], title: "raksmart-nyc IP 信誉风险", message: $body}' |
          curl -fsS --max-time 20 -H "Authorization: Bearer $token" --json @- https://ntfy.diffumist.me |
          jq -e '.id != null' >/dev/null
      fi
      exit "$status"
    '';
  };
  systemd.timers.ip-reputation.timerConfig.Persistent = true;
}
