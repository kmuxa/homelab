#!/usr/bin/env bash
# Named tmux sessions on your server, one per project, opened from Ghostty.
# Run it on YOUR COMPUTER (macOS or Linux): it sets up this computer, then the
# server over SSH. Safe to run again, and that is also how you update it.
#   tools/sessions/setup.sh               set up (asks a few questions; your last answers are the defaults)
#   tools/sessions/setup.sh --yes         set up again with your last answers, no questions
#   tools/sessions/setup.sh --uninstall   remove what it added (running sessions keep running)
#   tools/sessions/setup.sh --server      set up tmux on THIS machine only (what it runs on the server)
# Guide: docs/sessions.md
set -euo pipefail

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' B=$'\e[1m' D=$'\e[2m' O=$'\e[0m'; else G="" Y="" R="" B="" D="" O=""; fi
ok() { printf '  %s✓%s %s\n' "$G" "$O" "$*"; }
warn() { printf '  %s!%s %s\n' "$Y" "$O" "$*"; }
bad() { printf '  %s✗%s %s\n' "$R" "$O" "$*"; }
hint() { printf '    %s%s%s\n' "$D" "$*" "$O"; }
say() { printf '\n%s== %s ==%s\n' "$B" "$*" "$O"; }
die() { printf '%sError:%s %s\n' "$R" "$O" "$*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }

YES=0 MODE=client UNINSTALL=0
while (($#)); do
  case $1 in
    -y | --yes) YES=1 ;;
    --server) MODE=server ;;
    --uninstall) UNINSTALL=1 ;;
    -h | --help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option $1 (see --help)" ;;
  esac
  shift
done

# Questions read the keyboard even when the script's input is a pipe.
interactive() { ((YES == 0)) && { : </dev/tty; } 2>/dev/null; }
# ask "Question?" y|n → 0 for yes. With --yes or no keyboard, takes the default.
ask() {
  local answer prompt="[y/N]"
  [[ $2 == y ]] && prompt="[Y/n]"
  interactive || { [[ $2 == y ]]; return; }
  read -rp "  $1 $prompt " answer </dev/tty || answer=""
  [[ ${answer:-$2} == [yY]* ]]
}
# ask_value "Question" DEFAULT → prints the answer.
ask_value() {
  local answer
  interactive || { printf '%s' "$2"; return; }
  if [[ -n $2 ]]; then read -rp "  $1 [$2]: " answer </dev/tty || answer=""
  else read -rp "  $1: " answer </dev/tty || answer=""; fi
  printf '%s' "${answer:-$2}"
}

CONF_HOME=${XDG_CONFIG_HOME:-$HOME/.config}
DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
CONF_DIR=$CONF_HOME/homelab-sessions
BIN_DIR=$HOME/.local/bin
MARK="homelab-sessions: managed"   # in every file this script owns
BEGIN="# >>> homelab-sessions >>> (added by homelab tools/sessions/setup.sh)"
END="# <<< homelab-sessions <<<"

# --- Files and blocks this script owns: rewritten only when they change -----

RESULT=""   # what the last write did: added, updated or unchanged
write_file() { # FILE CONTENT
  if [[ -f $1 ]] && [[ $(cat "$1") == "$2" ]]; then RESULT=unchanged; return; fi
  if [[ -f $1 ]]; then RESULT=updated; else RESULT=added; fi
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "$2" >"$1"
}

block_remove() { # FILE: drop our block (and the blank line before it)
  [[ -f $1 ]] && grep -qF "$BEGIN" "$1" || return 0
  local tmp
  tmp=$(mktemp)
  awk -v b="$BEGIN" -v e="$END" '
    $0 == b { skip = 1; blank = 0; next }
    skip && $0 == e { skip = 0; next }
    skip { next }
    $0 == "" { blank++; next }
    { while (blank > 0) { print ""; blank-- } print }
    END { while (blank > 0) { print ""; blank-- } }' "$1" >"$tmp"
  cat "$tmp" >"$1"   # writes through symlinks and keeps the file's permissions
  rm -f "$tmp"
}

block_set() { # FILE TEXT: add our block at the end, or replace it
  local want current
  want=$(printf '%s\n%s\n%s' "$BEGIN" "$2" "$END")
  if [[ -f $1 ]] && grep -qF "$BEGIN" "$1"; then
    current=$(awk -v b="$BEGIN" -v e="$END" '$0 == b { on = 1 } on { print } on && $0 == e { exit }' "$1")
    if [[ $current == "$want" ]]; then RESULT=unchanged; return; fi
    block_remove "$1"
    RESULT=updated
  else
    RESULT=added
  fi
  mkdir -p "$(dirname "$1")"
  if [[ -s $1 && -n $(tail -c1 "$1") ]]; then echo >>"$1"; fi
  if [[ -s $1 ]]; then printf '\n%s\n' "$want" >>"$1"; else printf '%s\n' "$want" >>"$1"; fi
}

done_msg() { # what was done, for the ✓ line
  case $RESULT in added) echo "$1" ;; updated) echo "$1 (updated)" ;; *) echo "$1 (already)" ;; esac
}

