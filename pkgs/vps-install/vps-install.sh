usage() {
  echo "Usage: vps-install <host> <ssh-target> [--device /dev/vda] [--no-reboot]" >&2
  exit 1
}

[ $# -lt 2 ] && usage

host="$1"
target="$2"
shift 2

disk_device=""
no_reboot=0

while [ $# -gt 0 ]; do
  case "$1" in
    --device)
      [ $# -lt 2 ] && usage
      disk_device="$2"
      shift 2
      ;;
    --no-reboot)
      no_reboot=1
      shift
      ;;
    *)
      usage
      ;;
  esac
done

if [ -z "${SOPS_AGE_KEY:-}" ] && [ -z "${SOPS_AGE_KEY_FILE:-}" ]; then
  export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
fi

tmp="$(mktemp -d)"
manifest="./.secretspec.${host}.$$.toml"
trap 'rm -rf "$tmp" "$manifest"' EXIT

if [ -z "$disk_device" ]; then
  disk_device="$(nix eval --raw ".#nixosConfigurations.${host}.config.my.hardware.ephemeralBtrfs.device")"
fi

echo "==> Building disko image for ${host}"
nix build ".#nixosConfigurations.${host}.config.system.build.diskoImages" -o "$tmp/disko-images"

raw_img=""
for f in "$tmp"/disko-images/*.raw; do
  raw_img="$f"
  break
done
if [ -z "$raw_img" ] || [ ! -f "$raw_img" ]; then
  echo "Error: no .raw image found in $tmp/disko-images" >&2
  exit 1
fi

has_secrets="$(nix eval --json ".#nixosConfigurations.${host}.config.secretspec" --apply 's: (s.enable or false) && (s.secrets != { })')"
if [ "$has_secrets" = "true" ]; then
  echo "==> Exporting secretspec payload for ${host}"
  nix build ".#nixosConfigurations.${host}.config.secretspec.manifestFile" -o "$manifest" >/dev/null
  (
    umask 077
    secretspec export -f "$manifest" -P "$host" --format json > "$tmp/secrets.json"
  )
fi

echo "==> Capturing network configuration from ${target}"
ssh "$target" 'ip -j addr' > "$tmp/addr.json"
ssh "$target" 'ip -j route' > "$tmp/route4.json"
ssh "$target" 'ip -6 -j route' > "$tmp/route6.json"

mkdir -p "$tmp/overlay/live" "$tmp/overlay/root/.ssh"

{
  cat <<'EOF'
#!/bin/sh
set -u
find_dev() {
  target_mac="$1"
  for p in /sys/class/net/*/address; do
    mac="$(cat "$p" 2>/dev/null | tr A-Z a-z)"
    if [ "$mac" = "$target_mac" ]; then
      basename "$(dirname "$p")"
      return 0
    fi
  done
  return 1
}
EOF

  jq -r '
    .[]
    | select(.ifname != "lo" and (.address // "") != "")
    | . as $iface
    | ($iface.addr_info // [] | map(select(.scope == "global"))) as $addrs
    | select(($addrs | length) > 0)
    | "dev=\"$(find_dev " + ($iface.address | ascii_downcase | @sh) + " || echo " + ($iface.ifname | @sh) + ")\"",
      "ip link set \"$dev\" up",
      ($addrs[] |
        if .family == "inet6" then
          "ip -6 addr replace " + (.local + "/" + (.prefixlen | tostring) | @sh) + " dev \"$dev\" nodad"
        else
          "ip addr replace " + (.local + "/" + (.prefixlen | tostring) | @sh) + " dev \"$dev\""
        end
      )
  ' "$tmp/addr.json"

  jq -r --slurpfile addrs "$tmp/addr.json" '
    ($addrs[0] | map({key: .ifname, value: (.address // "" | ascii_downcase)}) | from_entries) as $macs
    | [ .[]
        | select((.dev // "") != "" and (.dev != "lo"))
        | select(
            (.dst == "default")
            or (((.protocol // "") != "kernel") and (((.scope // "") == "link") or (((.flags // []) | index("onlink") != null))))
          )
      ]
    | sort_by(if .dst == "default" then 1 else 0 end)
    | .[]
    | "dev=\"$(find_dev " + (($macs[.dev] // "") | @sh) + " || echo " + (.dev | @sh) + ")\"",
      ("ip route replace " + (.dst | @sh)
        + (if .gateway then " via " + (.gateway | @sh) else "" end)
        + " dev \"$dev\""
        + (if ((.gateway != null and .dst == "default") or ((.flags // []) | index("onlink") != null)) then " onlink" else "" end))
  ' "$tmp/route4.json"

  jq -r --slurpfile addrs "$tmp/addr.json" '
    ($addrs[0] | map({key: .ifname, value: (.address // "" | ascii_downcase)}) | from_entries) as $macs
    | [ .[]
        | select((.dev // "") != "" and (.dev != "lo"))
        | select(
            (.dst == "default")
            or (((.protocol // "") != "kernel") and (((.scope // "") == "link") or (((.flags // []) | index("onlink") != null))))
          )
      ]
    | sort_by(if .dst == "default" then 1 else 0 end)
    | .[]
    | "dev=\"$(find_dev " + (($macs[.dev] // "") | @sh) + " || echo " + (.dev | @sh) + ")\"",
      ("ip -6 route replace " + (.dst | @sh)
        + (if .gateway then " via " + (.gateway | @sh) else "" end)
        + " dev \"$dev\""
        + (if ((.gateway != null and .dst == "default" and (.gateway | ascii_downcase | startswith("fe80:") | not)) or ((.flags // []) | index("onlink") != null)) then " onlink" else "" end))
  ' "$tmp/route6.json"
} > "$tmp/overlay/live/net.sh"
chmod 0755 "$tmp/overlay/live/net.sh"

ssh-keygen -t ed25519 -N "" -f "$tmp/live_key" -q
cp "$tmp/live_key.pub" "$tmp/overlay/root/.ssh/authorized_keys"
chmod 0600 "$tmp/overlay/root/.ssh/authorized_keys"

(
  cd "$tmp/overlay"
  find . | sort | cpio -o -H newc -R 0:0 --quiet
) | zstd -19 -T0 -o "$tmp/overlay.cpio.zst"

cat "$DD_LIVE/initrd.cpio.zst" "$tmp/overlay.cpio.zst" > "$tmp/combined-initrd.cpio.zst"

echo "==> Uploading dd-live and executing kexec on ${target}"
ssh "$target" 'mkdir -p /tmp/dd-live'
scp -q "$DD_LIVE/bzImage" "$tmp/combined-initrd.cpio.zst" "$DD_LIVE/kexec" "${target}:/tmp/dd-live/"
ssh "$target" 'sh -eu' <<'EOF'
chmod +x /tmp/dd-live/kexec
sudo_cmd=""
[ "$(id -u)" -ne 0 ] && sudo_cmd="sudo"
$sudo_cmd /tmp/dd-live/kexec -l /tmp/dd-live/bzImage \
  --initrd=/tmp/dd-live/combined-initrd.cpio.zst \
  --command-line="console=ttyS0,115200 console=tty0"
nohup sh -c "sleep 1; $sudo_cmd /tmp/dd-live/kexec -e" >/dev/null 2>&1 </dev/null &
EOF

live_host="$(ssh -G "$target" | awk '/^hostname / { print $2; exit }')"
live_ssh_opts=(
  -i "$tmp/live_key"
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o ConnectTimeout=5
  -o BatchMode=yes
  -o LogLevel=ERROR
)

echo "==> Waiting for dd-live SSH on root@${live_host}"
ready=0
for _ in $(seq 1 60); do
  if ssh "${live_ssh_opts[@]}" "root@${live_host}" 'true' 2>/dev/null; then
    ready=1
    break
  fi
  sleep 2
done

if [ "$ready" -ne 1 ]; then
  echo "Error: timed out waiting for dd-live on root@${live_host}" >&2
  exit 1
fi

echo "==> Streaming ${host} image to ${disk_device}"
# shellcheck disable=SC2029
zstd -T0 -c "$raw_img" | ssh "${live_ssh_opts[@]}" "root@${live_host}" \
  "set -euo pipefail; zstd -d | dd of=${disk_device} bs=4M && sync"

if [ -f "$tmp/secrets.json" ]; then
  echo "==> Injecting secretspec bootstrap payload into @persist"
  case "$disk_device" in
    *[0-9]) part2="${disk_device}p2" ;;
    *) part2="${disk_device}2" ;;
  esac
  # shellcheck disable=SC2029
  ssh "${live_ssh_opts[@]}" "root@${live_host}" \
    "modprobe btrfs && blockdev --rereadpt ${disk_device} && sleep 1 && mkdir -p /mnt && mount -t btrfs -o subvol=@persist ${part2} /mnt && mkdir -p /mnt/var/lib/secretspec-nix && cat > /mnt/var/lib/secretspec-nix/bootstrap-ingest.json && chmod 0400 /mnt/var/lib/secretspec-nix/bootstrap-ingest.json && sync && umount /mnt" \
    < "$tmp/secrets.json"
fi

if [ "$no_reboot" -eq 0 ]; then
  echo "==> Rebooting ${host} into NixOS"
  ssh "${live_ssh_opts[@]}" "root@${live_host}" 'nohup sh -c "sleep 1; reboot -f" >/dev/null 2>&1 </dev/null &' || true
fi

echo "==> Done! ${host} is ready."
