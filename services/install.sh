#!/usr/bin/env bash
# Install, update or remove the home lab apps on this server.
#   ./install.sh                     pick from a menu
#   ./install.sh dozzle beszel       install the named apps
#   ./install.sh --all | --list | --status
#   ./install.sh --update [app...]   pull newer images and restart
#   ./install.sh --telegram          set up or change Telegram alerts
#   ./install.sh --remove app...     stop and remove containers (data is kept)
# Add --no-serve to skip sharing the web pages over Tailscale.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVE=1
TELEGRAM="$DIR/telegram.env"
DNS_NAME=""
HOST=$(hostname)
READY_TIMEOUT=${READY_TIMEOUT:-90}   # seconds to wait for an app to be up

# name|default|port|RAM (rough)|description
APPS=(
  "gatus|on|8882|~40 MB|Uptime checks and alerts for the apps below"
  "adguard-home|on|3000|30-130 MB|Ad blocking DNS for your devices"
  "imgproxy|on|8080|100+ MB|Resize and convert images, local or remote"
  "beszel|on|8090|~50 MB|Server and container monitoring with history"
  "dozzle|on|8888|~30 MB|Live container logs"
  "diun|on|-|~30 MB|Notices new image versions (never updates)"
  "backrest|off|9898|~100 MB|Scheduled encrypted backups"
)

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  C_OK=$'\e[32m' C_WARN=$'\e[33m' C_FAIL=$'\e[31m' C_BOLD=$'\e[1m' C_DIM=$'\e[2m' C_OFF=$'\e[0m'
else
  C_OK="" C_WARN="" C_FAIL="" C_BOLD="" C_DIM="" C_OFF=""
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

# The smaller of WANT and the number of CPUs (Docker refuses limits above it).
cpu_limit() { local n; n=$(nproc); echo $(($1 < n ? $1 : n)); }