# ============================================================================
# On the server: tmux, session saving, and a few settings
# ============================================================================

TMUX_CONF_DIR=$CONF_HOME/tmux
TMUX_MANAGED=$TMUX_CONF_DIR/homelab-sessions.conf
PLUGIN_DIR=$DATA_HOME/tmux/plugins
PLUGINS="tmux-resurrect tmux-continuum"

install_packages() { # NAME...
  local pm="" cmd=""
  for pm in apt-get dnf yum pacman zypper apk brew; do has "$pm" && break; pm=""; done
  case $pm in
    apt-get) cmd="apt-get update -qq && apt-get install -y -qq $*" ;;
    dnf | yum) cmd="$pm install -y $*" ;;
    pacman) cmd="pacman -S --needed --noconfirm $*" ;;
    zypper) cmd="zypper -n install $*" ;;
    apk) cmd="apk add $*" ;;
    brew) cmd="brew install $*" ;;
    *) die "install $* with your package manager, then run this again" ;;
  esac
  if [[ $pm != brew && $(id -u) != 0 ]]; then cmd="sudo sh -c '$cmd'"; fi
  if ! interactive && [[ $pm != brew ]] && ! sudo -n true 2>/dev/null; then
    die "$* missing. Install it, then run this again: $cmd"
  fi
  ask "Install $* now ($pm)?" y || die "$* is needed. Install it, then run this again"
  sh -c "$cmd" || die "couldn't install $*"
}

tmux_conf_file() { # the user's own tmux.conf: the one tmux reads
  if [[ -f $HOME/.tmux.conf ]]; then echo "$HOME/.tmux.conf"
  else echo "$TMUX_CONF_DIR/tmux.conf"; fi   # tmux 3.1 and later read this one
}

