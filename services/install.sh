#!/usr/bin/env bash
# Install, update or remove the home lab apps on this server.
#   ./install.sh                     pick from a menu (arrows, Space, Enter)
#   ./install.sh dozzle beszel       install the named apps
#   ./install.sh --all | --list | --status
#   ./install.sh --update [app...]   pull newer images and restart
#   ./install.sh --telegram          set up or change Telegram alerts
#   ./install.sh --remove app...     stop and remove containers (data is kept)
# Add --no-serve to skip sharing the web pages over Tailscale.
# Every change rewrites the apps' service manifests (~/.config/services.d),
# which any monitoring tool that reads them uses to check each app.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVE=1
TELEGRAM="$DIR/telegram.env"
# One JSON file per installed app; other installers add their own files here.
SERVICES_D=${SERVICES_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/services.d}
DNS_NAME=""
HOST=$(hostname)
READY_TIMEOUT=${READY_TIMEOUT:-90}   # seconds to wait for an app to be up
DRAGONFLY_DIR=${DRAGONFLY_DIR:-$HOME/apps/dragonfly}   # where Dragonfly is checked out

# name|default|port|RAM (rough)|description|health check URL on the homelab network
# (Dozzle's is on dragonfly-logs: it has no port, Dragonfly serves it at /logs/)
APPS=(
  "adguard-home|on|3000|30-130 MB|Ad blocking DNS for your devices|http://adguard-home:3000/"
  "imgproxy|on|8080|100+ MB|Resize and convert images, local or remote|http://imgproxy:8080/health"
  "beszel|on|8090|~50 MB|Server and container monitoring with history|http://beszel:8090/api/health"
  "dozzle|on|-|~30 MB|Live container logs, in Dragonfly at /logs/|http://dozzle:8080/logs/healthcheck"
  "diun|on|-|~30 MB|Notices new image versions (never updates)|-"
  "backrest|off|9898|~100 MB|Scheduled encrypted backups|http://backrest:9898/"
)
# Apps whose images aren't public yet: only listed once they are installed or
# named, because pulling them needs a "docker login" with access.
PREVIEW=(
  "liezer|off|8484|~10 MB|Recurring tasks: runs your scripts, asks you|http://liezer:8080/health"
)
# Apps that used to be here. They can still be removed with --remove.
LEGACY=(gatus)

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  C_OK=$'\e[32m' C_WARN=$'\e[33m' C_FAIL=$'\e[31m' C_BOLD=$'\e[1m' C_DIM=$'\e[2m' C_REV=$'\e[7m' C_OFF=$'\e[0m'
else
  C_OK="" C_WARN="" C_FAIL="" C_BOLD="" C_DIM="" C_REV="" C_OFF=""
fi
die() { printf '%sError:%s %s\n' "$C_FAIL" "$C_OFF" "$*" >&2; exit 1; }
say() { printf '\n%s== %s ==%s\n' "$C_BOLD" "$*" "$C_OFF"; }
step() { printf '  %s…%s %s\n' "$C_DIM" "$C_OFF" "$*"; }
ok() { printf '  %s✓%s %s\n' "$C_OK" "$C_OFF" "$*"; }
warn() { printf '  %s!%s %s\n' "$C_WARN" "$C_OFF" "$*"; }
bad() { printf '  %s✗%s %s\n' "$C_FAIL" "$C_OFF" "$*"; }

field() { # app index
  local row
  for row in "${APPS[@]}"; do
    [[ ${row%%|*} == "$1" ]] && { cut -d'|' -f"$2" <<<"$row"; return; }
  done
  return 1
}
known()     { field "$1" 1 >/dev/null; }
installed() { [[ -n $(docker ps -aq --filter "label=com.docker.compose.project=$1") ]]; }
compose()   { local app=$1; shift; docker compose --project-directory "$DIR/$app" "$@"; }

# Add KEY=value to an app's .env unless KEY is already there.
set_env() { # app key value
  local file="$DIR/$1/.env"
  [[ -f $file ]] || (umask 077; : >"$file")
  grep -q "^$2=" "$file" || printf "%s='%s'\n" "$2" "$3" >>"$file"
}
# Set KEY=value in an app's .env, replacing any old value.
put_env() { # app key value
  set_env "$1" "$2" "$3"
  local file="$DIR/$1/.env" tmp
  tmp=$(mktemp "$file.XXXXXX")
  { grep -v "^$2=" "$file" || true; printf "%s='%s'\n" "$2" "$3"; } >"$tmp"
  mv "$tmp" "$file"
}
get_env() { # app key
  [[ -f $DIR/$1/.env ]] || return 0
  sed -n "s/^$2='\{0,1\}\([^']*\)'\{0,1\}$/\1/p" "$DIR/$1/.env" | head -1
}

