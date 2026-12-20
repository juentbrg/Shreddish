#!/usr/bin/env bash
# Plages Cloudflare du Caddyfile (`@cloudflare remote_ip …`) comparées à la liste publiée
# (https://www.cloudflare.com/ips-v4, ips-v6), spec 032 S-20. Code 0 : à jour ; 1 : écart (ligne à jour
# affichée, à recopier dans deploy/Caddyfile.shreddish et dans le Caddyfile du VPS) ; 2 : liste illisible.
# Usage : backend/deploy/check-cloudflare-ips.sh [Caddyfile]
set -euo pipefail

caddyfile=${1:-$(dirname "$0")/Caddyfile.shreddish}
published=$( { curl -fsS --max-time 15 https://www.cloudflare.com/ips-v4 && echo \
  && curl -fsS --max-time 15 https://www.cloudflare.com/ips-v6 && echo; } | tr -d '\r' | grep -v '^$') || {
  echo "liste Cloudflare illisible" >&2
  exit 2
}
current=$(grep -E '^[[:space:]]*@cloudflare remote_ip ' "$caddyfile" | sed 's/.*remote_ip //' | tr ' ' '\n' | grep -v '^$')

if [ "$(printf '%s\n' "$published" | sort)" = "$(printf '%s\n' "$current" | sort)" ]; then
  echo "plages Cloudflare à jour"
  exit 0
fi
echo "plages Cloudflare changées :" >&2
diff <(printf '%s\n' "$current" | sort) <(printf '%s\n' "$published" | sort) >&2 2>/dev/null || true
echo "ligne à jour :" >&2
echo "	@cloudflare remote_ip $(printf '%s\n' "$published" | tr '\n' ' ' | sed 's/ $//')" >&2
exit 1