lan_ip() { ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p'; }
tailscale_ip() { tailscale ip -4 2>/dev/null | sed -n 1p; }
tailscale_up() {
  command -v tailscale >/dev/null && tailscale status --json 2>/dev/null | grep -q '"BackendState": *"Running"'
}

preflight() {
  [[ $(uname -s) == Linux ]] || die "run this on the server, for example: ssh -t SERVER '~/homelab/services/install.sh'"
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
  if sudo tailscale serve --bg --https="$port" "http://127.0.0.1:$port" >/dev/null; then
    ok "shared at https://$DNS_NAME:$port"
  else
    warn "couldn't share it over Tailscale; it still works at http://localhost:$port on the server"
  fi
}

prepare() { # app: create folders, settings and secrets before first start
  local app=$1 d="$DIR/$1"
  case $app in
    gatus)
      mkdir -p "$d/config" "$d/data"
      if [[ -f $TELEGRAM ]]; then
        put_env gatus TELEGRAM_BOT_TOKEN "$(telegram_value TOKEN)"
        put_env gatus TELEGRAM_CHAT_ID "$(telegram_value CHAT_ID)"
      else
        set_env gatus TELEGRAM_BOT_TOKEN ""
      fi
      write_gatus_config
      ;;
    adguard-home)
      mkdir -p "$d/work" "$d/conf"
      local ip=""
      if tailscale_up; then
        ip=$(tailscale_ip)
        # Lets DNS bind the Tailscale address at boot, before Tailscale is up.
        echo 'net.ipv4.ip_nonlocal_bind = 1' | sudo tee /etc/sysctl.d/99-homelab.conf >/dev/null
        sudo sysctl -q -p /etc/sysctl.d/99-homelab.conf
        # The server must not depend on its own container for name lookups.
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
      put_env "$app" IMGPROXY_URL "$( ((SERVE)) && echo "https://$DNS_NAME:8080" || echo "http://localhost:8080")"
      ;;
    beszel)
      mkdir -p "$d/data" "$d/socket" "$d/agent_data"
      set_env "$app" APP_URL "$( ((SERVE)) && echo "https://$DNS_NAME:8090" || echo "http://localhost:8090")"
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
  local token chat reply
  read -rsp "Bot token (hidden): " token || return 0
  echo
  [[ -n $token ]] || { step "skipped"; return 0; }
  [[ $token =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || { warn "that doesn't look like a bot token; skipped"; return 0; }
  reply=$(telegram_api "$token" getMe) || reply=""
  [[ $reply == *'"ok":true'* ]] || { warn "Telegram rejected the token; skipped"; return 0; }
  read -rp "Now send your new bot any message, then press Enter. " || return 0
  reply=$(telegram_api "$token" getUpdates) || reply=""
  chat=$(grep -o '"chat":{"id":-\?[0-9]*' <<<"$reply" | tail -1 | grep -o -- '-\?[0-9]*$') || true
  [[ -n $chat ]] || { warn 'no message found. Run "./install.sh --telegram" to try again.'; return 0; }
  reply=$(telegram_api "$token" sendMessage --data-urlencode "chat_id=$chat" \
    --data-urlencode "text=$HOST: Telegram alerts are connected") || reply=""
  [[ $reply == *'"ok":true'* ]] || { warn "the test message failed; skipped"; return 0; }
  (umask 077; printf 'TOKEN=%s\nCHAT_ID=%s\n' "$token" "$chat" >"$TELEGRAM")
  ok "test message sent; check Telegram"
}

# Gatus settings: storage, optional Telegram, and a check per installed app.
write_gatus_config() {
  local file="$DIR/gatus/config/config.yaml" tmp spec app url checks=""
  for spec in \
    "imgproxy http://imgproxy:8080/health" \
    "beszel http://beszel:8090/api/health" \
    "dozzle http://dozzle:8080/healthcheck" \
    "backrest http://backrest:9898/" \
    "adguard-home http://adguard-home:3000/"; do
    read -r app url <<<"$spec"
    installed "$app" || continue
    checks+="  - name: $app"$'\n'"    group: apps"$'\n'"    url: \"$url\""$'\n'"    interval: 2m"$'\n'
    checks+="    conditions: [\"[STATUS] == 200\"]"$'\n'
    [[ ! -f $TELEGRAM ]] || checks+="    alerts: [{ type: telegram }]"$'\n'
  done
  # Shows whether the server itself can reach the internet and look up names.
  checks+="  - name: internet"$'\n'"    group: server"$'\n'"    url: \"1.1.1.1\""$'\n'"    interval: 5m"$'\n'
  checks+="    dns: { query-name: example.com, query-type: A }"$'\n'
  checks+="    conditions: [\"[DNS_RCODE] == NOERROR\"]"$'\n'
  tmp=$(mktemp "$file.XXXXXX")
  {
    printf '# Written by install.sh; edits are overwritten. Add your own checks in custom.yaml.\n'
    printf 'web:\n  port: 8080\n'
    printf 'storage:\n  type: sqlite\n  path: /data/gatus.db\n'
    printf 'ui:\n  title: %s status\n  header: %s\n' "$HOST" "$HOST"
    if [[ -f $TELEGRAM ]]; then
      cat <<'YAML'
alerting:
  telegram:
    token: "${TELEGRAM_BOT_TOKEN}"
    id: "${TELEGRAM_CHAT_ID}"
    default-alert:
      enabled: true
      send-on-resolved: true
      failure-threshold: 3
      success-threshold: 2
YAML
    fi
    printf 'endpoints:\n%s' "$checks"
  } >"$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$file"
  [[ -f $DIR/gatus/config/custom.yaml ]] || cat >"$DIR/gatus/config/custom.yaml" <<'YAML'
# Your own Gatus checks go here; install.sh never changes this file.
# Gatus merges every .yaml file in this folder. Example:
# endpoints:
#   - name: my-website
#     group: external
#     url: https://example.com
#     interval: 5m
#     conditions: ["[STATUS] == 200"]
YAML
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

FAILED=()
install_app() { # app index total
  say "[$2/$3] $1"
  step "preparing settings and folders"
  prepare "$1"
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
      imgproxy) printf '\nimgproxy: put local files in %s, then run %s/imgurl.sh photo.jpg 400\n' "$DIR/imgproxy/images" "$DIR" ;;
      gatus) printf '\nGatus: add your own checks to %s; it reloads them by itself.\n' "$DIR/gatus/config/custom.yaml" ;;
      backrest) printf '\nBackrest: back up /userdata to another machine; a copy on this disk is not a backup.\n' ;;
    esac
  done
  if [[ -f $TELEGRAM ]]; then
    print_shoutrrr
  else
    printf '\nNo Telegram alerts yet (optional): ./install.sh --telegram\n'
  fi
  command -v homelab-status >/dev/null && printf '\nCheck everything any time with: homelab-status\n'
  ((${#FAILED[@]} == 0))
}

install_apps() {
  (($#)) || { echo "Nothing selected."; return 0; }
  local app want_gatus=0 want_alerts=0 i=0 total=$#
  for app in "$@"; do
    case $app in
      gatus) want_gatus=1; want_alerts=1 ;;
      diun | beszel | backrest) want_alerts=1 ;;
    esac
  done
  if ((want_alerts)) && [[ ! -f $TELEGRAM ]]; then telegram_setup; fi
  if ! docker network inspect homelab >/dev/null 2>&1; then
    docker network create homelab >/dev/null
    ok "created the shared Docker network \"homelab\""
  fi
  for app in "$@"; do
    [[ $app == gatus ]] && continue
    i=$((i + 1))
    install_app "$app" "$i" "$total"
  done
  # Gatus goes last so it checks everything just installed.
  if ((want_gatus)); then install_app gatus "$total" "$total"; else refresh_gatus; fi
  for app in "$@"; do
    [[ $app != beszel ]] || [[ " ${FAILED[*]} " == *" beszel "* ]] || beszel_agent
  done
  next_steps "$@"
}

# Rewrite Gatus's checks after apps are added or removed. Gatus notices the
# change and reloads by itself.
refresh_gatus() {
  installed gatus || return 0
  say "gatus (updating its checks)"
  prepare gatus
  compose gatus up -d
  ok "checks updated"
}

# Apply new Telegram settings to whatever is already installed.
change_telegram() {
  [[ -t 0 ]] || die "run this from a terminal (ssh -t)"
  telegram_setup
  [[ -f $TELEGRAM ]] || return 0
  if installed diun; then prepare diun; compose diun up -d; ok "diun updated"; fi
  if installed gatus; then prepare gatus; compose gatus up -d --force-recreate; ok "gatus updated"; fi
  print_shoutrrr
}

print_shoutrrr() {
  [[ -f $TELEGRAM ]] || return 0
  installed beszel || installed backrest || return 0
  printf '\nTo get alerts from Beszel (Settings, Notifications) or Backrest (a hook), paste:\n'
  printf '  telegram://%s@telegram?chats=%s\n' "$(telegram_value TOKEN)" "$(telegram_value CHAT_ID)"
}

list_apps() {
  local row name def port ram desc mark
  for row in "${APPS[@]}"; do
    IFS='|' read -r name def port ram desc <<<"$row"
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

menu() {
  [[ -t 0 ]] || die "no terminal for the menu: name the apps instead (see --help), or use ssh -t"
  local i n row name def port ram desc choice mark
  local -a on=()
  for i in "${!APPS[@]}"; do
    IFS='|' read -r name def _ <<<"${APPS[$i]}"
    on[i]=0
    [[ $def == on ]] && on[i]=1
    installed "$name" && on[i]=1
  done
  while true; do
    printf '\n'
    for i in "${!APPS[@]}"; do
      IFS='|' read -r name def port ram desc <<<"${APPS[$i]}"
      mark=""; installed "$name" && mark="(installed)"
      printf ' %d [%s] %-13s %-10s  %s %s\n' $((i + 1)) "$([[ ${on[$i]} == 1 ]] && echo x || echo ' ')" "$name" "$ram" "$desc" "$mark"
    done
    printf '\nNumbers toggle (e.g. "2 7"), a = all, n = none, Enter = install ticked, q = quit\n'
    read -rp "> " choice || exit 0
    case $choice in
      "") break ;;
      q) exit 0 ;;
      a) for i in "${!APPS[@]}"; do on[i]=1; done ;;
      n) for i in "${!APPS[@]}"; do on[i]=0; done ;;
      *)
        for n in $choice; do
          if [[ $n =~ ^[1-9][0-9]?$ ]] && ((n <= ${#APPS[@]})); then
            on[n - 1]=$((1 - on[n - 1]))
          else
            echo "Ignored: $n"
          fi
        done
        ;;
    esac
  done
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
    step "pulling newer images"
    compose "$app" pull --quiet
    prepare "$app"
    compose "$app" up -d --remove-orphans
    if wait_ready "$app"; then ok "up to date and running"; else FAILED+=("$app"); fi
  done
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
    compose "$app" down
    port=$(field "$app" 3)
    if ((SERVE)) && [[ $port != - ]]; then sudo tailscale serve --https="$port" off >/dev/null 2>&1 || true; fi
    ok "removed (data kept in $DIR/$app)"
  done
  [[ " $* " == *" gatus "* ]] || refresh_gatus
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
      -h | --help) sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; return 0 ;;
      -*) die "unknown option $a (see --help)" ;;
      *) args+=("$a") ;;
    esac
  done
  for a in ${args[@]+"${args[@]}"}; do known "$a" || die "unknown app '$a' (see --list)"; done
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
    list) list_apps ;;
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
