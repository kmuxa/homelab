#!/usr/bin/env bash
# Print a signed imgproxy URL.
#   ./imgurl.sh SOURCE [WIDTH] [HEIGHT] [FORMAT]
# SOURCE is an http(s) URL, or a file name inside imgproxy/images/.
# A WIDTH or HEIGHT of 0 keeps the aspect ratio. FORMAT defaults to webp.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
env_value() { sed -n "s/^$1='\{0,1\}\([^']*\)'\{0,1\}$/\1/p" "$DIR/imgproxy/.env" | head -1; }
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
# shellcheck disable=SC2001
hex_bytes() { printf '%b' "$(sed 's/../\\x&/g' <<<"$1")"; }

# sign HEXKEY HEXSALT PATH
sign() { { hex_bytes "$2"; printf '%s' "$3"; } | openssl dgst -sha256 -mac HMAC -macopt "hexkey:$1" -binary | b64url; }

main() {
  [[ $# -ge 1 ]] || { sed -n '2,5p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 1; }
  [[ -f $DIR/imgproxy/.env ]] || { echo "Install imgproxy first." >&2; exit 1; }
  local source=$1 width=${2:-0} height=${3:-0} format=${4:-webp}
  [[ $source == *://* ]] || source="local:///$source"
  local path
  path="/rs:fit:$width:$height/$(printf '%s' "$source" | b64url).$format"
  echo "$(env_value IMGPROXY_URL)/$(sign "$(env_value IMGPROXY_KEY)" "$(env_value IMGPROXY_SALT)" "$path")$path"
}

[[ ${BASH_SOURCE[0]} != "$0" ]] || main "$@"
