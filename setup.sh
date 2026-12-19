#!/usr/bin/env bash
# Set up this machine as a home lab server with the Ansible playbook in ansible/.
# Run it ON the server, as your normal user (not root). Safe to run again.
#
#   ./setup.sh                        set up everything
#   ./setup.sh --check                show what would change, without changing anything
#   ./setup.sh --tags docker,ssh      run only these parts (names: see ansible/site.yml)
#   ./setup.sh --skip-tags tailscale  run everything except these parts
#   ./setup.sh -e homelab_timezone=Europe/Berlin    change a setting for this run
#
# Your settings: ansible/config.yml (copy ansible/config.example.yml).
# Every setting and its default: ansible/group_vars/all.yml
# Each run is logged in ~/.local/state/homelab/.
set -Eeuo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/homelab
DATA_DIR=${XDG_DATA_HOME:-$HOME/.local/share}/homelab
VENV=$DATA_DIR/ansible-venv
COLLECTIONS=$DATA_DIR/collections
ANSIBLE_CORE_SPEC='ansible-core>=2.17,<2.23'
LOG=$STATE_DIR/setup-$(date +%Y%m%d-%H%M%S).log
PHASE="starting"
PASS_FILE=""

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  C_OK=$'\e[32m' C_WARN=$'\e[33m' C_FAIL=$'\e[31m' C_BOLD=$'\e[1m' C_DIM=$'\e[2m' C_OFF=$'\e[0m'
else
  C_OK="" C_WARN="" C_FAIL="" C_BOLD="" C_DIM="" C_OFF=""
fi

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$LOG"; }
phase() { # number title
  PHASE="$1/4 $2"
  printf '\n%s[%s/4] %s%s\n' "$C_BOLD" "$1" "$2" "$C_OFF"
  log "== [$1/4] $2"
}
ok() { printf '  %s✓%s %s\n' "$C_OK" "$C_OFF" "$*"; log "ok: $*"; }
note() { printf '  %s…%s %s\n' "$C_DIM" "$C_OFF" "$*"; log "$*"; }
warn() { printf '  %s!%s %s\n' "$C_WARN" "$C_OFF" "$*"; log "warning: $*"; }
die() {
  printf '  %s✗ %s%s\n' "$C_FAIL" "$*" "$C_OFF" >&2
  log "error: $*"
  exit 1
}

cleanup() { [[ -z $PASS_FILE ]] || rm -f "$PASS_FILE"; }
on_error() {
  local code=$?
  printf '\n%sSetup stopped during: %s%s\n' "$C_FAIL" "$PHASE" "$C_OFF" >&2
  printf 'The reason is in the messages above. Full log: %s\n' "$LOG" >&2
  printf 'Fix the problem and run ./setup.sh again: steps already done are skipped.\n' >&2
  exit "$code"
}
trap cleanup EXIT
trap on_error ERR

usage() { sed -n '2,14p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

main() {
  local -a passthrough=()
  local check=0
  while (($#)); do
    case $1 in
      -h | --help) usage; exit 0 ;;
      --check) check=1; passthrough+=(--check --diff) ;;
      --tags | --skip-tags | -e | --extra-vars)
        [[ ${2:-} ]] || { echo "$1 needs a value (see --help)" >&2; exit 64; }
        passthrough+=("$1" "$2"); shift ;;
      -v | -vv | -vvv) passthrough+=("$1") ;;
      *) echo "Unknown option: $1 (see --help)" >&2; exit 64 ;;
    esac
    shift
  done

  mkdir -p "$STATE_DIR"
  : >"$LOG"
  printf '%sHome lab setup %s%s  %s(log: %s)%s\n' "$C_BOLD" "$(head -n1 "$REPO/VERSION" 2>/dev/null || echo '')" "$C_OFF" "$C_DIM" "$LOG" "$C_OFF"

  check_machine
  prepare_ansible
  run_playbook "$check" ${passthrough[@]+"${passthrough[@]}"}
  show_status "$check"
}