server_setup() {
  say "tmux on $(hostname)"
  local missing=""
  has tmux || missing="tmux"
  has git || missing="$missing git"
  # shellcheck disable=SC2086  # one word per package
  [[ -z $missing ]] || install_packages $missing
  local version major minor
  version=$(tmux -V | sed 's/^tmux //; s/^next-//')
  major=${version%%.*} minor=${version#*.}
  minor=${minor%%[!0-9]*}
  if ((major < 3 || (major == 3 && minor < 1))); then
    die "tmux $version is too old: 3.1 or later is needed. Update it with your package manager"
  fi
  ok "tmux $version"

  local conf own_plugins=0 own_mouse=0 tmp
  conf=$(tmux_conf_file)
  # Already loading the plugins yourself (TPM, for example)? Then yours are used.
  if [[ -f $conf ]]; then
    tmp=$(mktemp)
    awk -v b="$BEGIN" -v e="$END" '$0 == b { s = 1 } !s { print } $0 == e { s = 0 }' "$conf" >"$tmp"
    if grep -v '^[[:space:]]*#' "$tmp" | grep 'tmux-resurrect\|tmux-continuum' >/dev/null; then own_plugins=1; fi
    # Your own mouse setting wins over ours.
    if grep -E '^[[:space:]]*set(-option)?[[:space:]].*[[:space:]]mouse[[:space:]]' "$tmp" >/dev/null; then own_mouse=1; fi
    rm -f "$tmp"
  fi

  say "Saving sessions, so they come back after a reboot"
  if ((own_plugins)); then
    ok "your tmux.conf loads tmux-resurrect or tmux-continuum: using yours"
    hint "for restore after a reboot, set @continuum-restore 'on' there"
  else
    local p
    for p in $PLUGINS; do
      if [[ -d $PLUGIN_DIR/$p/.git ]]; then
        if git -C "$PLUGIN_DIR/$p" pull -q --ff-only 2>/dev/null; then ok "$p up to date"
        else warn "$p: couldn't update (no internet?), keeping the version you have"; fi
      else
        mkdir -p "$PLUGIN_DIR"
        git clone -q --depth 1 "https://github.com/tmux-plugins/$p" "$PLUGIN_DIR/$p" || die "couldn't download $p"
        ok "$p installed"
      fi
    done
  fi

  say "tmux settings"
  local term=tmux-256color plugin_lines="" mouse_lines=""
  infocmp tmux-256color >/dev/null 2>&1 || term=screen-256color
  if ((own_mouse == 0)); then
    mouse_lines="
# The mouse wheel scrolls back through the output (instead of sending arrow keys,
# which steps through the shell's history). Drag selects and copies; hold Shift to
# use Ghostty's own selection instead.
set -g mouse on"
  fi
  if ((own_plugins == 0)); then
    plugin_lines="
# Save every 15 minutes; when tmux starts after a reboot, bring back the last save.
set -g @continuum-save-interval '15'
set -g @continuum-restore 'on'
set -g @resurrect-capture-pane-contents 'on'
run-shell '$PLUGIN_DIR/tmux-resurrect/resurrect.tmux'
run-shell '$PLUGIN_DIR/tmux-continuum/continuum.tmux'"
  fi
  write_file "$TMUX_MANAGED" "# $MARK by homelab tools/sessions/setup.sh; running it again rewrites this file.
# Your own settings go in $conf. Set status-right before the line that loads this file:
# session saving hooks into it.

# The terminal tab shows the session's name and the server.
set -g set-titles on
set -g set-titles-string '#S · #h'
# Colours and Ghostty's features inside tmux.
set -g default-terminal '$term'
set -s 'terminal-features[90]' 'xterm-ghostty:RGB:clipboard:hyperlinks:extkeys'
set -s 'terminal-features[91]' 'xterm-256color:RGB'
# Copies (mouse or keys) go to your computer's clipboard, through the terminal.
set -s set-clipboard on
# Keep more to scroll back through (tmux keeps 2000 lines by default).
set -g history-limit 50000
$mouse_lines
$plugin_lines"
  ok "$(done_msg "settings in ${TMUX_MANAGED/#$HOME/~}")"
  block_set "$conf" "source-file -q '$TMUX_MANAGED'"
  ok "$(done_msg "loaded from ${conf/#$HOME/~}")"
  if tmux ls >/dev/null 2>&1; then
    if tmux source-file "$TMUX_MANAGED" 2>/dev/null; then ok "applied to the running sessions"
    else warn "couldn't apply to the running sessions: they get it when tmux next starts"; fi
  fi

  # Some systems end everything you started when you log out, tmux included.
  if has busctl && [[ -d /run/systemd/system ]]; then
    local kill
    kill=$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 \
      org.freedesktop.login1.Manager KillUserProcesses 2>/dev/null | awk '{print $2}') || true
    if [[ $kill == true ]]; then
      bad "this system ends your programs when you log out, tmux sessions included"
      hint "fix: set KillUserProcesses=no in /etc/systemd/logind.conf, then reboot"
    fi
  fi
}

server_uninstall() {
  say "tmux on $(hostname)"
  local conf
  conf=$(tmux_conf_file)
  block_remove "$conf"
  rm -f "$TMUX_MANAGED"
  local p
  for p in $PLUGINS; do [[ ! -d $PLUGIN_DIR/$p ]] || rm -rf "${PLUGIN_DIR:?}/$p"; done
  ok "removed the settings and plugins it added"
  hint "running sessions keep running; your saved sessions stay in ${DATA_HOME/#$HOME/~}/tmux/resurrect"
}

# ============================================================================
# On your computer: the command, the shell, Ghostty, then the server
# ============================================================================

# The command. __CMD__ becomes the name you chose.
read -r -d '' COMMAND <<'EOF' || true
#!/usr/bin/env bash
# homelab-sessions: managed by the homelab project's tools/sessions/setup.sh; run that again to update.
# Named tmux sessions on your server, one per project. Guide: docs/sessions.md
#   __CMD__             session named after this folder (its git repository, if you're in one)
#   __CMD__ NAME        session NAME
#   __CMD__ -l          list the sessions
#   __CMD__ -p          pick a session from the list
#   __CMD__ -k [NAME]   end a session, and everything running in it
#   __CMD__ -H HOST ... use another server this once
# Leave a session running: Ctrl+b then d, or close the tab. `exit` in its last window ends it.
set -uo pipefail
me=${0##*/}
HOST="" CODE_DIR=code
# shellcheck disable=SC1091
[[ ! -f ${XDG_CONFIG_HOME:-$HOME/.config}/homelab-sessions/config ]] || . "${XDG_CONFIG_HOME:-$HOME/.config}/homelab-sessions/config"
SSH=(ssh -o ServerAliveInterval=30 -o ServerAliveCountMax=4 -o ConnectTimeout=10)

die() { echo "$me: $*" >&2; exit 1; }
interactive() { [[ -t 0 && -t 1 ]]; }
# Session names: letters, digits, _ and - (tmux can't use . or :).
clean() { local n=${1//[^A-Za-z0-9_-]/_}; printf '%s' "${n:-main}"; }
safe_path() { [[ $1 =~ ^[A-Za-z0-9._/-]+$ && $1 != *..* ]]; }

names() { # the server's session names; exit 255 if it can't be reached
  local out rc
  out=$("${SSH[@]}" "$HOST" "tmux ls -F '#{session_name}' 2>/dev/null" </dev/null) && rc=0 || rc=$?
  ((rc == 255)) && return 255
  [[ -z $out ]] || printf '%s\n' "$out"
}

list() {
  local out rc
  out=$("${SSH[@]}" "$HOST" "tmux ls -F '#{session_name}|#{session_windows}|#{?session_attached,open elsewhere,}' 2>/dev/null" </dev/null) && rc=0 || rc=$?
  ((rc == 255)) && die "can't reach $HOST"
  if [[ -z $out ]]; then echo "No sessions on $HOST. Start one: $me [NAME]"; return; fi
  echo "Sessions on $HOST:"
  local n w a
  while IFS='|' read -r n w a; do printf '  %-24s %s window(s)  %s\n' "$n" "$w" "$a"; done <<<"$out"
}

pick() { # prints the chosen name
  local all rc
  all=$(names) && rc=0 || rc=$?
  ((rc == 255)) && die "can't reach $HOST"
  [[ -n $all ]] || { echo "No sessions on $HOST. Start one: $me [NAME]" >&2; return 1; }
  if command -v fzf >/dev/null 2>&1; then
    fzf --height=40% --reverse --prompt="session on $HOST> " <<<"$all"
  else
    local PS3="Number (Ctrl+d to cancel): " n
    # shellcheck disable=SC2086  # names have no spaces
    select n in $all; do [[ -n $n ]] && { echo "$n"; return 0; }; done
    return 1
  fi
}

attach() { # NAME FOLDER...: the session starts in the first folder that exists on the server
  local name=$1 dirs="" d
  shift
  for d in "$@"; do safe_path "$d" && dirs+="$d "; done
  # Run by sh on the server, so it works whatever your login shell is there.
  local script="cd; for d in $dirs; do if [ -d \"\$d\" ]; then cd \"\$d\"; break; fi; done; command -v tmux >/dev/null || { echo \"tmux is not installed here: run tools/sessions/setup.sh from the homelab project\" >&2; exit 1; }; exec tmux new-session -A -s $name"
  exec "${SSH[@]}" -t "$HOST" "sh -c '$script'"
}

action=attach
while (($#)); do
  case $1 in
    -H) HOST=${2:?-H needs a server}; shift 2 ;;
    -l | --list) action=list; shift ;;
    -p | --pick) action=pick; shift ;;
    -k | --kill) action=end; shift ;;
    --names) action=names; shift ;;
    -h | --help) sed -n '3,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option $1 (see $me -h)" ;;
    *) break ;;
  esac
