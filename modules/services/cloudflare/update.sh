#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
tmp=$(mktemp ./ips.json.XXXXXX)
trap 'rm -f "$tmp"' EXIT
curl -fsS https://api.cloudflare.com/client/v4/ips | jq -e '
  select(.success) | .result
  | select([.ipv4_cidrs, .ipv6_cidrs] | all(type == "array" and length > 0))
  | .ipv4_cidrs + .ipv6_cidrs
  | select(all(test("^[0-9a-fA-F:.]+/[0-9]+$")))
' > "$tmp"
chmod 644 "$tmp"
mv "$tmp" ips.json
