#!/usr/bin/env bash
# Helpers shared by dev/setup.sh and the modules in dev/modules/.
# Sourced, never run. Everything here installs for the current user only.
# shellcheck disable=SC2034  # variables are used by the modules

DEV_DIR=${DEV_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
BIN_DIR=$HOME/.local/bin
DATA_DIR=${XDG_DATA_HOME:-$HOME/.local/share}
CONF_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/homelab-dev
STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/homelab-dev
CODE_DIR=$HOME/code
MISE=$BIN_DIR/mise
# Service manifests: one JSON file per installed service, for monitoring tools.
SERVICES_D=${SERVICES_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/services.d}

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
hint() { printf '    %s%s%s\n' "$C_DIM" "$*" "$C_OFF"; }

has() { command -v "$1" >/dev/null 2>&1; }
interactive() { [[ -t 0 && -t 1 ]]; }

# ask "Question?" y|n  → returns 0 for yes. Without a terminal, takes the default.
ask() {
  local q=$1 def=${2:-n} answer prompt="[y/N]"
  [[ $def == y ]] && prompt="[Y/n]"
  interactive || { [[ $def == y ]]; return; }
  read -rp "  $q $prompt " answer </dev/tty || answer=""
  answer=${answer:-$def}
  [[ $answer == [yY]* ]]
}

arch() { # amd64 or arm64
  case $(uname -m) in
    x86_64 | amd64) echo amd64 ;;
    aarch64 | arm64) echo arm64 ;;
    *) uname -m ;;
  esac
}
has_kvm() { [[ -r /dev/kvm && -w /dev/kvm ]]; }
mem_mb() { awk '/^MemTotal:/ {print int($2 / 1024)}' /proc/meminfo; }

# Settings: dev/templates/dev.example.conf documents each one.
load_settings() {
  # shellcheck disable=SC1091
  [[ ! -f $CONF_DIR/dev.conf ]] || . "$CONF_DIR/dev.conf"
  JAVA_VERSION=${JAVA_VERSION:-temurin-21}
  GO_VERSION=${GO_VERSION:-latest}
  NODE_VERSION=${NODE_VERSION:-lts}
  WEB_TOOLS=${WEB_TOOLS:-pnpm}
  ANDROID_HOME=${ANDROID_HOME:-$DATA_DIR/android-sdk}
  ANDROID_BIN=$ANDROID_HOME/cmdline-tools/latest/bin/android
  ANDROID_PACKAGES=${ANDROID_PACKAGES:-platform-tools}
  ANDROID_CLI=${ANDROID_CLI:-yes}
  EMULATOR_API=${EMULATOR_API:-35}
  EMULATOR_RAM=${EMULATOR_RAM:-2048}
  EMULATOR_NAME=${EMULATOR_NAME:-Slim}
  T3_CONNECT=${T3_CONNECT:-yes}
  GRADLE_XMX=${GRADLE_XMX:-}
  AI_CLIS=${AI_CLIS:-claude codex opencode}
  LEAD_CHECK_EVERY=${LEAD_CHECK_EVERY:-3min}
}