done
[[ -n $HOST ]] || die "no server set: run tools/sessions/setup.sh from the homelab project, or use $me -H HOST"
safe_path "$CODE_DIR" || CODE_DIR=code

case $action in
  names) names; exit 0 ;;
  list) list ;;
  pick) n=$(pick) || exit 1; attach "$n" "$CODE_DIR/$n" "$CODE_DIR/*/$n" ;;
  end)
    n=${1:-}
    [[ -n $n ]] || n=$(pick) || exit 1
    n=$(clean "$n")
    if interactive; then
      read -rp "End session $n on $HOST, and everything running in it? [y/N] " a
      [[ $a == [yY]* ]] || exit 0
    fi
    if "${SSH[@]}" "$HOST" "tmux kill-session -t '=$n'" </dev/null; then echo "Ended $n."; else exit 1; fi
    ;;
  attach)
    if [[ -n ${1:-} ]]; then
      n=$(clean "$1")
      # A name you typed that isn't there yet: show what is, in case it's a typo.
      if interactive; then
        all=$(names) && rc=0 || rc=$?
        ((rc == 255)) && die "can't reach $HOST"
        if [[ -n $all ]] && ! grep -qx -- "$n" <<<"$all"; then
          echo "No session called $n on $HOST. There is: $(tr '\n' ' ' <<<"$all")"
          like=$(grep -i -- "${n:0:3}" <<<"$all" | head -3 | tr '\n' ' ')
          [[ -z $like ]] || echo "Did you mean: $like"
          read -rp "Start a new session $n? [Y/n] " a
          [[ ${a:-y} == [yY]* ]] || exit 0
        fi
      fi
      attach "$n" "$CODE_DIR/$n" "$CODE_DIR/*/$n"
    else
      top=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
      if [[ $top == "$HOME" || $top == / ]]; then attach main; fi
      base=${top##*/} n=$(clean "$base")
      safe_path "$base" || base=$n
      # Same folder on the server (relative to home), else under your projects folder.
      rel=""
      [[ $top != "$HOME"/* ]] || rel=${top#"$HOME"/}
      attach "$n" "$rel" "$CODE_DIR/$base" "$CODE_DIR/*/$base"
    fi
    ;;
esac
EOF

load_settings() {
  HOST="" CMD=t CODE_DIR=code GHOSTTY_RESTORE=y
  # shellcheck disable=SC1091
  [[ ! -f $CONF_DIR/config ]] || . "$CONF_DIR/config"
  PREV_CMD=$CMD
}

ssh_hosts() { # Host names from ~/.ssh/config, to help you pick
  [[ -f $HOME/.ssh/config ]] || return 0
  awk 'tolower($1) == "host" { for (i = 2; i <= NF; i++) if ($i !~ /[*?!]/) print $i }' "$HOME/.ssh/config" | head -8 | tr '\n' ' '
}

GHOSTTY=""
find_ghostty() {
  local app
  for app in /Applications/Ghostty.app "$HOME/Applications/Ghostty.app"; do
    [[ -x $app/Contents/MacOS/ghostty ]] && { GHOSTTY=$app/Contents/MacOS/ghostty; return; }
  done
  GHOSTTY=$(command -v ghostty || true)
}

ghostty_terminfo() { # prints Ghostty's terminal description, so the server knows it
  local d
  infocmp -x xterm-ghostty 2>/dev/null && return
  for d in "${GHOSTTY%/MacOS/ghostty}/Resources/terminfo" /usr/share/terminfo /usr/local/share/terminfo; do
    [[ -d $d ]] && TERMINFO=$d infocmp -x xterm-ghostty 2>/dev/null && return
  done
  return 1
}

ghostty_conf() { # Ghostty's main config file: the first that exists, else a new one
  local f dirs=("$CONF_HOME/ghostty")
  [[ $(uname -s) != Darwin ]] || dirs+=("$HOME/Library/Application Support/com.mitchellh.ghostty")
  for d in "${dirs[@]}"; do
    for f in "$d/config.ghostty" "$d/config"; do [[ -f $f ]] && { echo "$f"; return; }; done
  done
  echo "$CONF_HOME/ghostty/config"   # read by every version of Ghostty
}
GHOSTTY_MANAGED=$CONF_HOME/ghostty/homelab-sessions.ghostty

shell_rc() { # SHELLNAME → its startup file
  case $1 in
    zsh) echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash) if [[ $(uname -s) == Darwin ]]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi ;;
  esac
}

client_setup() {
  local self
  self=${BASH_SOURCE[0]:-}
  [[ -f $self ]] || die "run it from a file: download setup.sh, then bash setup.sh"
  has ssh || die "ssh is not installed on this computer"
  load_settings

  say "Settings (Enter keeps the value in brackets)"
  if [[ -z $HOST ]]; then
    local hosts
    hosts=$(ssh_hosts)
    [[ " $hosts " != *" homelab "* ]] || HOST=homelab
    [[ -z $hosts ]] || hint "servers in your ~/.ssh/config: $hosts"
  fi
  while :; do
    HOST=$(ask_value "Server to connect to (a Host from ~/.ssh/config, or user@address)" "$HOST")
    [[ $HOST =~ ^[A-Za-z0-9@._:%-]+$ ]] && break
    interactive || die "no server set: run this again without --yes"
    bad "that's not a server name"
    HOST=""
  done
  while :; do
    CMD=$(ask_value "Command to type" "$CMD")
    if [[ ! $CMD =~ ^[A-Za-z][A-Za-z0-9_-]*$ ]]; then bad "letters, digits, - and _ only"
    elif [[ -n $(type -P "$CMD") && $(type -P "$CMD") != "$BIN_DIR/$CMD" ]]; then bad "$CMD is already a command here ($(type -P "$CMD")): pick another name"
    elif [[ -e $BIN_DIR/$CMD ]] && ! grep -qF "$MARK" "$BIN_DIR/$CMD"; then bad "$BIN_DIR/$CMD already exists: pick another name"
    else break; fi
    interactive || die "pick another command name: run this again without --yes"
    CMD=t2
  done
  while :; do
    CODE_DIR=$(ask_value "Projects folder on the server, inside its home folder (new sessions start in the project there)" "$CODE_DIR")
    CODE_DIR=${CODE_DIR#\~/}
    CODE_DIR=${CODE_DIR%/}
    [[ $CODE_DIR =~ ^[A-Za-z0-9._/-]+$ && $CODE_DIR != /* && $CODE_DIR != *..* ]] && break
    interactive || die "the projects folder must be a plain folder inside the home folder"
    bad "a folder inside the home folder, such as code or src/work"
    CODE_DIR=code
  done
  ((YES == 0)) || ok "server $HOST, command $CMD, projects in ~/$CODE_DIR on the server"

  say "This computer"
  # The command
  write_file "$BIN_DIR/$CMD" "${COMMAND//__CMD__/$CMD}"
  chmod 755 "$BIN_DIR/$CMD"
  ok "$(done_msg "command $CMD in ~/.local/bin")"
  if [[ $PREV_CMD != "$CMD" && -f $BIN_DIR/$PREV_CMD ]] && grep -qF "$MARK" "$BIN_DIR/$PREV_CMD"; then
    rm -f "$BIN_DIR/$PREV_CMD"
    ok "removed the old command $PREV_CMD"
  fi

  # The shell: ~/.local/bin on the PATH, and Tab completes session names.
  local sh rc
  sh=$(basename "${SHELL:-}")
  rc=$(shell_rc "$sh")
  if [[ -z $rc ]]; then
    warn "your shell ($sh) isn't set up automatically: put ~/.local/bin on its PATH"
  else
    local path_line="case \":\$PATH:\" in *\":\$HOME/.local/bin:\"*) ;; *) PATH=\"\$HOME/.local/bin:\$PATH\" ;; esac"
    if [[ $sh == zsh ]]; then
      write_file "$CONF_DIR/shell.zsh" "# $MARK by homelab tools/sessions/setup.sh; running it again rewrites this file.
$path_line
_homelab_sessions() { local -a names; names=(\${(f)\"\$($CMD --names 2>/dev/null)\"}); compadd -a names; }
if (( \$+functions[compdef] )); then compdef _homelab_sessions $CMD; fi"
    else
      write_file "$CONF_DIR/shell.bash" "# $MARK by homelab tools/sessions/setup.sh; running it again rewrites this file.
$path_line
_homelab_sessions() { COMPREPLY=(\$(compgen -W \"\$($CMD --names 2>/dev/null)\" -- \"\${COMP_WORDS[COMP_CWORD]}\")); }
complete -F _homelab_sessions $CMD"
    fi
    block_set "$rc" "[ -f \"$CONF_DIR/shell.$sh\" ] && . \"$CONF_DIR/shell.$sh\""
    ok "$(done_msg "Tab completes session names (in ${rc/#$HOME/~})")"
  fi

  # Ghostty
  say "Ghostty"
  find_ghostty
  if [[ -z $GHOSTTY ]]; then
    warn "Ghostty isn't installed: skipped. The command works in any terminal;"
    hint "reopening tabs after a restart is set up differently in each (docs/sessions.md)"
  elif [[ $(uname -s) != Darwin ]]; then
    ok "found $("$GHOSTTY" --version 2>/dev/null | head -1)"
    warn "Ghostty reopens windows and tabs on macOS only. Here, run $CMD in each new tab: your sessions are still on the server"
  else
    ok "found $("$GHOSTTY" --version 2>/dev/null | head -1)"
    local gconf
    gconf=$(ghostty_conf)
    if ask "Reopen your windows, tabs and splits (each in its folder) when Ghostty restarts?" "$GHOSTTY_RESTORE"; then
      GHOSTTY_RESTORE=y
      write_file "$GHOSTTY_MANAGED" "# $MARK by homelab tools/sessions/setup.sh; running it again rewrites this file.
# Reopen windows, tabs and splits, each in its folder, after quitting Ghostty or restarting the Mac.
window-save-state = always"
      block_set "$gconf" "config-file = ?$GHOSTTY_MANAGED"
      ok "$(done_msg "reopens windows and tabs, set in ${gconf/#$HOME/~}")"
      if ! "$GHOSTTY" +validate-config >/dev/null 2>&1; then
        warn "Ghostty reports a problem in its settings: run $GHOSTTY +validate-config"
      fi
    else
      GHOSTTY_RESTORE=n
      block_remove "$gconf"
      [[ -s $gconf ]] || rm -f "$gconf"   # it only had our line
      rm -f "$GHOSTTY_MANAGED"
      ok "left as Ghostty's default"
    fi
  fi

  mkdir -p "$CONF_DIR"
  printf '# %s by homelab tools/sessions/setup.sh; your answers, the defaults next time.\nHOST=%q\nCMD=%q\nCODE_DIR=%q\nGHOSTTY_RESTORE=%q\n' \
    "$MARK" "$HOST" "$CMD" "$CODE_DIR" "$GHOSTTY_RESTORE" >"$CONF_DIR/config"

  # The server
  say "Server: $HOST"
  local server_ok=0
  if ask "Set up tmux on $HOST now (needed once, and after updates)?" y; then
    if ! ssh -o ConnectTimeout=10 "$HOST" true </dev/null; then
      bad "can't log in to $HOST"
      hint "check that 'ssh $HOST' works, then run this again"
    else
      if [[ -n $GHOSTTY ]]; then
        # Without it, programs on the server can't draw properly in Ghostty.
        if ghostty_terminfo | ssh "$HOST" "sh -c 'infocmp xterm-ghostty >/dev/null 2>&1 || tic -x - >/dev/null 2>&1; infocmp xterm-ghostty >/dev/null 2>&1'"; then
          ok "$HOST knows Ghostty's terminal type"
        else warn "couldn't copy Ghostty's terminal type to $HOST (is ncurses installed there?)"; fi
      fi
      local tty=-T
      [[ ! -t 1 ]] || tty=-t
      ssh "$HOST" 'mkdir -p .local/share/homelab-sessions && cat > .local/share/homelab-sessions/setup.sh' <"$self"
      local flags=--server
      ((YES == 0)) || flags+=" --yes"
      # shellcheck disable=SC2029  # $flags is meant to expand here
      if ssh "$tty" "$HOST" "bash .local/share/homelab-sessions/setup.sh $flags"; then server_ok=1
      else bad "setting up $HOST didn't finish: see above, then run this again"; fi
    fi
  else
    warn "skipped: run this again when you want it, or run on the server: setup.sh --server"
  fi

  say "Ready"
  cat <<MSG
  ${B}$CMD${O}             open the session for this folder (in any tab, in any folder)
  ${B}$CMD NAME${O}        open session NAME          ${B}$CMD -l${O}  list them    ${B}$CMD -p${O}  pick one
  ${B}Ctrl+b d${O}      leave it running (closing the tab or Ghostty does the same)
  ${B}$CMD -k NAME${O}     end a session (typing exit in its last window ends it too)

MSG
  [[ :$PATH: == *":$BIN_DIR:"* ]] || hint "open a new tab first, so the shell finds $CMD"
  ((server_ok)) || exit 1
}

client_uninstall() {
  load_settings
  say "This computer"
  if [[ -f $BIN_DIR/$CMD ]] && grep -qF "$MARK" "$BIN_DIR/$CMD"; then rm -f "$BIN_DIR/$CMD"; fi
  local sh
  for sh in zsh bash; do block_remove "$(shell_rc "$sh")"; done
  block_remove "$HOME/.bashrc"
  ok "removed the command $CMD and its lines in your shell's startup file"
  local gconf
  gconf=$(ghostty_conf)
  block_remove "$gconf"
  [[ ! -f $gconf || -s $gconf ]] || rm -f "$gconf"   # it only had our line
  rm -f "$GHOSTTY_MANAGED"
  ok "Ghostty back to its default"
  if [[ -n $HOST ]] && ask "Also remove the tmux settings it added on $HOST (sessions keep running)?" y; then
    if ssh "$HOST" 'mkdir -p .local/share/homelab-sessions && cat > .local/share/homelab-sessions/setup.sh' <"${BASH_SOURCE[0]}" &&
      ssh "$HOST" 'bash .local/share/homelab-sessions/setup.sh --server --uninstall && rm -rf .local/share/homelab-sessions'; then :
    else
      warn "couldn't finish on $HOST: on the server, run setup.sh --server --uninstall"
    fi
  fi
  rm -rf "$CONF_DIR"
}

case $MODE:$UNINSTALL in
  server:0) server_setup ;;
  server:1) server_uninstall ;;
  client:0) client_setup ;;
  client:1) client_uninstall ;;
esac