url_of() { # app
  local port; port=$(field "$1" 3)
  if ((SERVE)); then echo "https://$DNS_NAME:$port"; else echo "http://localhost:$port (on the server)"; fi
}
# The app's web page as a plain URL, or nothing if it has none.
web_url() { # app
  local port; port=$(field "$1" 3)
  [[ $port != - ]] || return 0
  if ((SERVE)); then echo "https://$DNS_NAME:$port"; else echo "http://localhost:$port"; fi
}

# The smaller of WANT and the number of CPUs (Docker refuses limits above it).
cpu_limit() { local n; n=$(nproc); echo $(($1 < n ? $1 : n)); }

lan_ip() { ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p'; }
tailscale_ip() { tailscale ip -4 2>/dev/null | sed -n 1p; }
tailscale_up() {
  command -v tailscale >/dev/null && grep -q '"BackendState": *"Running"' <<<"$(tailscale status --json 2>/dev/null)"
}

preflight() {
  [[ $(uname -s) == Linux ]] || die "run this on the server, for example: ssh -t SERVER '~/apps/homelab/services/install.sh'"
  command -v docker >/dev/null || die "Docker is not installed (see docs/guide.md, section Docker)"
  docker info >/dev/null 2>&1 || die "can't reach Docker. Are you in the docker group? If you were just added, log out and back in."
  docker compose version >/dev/null 2>&1 || die "the Docker Compose plugin is missing: sudo apt install docker-compose-plugin"
  command -v openssl >/dev/null || die "openssl is missing: sudo apt install openssl"
  if tailscale_up; then
    DNS_NAME=$(tailscale status --json | sed -n 's/.*"DNSName": *"\([^"]*\)\.".*/\1/p' | sed -n 1p)
  fi
  [[ -n $DNS_NAME ]] || SERVE=0
  TZ_NAME=$(timedatectl show -p Timezone --value 2>/dev/null || echo UTC)
}

publish() { # app
  local port; port=$(field "$1" 3)
  ((SERVE)) && [[ $port != - ]] || return 0
  step "sharing it on your Tailscale network (needs sudo)"
  # Output is left visible on purpose: if HTTPS/Serve is not yet enabled for
  # the tailnet, tailscale prints a link to enable it and waits until you do.
  if sudo tailscale serve --bg --https="$port" "http://127.0.0.1:$port"; then
    ok "shared at https://$DNS_NAME:$port"
  else
    warn "couldn't share it over Tailscale; it still works at http://localhost:$port on the server"
  fi
}

prepare() { # app: create folders, settings and secrets before first start
  local app=$1 d="$DIR/$1"
  # Labels the app with its web page (compose.yaml: svc.url).
  [[ -z $(web_url "$app") ]] || put_env "$app" WEB_URL "$(web_url "$app")"
  case $app in
    adguard-home)
      mkdir -p "$d/work" "$d/conf"
      local ip=""
      if tailscale_up; then
        ip=$(tailscale_ip)
        # Lets DNS bind the Tailscale address at boot, before Tailscale is up.
        echo 'net.ipv4.ip_nonlocal_bind = 1' | sudo tee /etc/sysctl.d/99-homelab.conf >/dev/null
        sudo sysctl -q -p /etc/sysctl.d/99-homelab.conf
        # The server must not depend on its own container for name lookups. It
        # then can't look up Tailscale names either: scripts ask Tailscale for a
        # device's address instead (dev/tailnet.sh).
        sudo tailscale set --accept-dns=false
        step "DNS will answer on the Tailscale address $ip"
      else
        ip=$(lan_ip)
        [[ -n $ip ]] || die "AdGuard Home needs a network address to listen on, and none was found"
        warn "Tailscale is not running, so DNS will answer on the local network address $ip"
        warn "give the server a fixed address (a DHCP reservation in your router) so this keeps working"
      fi
      put_env "$app" DNS_BIND_IP "$ip"
      ;;
    imgproxy)
      mkdir -p "$d/images"
      put_env "$app" CPU_LIMIT "$(cpu_limit 4)"
      set_env "$app" IMGPROXY_KEY "$(openssl rand -hex 32)"
      set_env "$app" IMGPROXY_SALT "$(openssl rand -hex 32)"
      put_env "$app" IMGPROXY_URL "$(web_url "$app")"
      ;;
    beszel)
      mkdir -p "$d/data" "$d/socket" "$d/agent_data"
      set_env "$app" APP_URL "$(web_url "$app")"
      ;;
    dozzle)
      mkdir -p "$d/data"
      # Internal: Dozzle trusts the login headers Dragonfly sends, so only the
      # two of them may be on this network.
      if ! docker network inspect dragonfly-logs >/dev/null 2>&1; then
        docker network create --internal dragonfly-logs >/dev/null
        ok "created the internal Docker network \"dragonfly-logs\""
      fi
      # Older versions shared Dozzle over Tailscale on port 8888.
      if ((SERVE)) && grep -q ':8888' <<<"$(tailscale serve status 2>/dev/null)"; then
        step "no longer sharing Dozzle's old port 8888 over Tailscale (needs sudo)"
        sudo tailscale serve --https=8888 off >/dev/null 2>&1 || warn "couldn't; run: sudo tailscale serve --https=8888 off"
      fi
      ;;
    diun)
      mkdir -p "$d/data"
      if [[ -f $TELEGRAM ]]; then
        put_env diun DIUN_NOTIF_TELEGRAM_TOKEN "$(telegram_value TOKEN)"
        put_env diun DIUN_NOTIF_TELEGRAM_CHATIDS "$(telegram_value CHAT_ID)"
      fi
      ;;
    backrest)
      mkdir -p "$d/data" "$d/config" "$d/cache" "$d/tmp"
      set_env "$app" TZ "$TZ_NAME"
      put_env "$app" CPU_LIMIT "$(cpu_limit 2)"
      put_env "$app" BACKREST_HOST "$HOST"
      ;;
    liezer)
      # Its passwords and receipts are in data: for your eyes only.
      (umask 077; mkdir -p "$d/data" "$d/tasks")
      set_env "$app" LIEZER_KEY "$(openssl rand -hex 32)"
      set_env "$app" LIEZER_RUNNER_TOKEN "$(openssl rand -hex 32)"
      set_env "$app" LIEZER_SETUP_CODE "$(openssl rand -hex 8)"
      set_env "$app" TZ "$TZ_NAME"
      put_env "$app" LIEZER_UID "$(id -u)"
      put_env "$app" LIEZER_GID "$(id -g)"
      if [[ -f $TELEGRAM ]]; then
        put_env "$app" TELEGRAM_TOKEN "$(telegram_value TOKEN)"
        put_env "$app" TELEGRAM_CHAT_ID "$(telegram_value CHAT_ID)"
      fi
      ;;
  esac
}