check_machine() {
  phase 1 "Checking this machine"
  [[ $(uname -s) == Linux ]] || die "run this on the server itself (Ubuntu), not on another computer"
  ((EUID != 0)) || die "run this as your normal user, not root or with sudo: it asks for your password when needed"

  local id ver pretty
  # shellcheck disable=SC1091
  { id=$(. /etc/os-release && echo "$ID"); ver=$(. /etc/os-release && echo "${VERSION_ID:-}"); pretty=$(. /etc/os-release && echo "$PRETTY_NAME"); }
  [[ $id == ubuntu ]] || die "this is for Ubuntu Server; found $pretty"
  if [[ $ver == 24.04 || $ver == 26.04 ]]; then
    ok "$pretty"
  else
    warn "$pretty is not a tested release (24.04 or 26.04 LTS); the playbook will stop unless you add -e homelab_skip_os_check=true"
  fi
  ok "user $(id -un) on $(hostname)"

  # -k ignores a recent sudo in this terminal: Ubuntu keeps that per terminal,
  # and Ansible runs sudo without one, so only a real NOPASSWD rule counts.
  if sudo -k -n true 2>/dev/null; then
    ok "sudo works without a password"
  else
    command -v sudo >/dev/null || die "sudo is not installed"
    local pw
    read -rsp "  Your password (for sudo): " pw </dev/tty
    echo
    printf '%s\n' "$pw" | sudo -S -p '' -v 2>/dev/null || die "that password didn't work, or $(id -un) is not allowed to use sudo"
    PASS_FILE=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/homelab-become.XXXXXX")
    chmod 600 "$PASS_FILE"
    printf '%s\n' "$pw" >"$PASS_FILE"
    unset pw
    ok "sudo works"
  fi

  # Any HTTP reply proves the connection works; only "000" means no reply.
  if [[ $(curl -sS -m 10 -o /dev/null -w '%{http_code}' http://archive.ubuntu.com/ubuntu/ 2>>"$LOG") != 000 ]]; then
    ok "internet connection"
  else
    die "can't reach archive.ubuntu.com: connect the server to the internet first (Ethernet is simplest)"
  fi

  if [[ -f $REPO/ansible/config.yml ]]; then
    ok "using your settings in ansible/config.yml"
  else
    note "no ansible/config.yml, so the defaults are used (see ansible/config.example.yml)"
  fi
}

prepare_ansible() {
  phase 2 "Preparing Ansible (in $VENV, not system-wide)"
  if ! dpkg -s python3-venv >/dev/null 2>&1; then
    note "installing python3-venv"
    sudo_run apt-get update -qq >>"$LOG" 2>&1
    sudo_run env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3-venv >>"$LOG" 2>&1
  fi
  if [[ ! -x $VENV/bin/ansible-playbook ]]; then
    note "installing Ansible (takes a minute the first time)"
    rm -rf "$VENV"
    python3 -m venv "$VENV" >>"$LOG" 2>&1
    "$VENV/bin/pip" install --quiet --disable-pip-version-check "$ANSIBLE_CORE_SPEC" >>"$LOG" 2>&1
  fi
  ok "$("$VENV/bin/ansible-playbook" --version | head -1 | tr -d '[]')"
  note "installing the Ansible collections it uses"
  "$VENV/bin/ansible-galaxy" collection install -r "$REPO/ansible/requirements.yml" -p "$COLLECTIONS" >>"$LOG" 2>&1
  ok "collections ready"
}

sudo_run() {
  # The password file belongs to this user, so reading it without sudo is intended.
  # shellcheck disable=SC2024
  if [[ -n $PASS_FILE ]]; then sudo -S -p '' "$@" <"$PASS_FILE"; else sudo -n "$@"; fi
}

run_playbook() {
  local check=$1; shift
  phase 3 "Applying the setup$( ((check)) && echo ' (check only: nothing is changed)')"
  note "each step is listed below: ok = already right, changed = just fixed"
  local -a args=(-i inventory.local.yml site.yml -e "homelab_dir=$REPO" -e homelab_show_status=false)
  [[ ! -f $REPO/ansible/config.yml ]] || args+=(-e @config.yml)
  [[ -z $PASS_FILE ]] || args+=(--become-password-file "$PASS_FILE")
  (
    trap - ERR   # the parent reports the failure
    cd "$REPO/ansible"
    export ANSIBLE_CONFIG=$REPO/ansible/ansible.cfg
    export ANSIBLE_COLLECTIONS_PATH=$COLLECTIONS
    export ANSIBLE_LOG_PATH=$LOG
    [[ ! -t 1 ]] || export ANSIBLE_FORCE_COLOR=1
    "$VENV/bin/ansible-playbook" "${args[@]}" "$@"
  )
  ok "setup applied"
}

show_status() {
  local check=$1
  phase 4 "Checking the result"
  if ((check)); then
    note "skipped in check mode"
    return
  fi
  if [[ ! -x /usr/local/bin/homelab-status ]]; then
    warn "homelab-status is not installed (did you skip the status step?)"
    return
  fi
  local rc=0
  sudo_run /usr/local/bin/homelab-status || rc=$?
  log "homelab-status exit code $rc"
  echo
  case $rc in
    0) printf '%sAll done.%s Check again any time with: homelab-status\n' "$C_OK" "$C_OFF" ;;
    1) printf '%sDone, with warnings.%s Each one above says how to fix it. Check again with: homelab-status\n' "$C_WARN" "$C_OFF" ;;
    *) printf '%sDone, but some checks failed.%s Each one above says how to fix it. Check again with: homelab-status\n' "$C_FAIL" "$C_OFF" ;;
  esac
}

main "$@"
