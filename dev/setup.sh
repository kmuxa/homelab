#!/usr/bin/env bash
# Set up this server for AI-driven software development, for your user only.
#   ./setup.sh                    pick modules from a menu (arrows, Space, Enter)
#   ./setup.sh NAME...            install these modules (and the ones they need)
#   ./setup.sh --all              install every module that is on by default
#   ./setup.sh --list             list modules and whether they are installed
#   ./setup.sh --status           show the state of each installed module
#   ./setup.sh --update [NAME...] update installed modules (default: all of them)
#   ./setup.sh --remove NAME...   remove modules (your projects and logins are kept)
#   ./setup.sh --repair           point commands and settings at this checkout (after a move)
# Safe to run again. Modules live in dev/modules/; add your own in
# dev/modules.local/ (see dev/modules/_template.sh). Settings:
# ~/.config/homelab-dev/dev.conf and accounts.conf (see dev/templates/).
set -Eeuo pipefail

DEV_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=dev/lib.sh
. "$DEV_DIR/lib.sh"

# ── Modules ────────────────────────────────────────────────────────────────
MOD_FILES=()   # in run order: dev/modules first, then dev/modules.local
MOD_NAMES=()

discover() {
  local f name
  for f in "$DEV_DIR"/modules/[0-9]*.sh "$DEV_DIR"/modules.local/*.sh; do
    [[ -f $f ]] || continue
    name=$(basename "$f" .sh)
    name=${name#[0-9][0-9]-}
    MOD_FILES+=("$f")
    MOD_NAMES+=("$name")
  done
  ((${#MOD_NAMES[@]})) || die "no modules found in $DEV_DIR/modules"
}

mod_file() { local i; for i in "${!MOD_NAMES[@]}"; do [[ ${MOD_NAMES[$i]} == "$1" ]] && { echo "${MOD_FILES[$i]}"; return; }; done; return 1; }
known() { mod_file "$1" >/dev/null; }
# A header field from a module file: "# desc: ..." etc.
meta() { sed -n "s/^# $2: *//p" "$(mod_file "$1")" | head -1; }

# Run a module function in a subshell, so modules can't clash with each other.
# Bash ignores "set -e" inside an if/||/&& condition, so steps that must stop
# on the first error go through run(), which sets RC instead.
call() { # module function
  local file; file=$(mod_file "$1")
  (
    set -Eeuo pipefail
    load_settings
    # shellcheck disable=SC1090
    . "$file"
    if declare -F "$2" >/dev/null; then "$2"; else
      [[ $2 == mod_check ]] || warn "$1 has no $2"
    fi
  )
}
installed() { call "$1" mod_status >/dev/null 2>&1; }
RC=0
run() { set +e; call "$@"; RC=$?; set -e; }

# Add what the named modules need, then sort into run order.
resolve() {
  local -a want=("$@") queue=("$@")
  local m n
  while ((${#queue[@]})); do
    m=${queue[0]}
    queue=("${queue[@]:1}")
    for n in $(meta "$m" needs); do
      known "$n" || die "module $m needs '$n', which doesn't exist"
      [[ " ${want[*]} " == *" $n "* ]] && continue
      want+=("$n")
      queue+=("$n")
    done
  done
  for m in "${MOD_NAMES[@]}"; do
    [[ " ${want[*]} " == *" $m "* ]] && echo "$m"
  done
}

# ── Actions ────────────────────────────────────────────────────────────────
FAILED=()

install_modules() {
  (($#)) || { echo "Nothing selected."; return 0; }
  local -a order
  mapfile -t order < <(resolve "$@")
  local m i=0
  for m in "${order[@]}"; do
    i=$((i + 1))
    say "[$i/${#order[@]}] $m: $(meta "$m" desc)"
    local n blocked=""
    for n in $(meta "$m" needs); do [[ " ${FAILED[*]} " == *" $n "* ]] && blocked=$n; done
    if [[ -n $blocked ]]; then
      warn "skipped: it needs $blocked, which didn't install (it runs again with the command at the end)"
      FAILED+=("$m")
      continue
    fi
    run "$m" mod_check
    if ((RC)); then
      warn "skipped: $m can't run on this server (reason above)"
      FAILED+=("$m")
      continue
    fi
    run "$m" mod_install
    if ((RC == 0)); then
      ok "$m is ready"
    else
      bad "$m failed (see the messages above); fix that, then run the command at the end"
      FAILED+=("$m")
    fi
  done
  summary "${order[@]}"
}

update_modules() {
  local m
  for m in "$@"; do
    installed "$m" || continue
    say "$m"
    run "$m" mod_update
    ((RC == 0)) || { bad "$m: update failed"; FAILED+=("$m"); }
  done
  # Upgrades keep the old versions; delete the ones no config uses any more.
  [[ ! -x $MISE ]] || "$MISE" prune --yes >/dev/null 2>&1 || true
  ((${#FAILED[@]} == 0)) || die "these failed to update: ${FAILED[*]}"
}

# Installed modules that need module $1.
dependents() {
  local d
  for d in "${MOD_NAMES[@]}"; do
    [[ " $(meta "$d" needs) " == *" $1 "* ]] && installed "$d" && echo "$d"
  done
  return 0
}

remove_modules() {
  local m i deps
  local -a order=()
  # Last in run order first, so the modules that need one are gone before it.
  for ((i = ${#MOD_NAMES[@]} - 1; i >= 0; i--)); do
    [[ " $* " == *" ${MOD_NAMES[$i]} "* ]] && order+=("${MOD_NAMES[$i]}")
  done
  for m in "${order[@]}"; do
    say "$m"
    if ! installed "$m"; then step "not installed"; continue; fi
    deps=$(dependents "$m" | xargs)
    if [[ -n $deps ]]; then
      bad "kept: $deps need$([[ $deps == *' '* ]] || echo s) it. To remove all of them: --remove $m $deps"
      FAILED+=("$m")
      continue
    fi
    if interactive && ! ask "Remove $m? (your projects, logins and settings are kept)" n; then step "kept"; continue; fi
    run "$m" mod_remove
    if ((RC == 0)); then ok "$m removed"; else bad "$m: removal failed"; FAILED+=("$m"); fi
  done
}

list_modules() {
  local m mark
  for m in "${MOD_NAMES[@]}"; do
    mark=""; installed "$m" && mark="${C_OK}(installed)${C_OFF}"
    printf '  %-17s %-3s  %-9s %s %s\n' "$m" "$(meta "$m" default)" "$(meta "$m" size)" "$(meta "$m" desc)" "$mark"
  done
}

status_modules() {
  local m line
  for m in "${MOD_NAMES[@]}"; do
    if line=$(call "$m" mod_status 2>&1); then ok "$(printf '%-17s %s' "$m" "$line")"; fi
  done
  printf '\n%sFor a full check (PATH for agents, T3, accounts, phone, Mac): dev-doctor%s\n' "$C_DIM" "$C_OFF"
}

summary() {
  say "Summary"
  local m
  for m in "$@"; do
    if [[ " ${FAILED[*]} " == *" $m "* ]]; then bad "$m"; else ok "$m"; fi
  done
  if ((${#FAILED[@]})); then
    cat <<MSG

Not finished: ${FAILED[*]}. Fix what the messages above say, then resume with:
  $DEV_DIR/setup.sh ${FAILED[*]}
What is already set up is kept and skipped quickly. Help: "If something fails"
in $DEV_DIR/../docs/dev.md (section 2), and dev-doctor.
MSG
  fi
  cat <<MSG

Open a new SSH session (or run: exec bash -l) so your shell picks up the new tools.
Then check everything with: dev-doctor
Guide: $DEV_DIR/../docs/dev.md
MSG
  ((${#FAILED[@]} == 0))
}

# ── Menu (same keys as services/install.sh) ───────────────────────────────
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

menu() {
  interactive || die "no terminal for the menu: name the modules instead (see --help)"
  local i cur=0 key name box mark row count cols drawn=0 n=${#MOD_NAMES[@]}
  local -a on=() inst=() desc=() size=()
  step "checking what is installed"
  for i in "${!MOD_NAMES[@]}"; do
    name=${MOD_NAMES[$i]}
    desc[i]=$(meta "$name" desc)
    size[i]=$(meta "$name" size)
    inst[i]=0; installed "$name" && inst[i]=1
    on[i]=0; [[ $(meta "$name" default) == on || ${inst[$i]} == 1 ]] && on[i]=1
  done
  cols=$(tput cols 2>/dev/null || echo 80)
  ((cols > 30)) || cols=80
  line() { printf '\r\e[2K%s\n' "$1"; drawn=$((drawn + 1)); }
  printf '\e[?25l'
  trap 'printf "\e[?25h"' EXIT
  while :; do
    ((drawn == 0)) || printf '\e[%dA' "$drawn"
    drawn=0
    line "${C_BOLD}Choose what to set up${C_OFF}"
    line ""
    count=0
    for i in "${!MOD_NAMES[@]}"; do
      ((on[i])) && count=$((count + 1))
      box="[ ]"; ((on[i])) && box="[${C_OK}x${C_OFF}]"
      mark=""; ((inst[i])) && mark=" (installed)"
      row=$(printf '%-17s %-9s ' "${MOD_NAMES[$i]}" "${size[$i]}")
      row+="${desc[$i]:0:cols-9-${#row}-${#mark}}$mark"
      if ((i == cur)); then line " ${C_BOLD}>${C_OFF} $box ${C_REV}${row}${C_OFF}"; else line "   $box $row"; fi
    done
    line ""
    line "  $count selected (what they need is added; unticked installed modules are kept)"
    line "  ${C_DIM}Up/Down, Space: tick, a/n: all/none, Enter: go, q: quit${C_OFF}"
    key=$(read_key)
    case $key in
      up) cur=$(((cur + n - 1) % n)) ;;
      down) cur=$(((cur + 1) % n)) ;;
      space) on[cur]=$((1 - on[cur])) ;;
      all) for i in "${!MOD_NAMES[@]}"; do on[i]=1; done ;;
      none) for i in "${!MOD_NAMES[@]}"; do on[i]=0; done ;;
      enter) break ;;
      quit) printf '\e[?25h'; trap - EXIT; echo "Nothing changed."; exit 0 ;;
    esac
  done
  printf '\e[?25h'
  trap - EXIT
  local -a picked=()
  for i in "${!MOD_NAMES[@]}"; do ((on[i])) && picked+=("${MOD_NAMES[$i]}"); done
  install_modules ${picked[@]+"${picked[@]}"}
}

preflight() {
  [[ $(uname -s) == Linux ]] || die "run this on the server. For the Mac, use dev/mac/setup.sh"
  ((EUID != 0)) || die "run this as your normal user, not root: it installs into your home folder"
  has curl || die "curl is missing: sudo apt install curl (or from ${DEV_DIR%/dev}: ./setup.sh --tags dev -e dev_enabled=true)"
  has git || die "git is missing: sudo apt install git (or from ${DEV_DIR%/dev}: ./setup.sh --tags dev -e dev_enabled=true)"
  mkdir -p "$CONF_DIR" "$STATE_DIR" "$BIN_DIR" "$CODE_DIR"
  case ":$PATH:" in *":$BIN_DIR:"*) ;; *) export PATH="$BIN_DIR:$PATH" ;; esac
  link_bin dev-doctor quiet dev-clean dev-pause dev-resume >/dev/null
  relink_moved
}

# Commands linked from another copy of dev/bin (the checkout was moved): link
# them to this one. Links you made yourself to other places are left alone.
relink_moved() {
  local link target name
  for link in "$BIN_DIR"/*; do
    [[ -L $link ]] || continue
    target=$(readlink "$link")
    name=$(basename "$link")
    [[ $target == */dev/bin/"$name" && $target != "$DEV_DIR/bin/$name" && -e $DEV_DIR/bin/$name ]] || continue
    ln -sfn "$DEV_DIR/bin/$name" "$link"
    ok "command $name now comes from $DEV_DIR"
  done
}

repair() {
  if installed accounts; then
    run accounts wrap_gh
    ((RC == 0)) || die "couldn't repoint the gh wrapper; fix the message above, then run: $DEV_DIR/setup.sh --repair"
  fi
  ok "the dev setup uses $DEV_DIR"
}

main() {
  local action=install a
  local -a args=() defaults=()
  for a in "$@"; do
    case $a in
      --all) action=all ;;
      --list) action=list ;;
      --status) action=status ;;
      --update) action=update ;;
      --remove) action=remove ;;
      --repair) action=repair ;;
      -h | --help) sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; return 0 ;;
      -*) die "unknown option $a (see --help)" ;;
      *) args+=("$a") ;;
    esac
  done
  preflight
  discover
  for a in ${args[@]+"${args[@]}"}; do known "$a" || die "unknown module '$a' (see --list)"; done
  for a in "${MOD_NAMES[@]}"; do [[ $(meta "$a" default) == on ]] && defaults+=("$a"); done
  case $action in
    list) list_modules ;;
    repair) repair ;;
    status) status_modules ;;
    all) install_modules "${defaults[@]}" ;;
    update)
      ((${#args[@]})) || args=("${MOD_NAMES[@]}")
      update_modules "${args[@]}"
      ;;
    remove)
      ((${#args[@]})) || die "name the modules to remove"
      remove_modules "${args[@]}"
      ;;
    install) if ((${#args[@]})); then install_modules "${args[@]}"; else menu; fi ;;
  esac
}

main "$@"