telegram_value() { sed -n "s/^$1=//p" "$TELEGRAM"; }

# Call the Telegram API. The token goes through stdin so it is not in "ps".
telegram_api() { # token method [curl args...]
  local token=$1 method=$2
  shift 2
  printf 'url = "https://api.telegram.org/bot%s/%s"\n' "$token" "$method" | curl -sS -m 20 -K - "$@"
}

telegram_setup() {
  [[ -t 0 ]] || return 0
  say "Telegram alerts (optional)"
  cat <<'MSG'
In Telegram, message @BotFather, send /newbot and copy the token it gives you.
(Press Enter to skip; run "./install.sh --telegram" later.)
MSG
  local token chat="" reply bot
  read -rsp "Bot token (hidden): " token || return 0
  echo
  [[ -n $token ]] || { step "skipped"; return 0; }
  [[ $token =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || { warn "that doesn't look like a bot token; skipped"; return 0; }
  reply=$(telegram_api "$token" getMe) || reply=""
  [[ $reply == *'"ok":true'* ]] || { warn "Telegram rejected the token; skipped"; return 0; }
  bot=$(grep -o '"username":"[^"]*"' <<<"$reply" | head -1 | cut -d'"' -f4) || true
  printf '\nIn the Telegram app (not here), open %s, press Start or send it any message.\n' \
    "${bot:+https://t.me/$bot}${bot:-your new bot}"
  printf 'Waiting up to a minute for it (Ctrl-C to stop)'
  # Long polling: each call waits up to 15 seconds for a message to arrive.
  for _ in 1 2 3 4; do
    reply=$(telegram_api "$token" getUpdates -m 25 --data timeout=15) || reply=""
    chat=$(grep -o '"chat":{"id":-\?[0-9]*' <<<"$reply" | tail -1 | grep -o -- '-\?[0-9]*$') || true
    [[ -z $chat && $reply == *'"ok":true'* ]] || break
    printf '.'
  done
  echo
  if [[ -z $chat ]]; then
    if [[ $reply == *'"ok":false'* ]]; then
      warn "Telegram said: $(grep -o '"description":"[^"]*"' <<<"$reply" | cut -d'"' -f4)"
    fi
    warn 'no message reached the bot. Run "./install.sh --telegram" to try again.'
    return 0
  fi
  reply=$(telegram_api "$token" sendMessage --data-urlencode "chat_id=$chat" \
    --data-urlencode "text=$HOST: Telegram alerts are connected") || reply=""
  [[ $reply == *'"ok":true'* ]] || { warn "the test message failed; skipped"; return 0; }
  (umask 077; printf 'TOKEN=%s\nCHAT_ID=%s\n' "$token" "$chat" >"$TELEGRAM")
  ok "test message sent; check Telegram"
}

# JSON string, quoted and escaped.
json_str() { local s=${1//\\/\\\\}; s=${s//\"/\\\"}; printf '"%s"' "$s"; }

# Service manifests: one JSON file per installed app in $SERVICES_D, with its
# web page and its health check (reachable from containers on the "homelab"
# Docker network). Rewritten after every install, update and remove, so a new
# app is watched without any further step; a removed app's file goes. Files of
# other installers in the folder are never touched. They hold no secrets.
write_manifests() {
  local row name def port ram desc health role network extra file tmp body
  mkdir -p "$SERVICES_D"
  rm -f "$DIR/monitoring.json" # the single inventory file older versions wrote
  for row in "${APPS[@]}"; do
    IFS='|' read -r name def port ram desc health <<<"$row"
    file="$SERVICES_D/$name.json"
    if ! installed "$name"; then
      rm -f "${SERVICES_D:?}/${name:?}.json"
      continue
    fi
    [[ $health != - ]] || health=""
    network=homelab
    case $name in
      beszel) role=metrics ;;
      dozzle) role=logs network=dragonfly-logs ;;
      *) role="" ;;
    esac
    extra=${role:+, \"role\": \"$role\"}
    # What Dragonfly shows on its card, from imgproxy's own counters.
    if [[ $name == imgproxy ]]; then
      extra+=', "stats": {"type": "prometheus", "url": "http://imgproxy:8081/metrics", "items": ['
      extra+='{"label": "requests", "metric": "requests_total"}, {"label": "errors", "metric": "errors_total", "bad": true}, '
      extra+='{"label": "in progress", "metric": "images_in_progress"}]}'
    fi
    if [[ $name == liezer ]]; then
      extra+=', "stats": {"type": "json", "url": "http://liezer:8081/stats", "items": ['
      extra+='{"label": "need you", "path": "needs_you", "bad": true}, {"label": "running", "path": "running"}, '
      extra+='{"label": "close soon", "path": "closing"}]}'
    fi
    body=$(printf '{"schema": 1, "id": %s, "description": %s, "url": %s, "healthUrl": %s, "network": "%s"%s}' \
      "$(json_str "$name")" "$(json_str "$desc")" "$(json_str "$(web_url "$name")")" "$(json_str "$health")" "$network" "$extra")
    [[ -f $file && $(<"$file") == "$body" ]] && continue
    tmp=$(mktemp "$file.XXXXXX")
    printf '%s\n' "$body" >"$tmp"
    chmod 644 "$tmp"
    mv "$tmp" "$file"
  done
}

# Wait until every container of the app is running, and healthy if it has a
# health check. Prints the logs if it doesn't get there.
wait_ready() { # app
  local app=$1 deadline=$((SECONDS + READY_TIMEOUT)) rows pending line
  step "waiting for it to start (up to ${READY_TIMEOUT}s)"
  while :; do
    rows=$(docker ps -a --filter "label=com.docker.compose.project=$app" --format '{{.Names}} {{.State}} {{.Status}}')
    pending=$(awk '$2 != "running" || /\(health: starting\)/ || /\(unhealthy\)/' <<<"$rows")
    if [[ -n $rows && -z $pending ]]; then
      return 0
    fi
    if ((SECONDS >= deadline)) || grep -q '(unhealthy)\|restarting\|exited\|dead' <<<"$pending"; then
      bad "not ready:"
      while IFS= read -r line; do printf '      %s\n' "$line"; done <<<"$pending"
      printf '    %slast log lines:%s\n' "$C_DIM" "$C_OFF"
      compose "$app" logs --tail 15 2>&1 | sed 's/^/      /'
      return 1
    fi
    sleep 2
  done
}

# Apps in PREVIEW have private images. If Docker can't read them, find a GitHub
# login that can: one of gh's on this server, used for this run only, or a token
# you paste, which Docker keeps.
is_preview() { local row; for row in "${PREVIEW[@]}"; do [[ ${row%%|*} != "$1" ]] || return 0; done; return 1; }
image_access() { # app
  is_preview "$1" || return 0
  local image dir token tmp
  image=$(compose "$1" config --images | sed -n 1p)
  docker manifest inspect "$image" >/dev/null 2>&1 && return 0
  step "its images are private: looking for a GitHub login that can read them"
  tmp=$(mktemp -d)
  # Docker looks for its plugins next to its settings.
  [[ ! -d ${DOCKER_CONFIG:-$HOME/.docker}/cli-plugins ]] || ln -s "$(readlink -f "${DOCKER_CONFIG:-$HOME/.docker}/cli-plugins")" "$tmp/cli-plugins"
  if command -v gh >/dev/null; then
    for dir in "${GH_CONFIG_DIR:-$HOME/.config/gh}" "$HOME"/.config/gh-*/; do
      [[ -d $dir ]] || continue
      token=$(GH_CONFIG_DIR=${dir%/} gh auth token 2>/dev/null) || continue
      if DOCKER_CONFIG=$tmp docker login ghcr.io -u token --password-stdin <<<"$token" >/dev/null 2>&1 &&
        DOCKER_CONFIG=$tmp docker manifest inspect "$image" >/dev/null 2>&1; then
        export DOCKER_CONFIG=$tmp
        trap 'rm -rf "$DOCKER_CONFIG"' EXIT
        ok "using this server's GitHub login"
        return 0
      fi
    done
  fi
  rm -rf "$tmp"
  if [[ -t 0 ]]; then
    cat <<'MSG'
  1. Open https://github.com/settings/tokens/new?scopes=read:packages&description=homelab
     signed in to a GitHub account that may use this app, and press "Generate token".
  2. Copy the token and paste it here. Docker keeps it for updates.
MSG
    read -rsp "  Token (hidden, Enter to stop): " token || token=""
    echo
    if [[ -n $token ]] && docker login ghcr.io -u token --password-stdin <<<"$token" >/dev/null 2>&1 &&
      docker manifest inspect "$image" >/dev/null 2>&1; then
      ok "that works"
      return 0
    fi
  fi
  bad "$1 isn't public yet, and there is no GitHub login here that can read its images"
  return 1
}

FAILED=()
install_app() { # app index total
  say "[$2/$3] $1"
  step "preparing settings and folders"
  prepare "$1"
  image_access "$1" || { FAILED+=("$1"); return 0; }
  step "pulling the image and starting"
  if ! compose "$1" up -d --remove-orphans --quiet-pull; then
    bad "docker compose couldn't start it (see the error above)"
    FAILED+=("$1")
    return 0
  fi
  if wait_ready "$1"; then
    ok "running"
    publish "$1"
  else
    FAILED+=("$1")
  fi
}

beszel_agent() {
  [[ -n $(get_env beszel KEY) ]] && return 0
  say "Beszel agent"
  cat <<MSG
1. Open $(url_of beszel) and create your account.
2. Click "Add System", choose Docker, and set Host / IP to: /beszel_socket/beszel.sock
3. Copy the public key and the token shown there, paste them below, then save the system.
(Press Enter to skip and run "./install.sh beszel" later.)
MSG
  [[ -t 0 ]] || return 0
  local key token
  read -rp "Public key: " key
  [[ -n $key ]] || return 0
  read -rp "Token: " token
  [[ $key == ssh-* && $key != *\'* && $token != *\'* ]] || { warn "that doesn't look like a key; skipped"; return 0; }
  set_env beszel KEY "$key"
  set_env beszel TOKEN "$token"
  set_env beszel COMPOSE_PROFILES agent
  compose beszel up -d
  wait_ready beszel && ok "agent running"
}

next_steps() {
  say "Summary"
  local app port
  for app in "$@"; do
    port=$(field "$app" 3)
    if [[ " ${FAILED[*]} " == *" $app "* ]]; then
      bad "$(printf '%-13s failed: see the messages above' "$app")"
    elif [[ $port == - ]]; then
      ok "$(printf '%-13s running (no web page)' "$app")"
    else
      ok "$(printf '%-13s %s' "$app" "$(url_of "$app")")"
    fi
  done
  ((SERVE)) || printf '\n%sTo open a page from your computer: ssh -L PORT:localhost:PORT SERVER, then http://localhost:PORT%s\n' "$C_DIM" "$C_OFF"
  for app in "$@"; do
    [[ " ${FAILED[*]} " != *" $app "* ]] || continue
    case $app in
      adguard-home)
        local dns_ip; dns_ip=$(get_env adguard-home DNS_BIND_IP)
        cat <<MSG

AdGuard Home, finish by hand:
  1. Open the page above. In the setup wizard set the web interface port to 3000
     (not the suggested 80) and leave the DNS port at 53.
MSG
        if tailscale_up && [[ $dns_ip == "$(tailscale_ip)" ]]; then
          printf '  2. At https://login.tailscale.com/admin/dns add %s as a custom nameserver\n     and turn on "Override local DNS".\n' "$dns_ip"
        else
          printf '  2. In your router, set the DNS server handed out by DHCP to %s.\n' "$dns_ip"
        fi
        ;;
      dozzle) printf '\nDozzle: open it from Dragonfly, at <your Dragonfly address>/logs/ or the Logs links on its Apps page.\n  Run %s/install.sh once, so Dragonfly finds it (set DRAGONFLY_DIR if Dragonfly is elsewhere).\n' "$DRAGONFLY_DIR" ;;
      imgproxy) printf '\nimgproxy: put local files in %s, then run %s/imgurl.sh photo.jpg 400\n' "$DIR/imgproxy/images" "$DIR" ;;
      backrest) printf '\nBackrest: back up /userdata to another machine; a copy on this disk is not a backup.\n' ;;
      liezer)
        cat <<MSG

Liezer, finish in your browser:
  1. Open the page above and make your login with this setup code: $(get_env liezer LIEZER_SETUP_CODE)
  2. Under Settings, set up AI. The page shows how; the free plan is enough to start.
  3. Under Tasks, open Jobs or Digest and add an account.
  Keep a copy of LIEZER_KEY (in $DIR/liezer/.env) somewhere else: backups need it.
MSG
        ;;
    esac
  done
  if [[ -f $TELEGRAM ]]; then
    print_shoutrrr
  else
    printf '\nNo Telegram alerts yet (optional): ./install.sh --telegram\n'
  fi
  command -v homelab-status >/dev/null && printf '\nCheck everything any time with: homelab-status\n'
  printf '\n%sService manifests for monitoring: %s%s\n' "$C_DIM" "$SERVICES_D" "$C_OFF"
  legacy_notice
  ((${#FAILED[@]} == 0))
}

install_apps() {
  (($#)) || { echo "Nothing selected."; return 0; }
  local app want_alerts=0 i=0 total=$#
  for app in "$@"; do
    case $app in
      diun | beszel | backrest | liezer) want_alerts=1 ;;
    esac
  done
  if ((want_alerts)) && [[ ! -f $TELEGRAM ]]; then telegram_setup; fi
  if ! docker network inspect homelab >/dev/null 2>&1; then
    docker network create homelab >/dev/null
    ok "created the shared Docker network \"homelab\""
  fi
  for app in "$@"; do
    i=$((i + 1))
    install_app "$app" "$i" "$total"
  done
  write_manifests
  for app in "$@"; do
    [[ $app != beszel ]] || [[ " ${FAILED[*]} " == *" beszel "* ]] || beszel_agent
  done
  next_steps "$@"
}

# Point out apps from older versions of this script that are still running.
legacy_notice() {
  local app
  for app in "${LEGACY[@]}"; do
    installed "$app" || continue
    printf '\n%s%s is no longer part of the home lab (uptime checks belong to a separate monitoring tool).%s\n' "$C_WARN" "$app" "$C_OFF"
    printf 'Remove it with: ./install.sh --remove %s\n' "$app"
  done
}
is_legacy() { [[ " ${LEGACY[*]} " == *" $1 "* ]]; }

# Apply new Telegram settings to whatever is already installed.
change_telegram() {
  [[ -t 0 ]] || die "run this from a terminal (ssh -t)"
  telegram_setup
  [[ -f $TELEGRAM ]] || return 0
  local app
  for app in diun liezer; do
    if installed "$app"; then prepare "$app"; compose "$app" up -d; ok "$app updated"; fi
  done
  print_shoutrrr
}

# Beszel and Backrest keep their settings in their own databases, so their
# Telegram alerts are a manual step. Print exactly where each value goes.
print_shoutrrr() {
  [[ -f $TELEGRAM ]] || return 0
  installed beszel || installed backrest || return 0
  local token chat link
  token=$(telegram_value TOKEN) chat=$(telegram_value CHAT_ID)
  link="telegram://$token@telegram?chats=$chat"
  printf '\n%sTelegram alerts, one manual step per app%s (Diun and Liezer are already done)\n' "$C_BOLD" "$C_OFF"
  if installed beszel; then
    cat <<MSG
  Beszel, $(url_of beszel)
    1. Settings > Notifications > Add URL, paste the link below, Save, Test.
    2. On the All Systems page, click the bell next to $HOST and pick alerts
       (Status, CPU, Memory, Disk, ...).
MSG
  fi
  if installed backrest; then
    cat <<MSG
  Backrest, $(url_of backrest)
    Edit your plan (and repo) > Hooks > Add hook. Choose Telegram if listed
    (bot token and chat ID below), else Shoutrrr (paste the link). Tick
    "any error" and "snapshot error", then Save.
MSG
  fi
  printf '  Bot token: %s\n  Chat ID:   %s\n  Link:      %s\n' "$token" "$chat" "$link"
  printf '  %sThese contain your bot token; keep them private. They are saved in %s%s\n' "$C_DIM" "$TELEGRAM" "$C_OFF"
}

list_apps() {
  local row name def port ram desc mark
  for row in "${APPS[@]}"; do
    IFS='|' read -r name def port ram desc _ <<<"$row"
    mark=""; installed "$name" && mark="${C_OK}(installed)${C_OFF}"
    printf '  %-13s default %-3s  %-10s  %s %s\n' "$name" "$def" "$ram" "$desc" "$mark"
  done
}

show_status() {
  if command -v homelab-status >/dev/null; then
    homelab-status --section docker --section services || true
  else
    docker ps -a --format 'table {{.Label "com.docker.compose.project"}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}'
  fi
}

# One key press as a word: up, down, space, enter, all, none, quit or other.
read_key() {
  local k="" rest=""
  IFS= read -rsn1 k || { echo quit; return; }
  case $k in
    $'\e')
      IFS= read -rsn2 -t 0.05 rest || true
      case $rest in
        '[A' | OA) echo up ;;
        '[B' | OB) echo down ;;
        '') echo quit ;;
        *) echo other ;;
      esac
      ;;
    '') echo enter ;;
    ' ') echo space ;;
    k | K) echo up ;;
    j | J) echo down ;;
    a | A) echo all ;;
    n | N) echo none ;;
    q | Q) echo quit ;;
    *) echo other ;;
  esac
}