# JSON string, quoted and escaped.
json_str() { local s=${1//\\/\\\\}; s=${s//\"/\\\"}; printf '"%s"' "$s"; }

# Describe a service this setup installed, so a monitoring tool watches it:
#   manifest_set ID key value [key value...]   e.g. unit user:x.service healthUrl http://127.0.0.1:1/
# Keys follow the service manifest format (docs/services.md, "Service manifests");
# blank values are left out, and true/false are written as JSON booleans.
manifest_set() {
  local id=$1 body file tmp
  shift
  body="{\"schema\": 1, \"id\": $(json_str "$id")"
  while (($# >= 2)); do
    case $2 in
      "") ;;
      true | false) body+=", \"$1\": $2" ;;
      *) body+=", \"$1\": $(json_str "$2")" ;;
    esac
    shift 2
  done
  body+="}"
  mkdir -p "$SERVICES_D"
  file="$SERVICES_D/$id.json"
  [[ -f $file && $(<"$file") == "$body" ]] && return 0
  tmp=$(mktemp "$file.XXXXXX")
  printf '%s\n' "$body" >"$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$file"
}
manifest_del() { rm -f "${SERVICES_D:?}/${1:?}.json"; }

# Run mise by its full path: it may not be on PATH yet in this shell.
mise_run() { "$MISE" "$@"; }
# Add a tool to the global mise config (~/.config/mise/config.toml) and install it.
mise_global() { mise_run use -g --quiet "$@"; }
# Remove tools from the global config and delete versions nothing else needs.
mise_unglobal() {
  local t names=()
  for t in "$@"; do names+=("${t%@*}"); done
  mise_run unuse -g --no-prune "${names[@]}" >/dev/null 2>&1 || true
  # unuse doesn't always prune (it keeps versions it thinks are in use), so delete them.
  mise_run uninstall --all "${names[@]}" >/dev/null 2>&1 || true
  mise_run reshim >/dev/null 2>&1 || true
}
# Is TOOL in the global config?
mise_has() { [[ -x $MISE ]] && grep -qx -- "$1" <<<"$(mise_run ls -g --current 2>/dev/null | awk '{print $1}')"; }

# Google's android CLI, for SDK packages (it replaces sdkmanager). Packages are
# named by their folder: build-tools/36.0.0 (the old build-tools;36.0.0 works too).
sdk() { "$ANDROID_BIN" --sdk="$ANDROID_HOME" sdk "$@" </dev/null; }
sdk_install() { # package
  local p=${1//;//}
  [[ -d $ANDROID_HOME/$p ]] && return 0
  step "installing $p"
  # It exits 0 even for a package that doesn't exist, so look for the folder.
  sdk install "$p" >/dev/null || true
  [[ -d $ANDROID_HOME/$p ]] || die "the Android SDK package $p didn't install (see: android sdk list --all)"
}

# Download URL to FILE. Fails loudly, with retries.
fetch() { curl -fsSL --retry 3 --connect-timeout 15 -o "$2" "$1"; }
# Run an install script from URL with the given interpreter (default sh).
run_installer() { # url [interpreter] [args...]
  local url=$1 sh=${2:-sh} tmp
  shift
  (($# == 0)) || shift
  tmp=$(mktemp)
  fetch "$url" "$tmp" || { rm -f "$tmp"; return 1; }
  "$sh" "$tmp" "$@"
  local rc=$?
  rm -f "$tmp"
  return $rc
}

# The file a login shell reads: ~/.bash_profile wins over ~/.profile when present.
login_file() {
  if [[ -f $HOME/.bash_profile ]]; then echo "$HOME/.bash_profile"; else echo "$HOME/.profile"; fi
}

# Managed blocks in shell startup files, so each module adds and removes only its own lines.
#   block_set FILE NAME "content"   (idempotent; prints nothing if unchanged)
#   block_del FILE NAME
block_set() {
  local file=$1 name=$2 content=$3 begin end tmp
  begin="# >>> homelab-dev $name >>>"
  end="# <<< homelab-dev $name <<<"
  touch "$file"
  tmp=$(mktemp)
  # Replace the block where it is (so blocks keep their order), or append it.
  BLOCK="$begin"$'\n'"$content"$'\n'"$end" awk -v b="$begin" -v e="$end" '
    $0 == b {skip = 1; if (!done) print ENVIRON["BLOCK"]; done = 1; next}
    $0 == e {skip = 0; next}
    !skip {print}
    END {if (!done) print ENVIRON["BLOCK"]}' "$file" >"$tmp"
  if cmp -s "$tmp" "$file"; then rm -f "$tmp"; return 0; fi
  cat "$tmp" >"$file"   # keeps the file's owner, mode and any symlink
  rm -f "$tmp"
  ok "updated $(basename "$file") ($name)"
}
block_del() {
  local file=$1 name=$2 tmp
  [[ -f $file ]] || return 0
  grep -qF "# >>> homelab-dev $name >>>" "$file" || return 0
  tmp=$(mktemp)
  awk -v b="# >>> homelab-dev $name >>>" -v e="# <<< homelab-dev $name <<<" \
    '$0 == b {skip = 1; next} $0 == e {skip = 0; next} !skip' "$file" >"$tmp"
  cat "$tmp" >"$file"
  rm -f "$tmp"
  ok "removed the $name lines from $(basename "$file")"
}

# Put one of dev/bin's commands on PATH (~/.local/bin).
link_bin() {
  local name
  mkdir -p "$BIN_DIR"
  for name in "$@"; do
    [[ $(readlink "$BIN_DIR/$name" 2>/dev/null) == "$DEV_DIR/bin/$name" ]] && continue
    ln -sf "$DEV_DIR/bin/$name" "$BIN_DIR/$name"
    ok "command $name is ready"
  done
}
unlink_bin() {
  local name
  for name in "$@"; do
    [[ $(readlink "$BIN_DIR/$name" 2>/dev/null) == "$DEV_DIR/bin/$name" ]] && rm -f "$BIN_DIR/$name"
  done
  return 0
}

# Accounts from ~/.config/homelab-dev/accounts.conf, one "name|Full Name|email|host" per entry.
load_accounts() {
  ACCOUNTS=()
  DEFAULT_ACCOUNT=""
  # shellcheck disable=SC1091
  [[ ! -f $CONF_DIR/accounts.conf ]] || . "$CONF_DIR/accounts.conf"
  [[ -n $DEFAULT_ACCOUNT || ${#ACCOUNTS[@]} -eq 0 ]] || DEFAULT_ACCOUNT=${ACCOUNTS[0]%%|*}
}