# Checklist: Up/Down (or k/j) to move, Space to tick, Enter to install.
menu() {
  [[ -t 0 && -t 1 ]] || die "no terminal for the menu: name the apps instead (see --help), or use ssh -t"
  local i cur=0 key name def port ram desc row box mark count cols lines=0
  local -a on=() inst=()
  for i in "${!APPS[@]}"; do
    IFS='|' read -r name def _ <<<"${APPS[$i]}"
    inst[i]=0; installed "$name" && inst[i]=1
    on[i]=0; [[ $def == on || ${inst[$i]} == 1 ]] && on[i]=1
  done
  cols=$(tput cols 2>/dev/null || echo 80)
  ((cols > 20)) || cols=80
  # Each line clears itself; the cursor goes back up to redraw in place.
  line() { printf '\r\e[2K%s\n' "$1"; lines=$((lines + 1)); }
  printf '\e[?25l'
  trap 'printf "\e[?25h"' EXIT
  printf '\n'
  while :; do
    ((lines == 0)) || printf '\e[%dA' "$lines"
    lines=0
    line "${C_BOLD}Choose the apps to install${C_OFF}"
    line ""
    count=0
    for i in "${!APPS[@]}"; do
      IFS='|' read -r name def port ram desc _ <<<"${APPS[$i]}"
      ((on[i])) && count=$((count + 1))
      box="[ ]"; ((on[i])) && box="[${C_OK}x${C_OFF}]"
      mark=""; ((inst[i])) && mark=" (installed)"
      # Shorten the description, not the "(installed)" mark, to fit the width.
      row=$(printf '%-13s %-10s ' "$name" "$ram")
      desc=${desc:0:cols-9-${#row}-${#mark}}
      row+="$desc$mark"
      if ((i == cur)); then
        line " ${C_BOLD}>${C_OFF} $box ${C_REV}${row}${C_OFF}"
      else
        line "   $box $row"
      fi
    done
    line ""
    line "  $count selected (unticked installed apps are kept)"
    line "  ${C_DIM}Up/Down, Space: tick, a/n: all/none, Enter: go, q: quit${C_OFF}"
    key=$(read_key)
    case $key in
      up) cur=$(((cur + ${#APPS[@]} - 1) % ${#APPS[@]})) ;;
      down) cur=$(((cur + 1) % ${#APPS[@]})) ;;
      space) on[cur]=$((1 - on[cur])) ;;
      all) for i in "${!APPS[@]}"; do on[i]=1; done ;;
      none) for i in "${!APPS[@]}"; do on[i]=0; done ;;
      enter) break ;;
      quit) printf '\e[?25h'; trap - EXIT; echo "Nothing installed."; exit 0 ;;
    esac
  done
  printf '\e[?25h'
  trap - EXIT
  local -a picked=()
  for i in "${!APPS[@]}"; do
    [[ ${on[$i]} == 1 ]] && picked+=("${APPS[$i]%%|*}")
  done
  install_apps ${picked[@]+"${picked[@]}"}
}

update_apps() {
  local app
  for app in "$@"; do
    installed "$app" || continue
    say "$app"
    image_access "$app" || { FAILED+=("$app"); continue; }
    step "pulling newer images"
    compose "$app" pull --quiet
    prepare "$app"
    compose "$app" up -d --remove-orphans
    if wait_ready "$app"; then ok "up to date and running"; else FAILED+=("$app"); fi
  done
  write_manifests
  step "removing old images"
  docker image prune -f >/dev/null
  ((${#FAILED[@]} == 0)) || die "these didn't come back up: ${FAILED[*]}"
}

remove_apps() {
  local app port
  for app in "$@"; do
    say "$app"
    [[ $app == adguard-home ]] && warn "first point your devices (Tailscale DNS or router) away from it, or they lose DNS"
    if [[ -t 0 ]]; then
      local answer; read -rp "Remove $app? Its data stays in $DIR/$app [y/N] " answer
      [[ $answer == [yY] ]] || { step "kept"; continue; }
    fi
    if is_legacy "$app"; then
      # Its compose.yaml may be gone, so stop it by project name.
      docker compose -p "$app" down
      [[ $app == gatus ]] && port=8882
    else
      # By project name if its .env is gone: compose.yaml doesn't load without it.
      compose "$app" down 2>/dev/null || (cd "$DIR" && docker compose -p "$app" down)
      port=$(field "$app" 3)
    fi
    if ((SERVE)) && [[ $port != - ]]; then sudo tailscale serve --https="$port" off >/dev/null 2>&1 || true; fi
    ok "removed (data kept in $DIR/$app)"
    if [[ $app == adguard-home ]] && tailscale_up; then
      step "this server still ignores Tailscale's DNS; to use it again: sudo tailscale set --accept-dns=true"
    fi
  done
  write_manifests
}

main() {
  local action=install a
  local -a args=() all=()
  for a in "$@"; do
    case $a in
      --no-serve) SERVE=0 ;;
      --all) action=all ;;
      --list) action=list ;;
      --status) action=status ;;
      --update) action=update ;;
      --remove) action=remove ;;
      --telegram) action=telegram ;;
      -h | --help) sed -n '2,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; return 0 ;;
      -*) die "unknown option $a (see --help)" ;;
      *) args+=("$a") ;;
    esac
  done
  for a in "${PREVIEW[@]}"; do
    if [[ " ${args[*]-} " == *" ${a%%|*} "* ]] || installed "${a%%|*}" 2>/dev/null; then APPS+=("$a"); fi
  done
  for a in ${args[@]+"${args[@]}"}; do
    known "$a" || { [[ $action == remove ]] && is_legacy "$a"; } || die "unknown app '$a' (see --list)"
  done
  for a in "${APPS[@]}"; do all+=("${a%%|*}"); done

  preflight
  if [[ $action == install || $action == all ]]; then
    if ((SERVE)); then
      printf '%sWeb pages will be shared with your Tailscale devices at https://%s:PORT%s\n' "$C_DIM" "$DNS_NAME" "$C_OFF"
    else
      printf '%sTailscale is not in use: web pages listen on this server only (127.0.0.1).%s\n' "$C_DIM" "$C_OFF"
    fi
  fi
  case $action in
    list) list_apps; legacy_notice ;;
    status) show_status ;;
    all) install_apps "${all[@]}" ;;
    telegram) change_telegram ;;
    update)
      ((${#args[@]})) || args=("${all[@]}")
      update_apps "${args[@]}"
      ;;
    remove)
      ((${#args[@]})) || die "name the apps to remove"
      remove_apps "${args[@]}"
      ;;
    install)
      if ((${#args[@]})); then install_apps "${args[@]}"; else menu; fi
      ;;
  esac
}

main "$@"
