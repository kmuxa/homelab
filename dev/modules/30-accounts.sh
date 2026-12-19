#!/usr/bin/env bash
# desc: Git, GitHub CLI and AI accounts: each ~/code/NAME folder uses its own identity
# default: on
# needs: mise
# size: ~50 MB

# Ask for accounts the first time, writing ~/.config/homelab-dev/accounts.conf.
first_run() {
  local conf=$CONF_DIR/accounts.conf name full email host line
  [[ -f $conf ]] && return 0
  if ! interactive; then
    cp "$DEV_DIR/templates/accounts.example.conf" "$conf"
    die "edit $conf with your accounts, then run: dev/setup.sh accounts"
  fi
  say "Your accounts"
  echo "  Add one entry per Git identity (for example personal, work). Empty name to finish."
  local -a lines=()
  while :; do
    read -rp "  Account name (lowercase, e.g. personal): " name </dev/tty || break
    [[ -n $name ]] || break
    [[ $name =~ ^[a-z0-9][a-z0-9_-]*$ ]] || { warn "use lowercase letters, digits, - or _"; continue; }
    read -rp "  Full name for commits: " full </dev/tty
    read -rp "  Email for commits: " email </dev/tty
    read -rp "  Git host [github.com]: " host </dev/tty
    [[ $full != *'|'* && $email != *'|'* ]] || { warn "no | characters, please"; continue; }
    lines+=("  \"$name|$full|$email|${host:-github.com}\"")
  done
  ((${#lines[@]})) || die "no accounts given. Edit $conf (see dev/templates/accounts.example.conf)"
  {
    echo "# Your accounts: name|Full Name|email|git host. See dev/templates/accounts.example.conf"
    echo "ACCOUNTS=("
    for line in "${lines[@]}"; do echo "$line"; done
    echo ")"
  } >"$conf"
  chmod 600 "$conf"
  ok "saved $conf (edit it and run this again to add more)"
}

key_of() { echo "$HOME/.ssh/id_ed25519_$1"; }

WRAP_CONF=${XDG_CONFIG_HOME:-$HOME/.config}/mise/conf.d/homelab-dev-wrap.toml

# gh in T3 worktrees (outside ~/code/NAME/) gets the repository's account too:
# dev/wrap/gh goes ahead of mise's gh. Agents' login shells use mise shims,
# which mise puts first, so this block comes after mise's (blocks are appended).
# Your own terminals use full mise activation, which puts env._.path entries
# ahead of its tools.
wrap_gh() {
  local f m g
  f=$(login_file)
  # It must come after mise's block; move it to the end if mise's was re-added later.
  m=$(grep -n '^# >>> homelab-dev mise >>>' "$f" 2>/dev/null | cut -d: -f1 || true)
  g=$(grep -n '^# >>> homelab-dev gh-account >>>' "$f" 2>/dev/null | cut -d: -f1 || true)
  [[ -z $m || -z $g || $g -gt $m ]] || block_del "$f" gh-account
  block_set "$f" gh-account "export PATH=\"$DEV_DIR/wrap:\$PATH\""
  mkdir -p "$(dirname "$WRAP_CONF")"
  local want
  want=$(printf '# Managed by homelab dev/setup.sh accounts: gh picks the account in T3 worktrees.\n[env]\n_.path = ["%s/wrap"]\n' "$DEV_DIR")
  [[ -f $WRAP_CONF && $(<"$WRAP_CONF") == "$want" ]] || { echo "$want" >"$WRAP_CONF"; ok "gh uses the repository's account in T3 worktrees too"; }
}

# 0 if the host accepts the account's key.
key_works() { # name host
  local out
  out=$(ssh -i "$(key_of "$1")" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=accept-new -T "git@$2" 2>&1 || true)
  grep -qiE "successfully authenticated|welcome to gitlab|you can use git|authenticated via" <<<"$out"
}

setup_account() { # name|full|email|host
  local name full email host key gitfile
  IFS='|' read -r name full email host <<<"$1"
  host=${host:-github.com}
  key=$(key_of "$name")
  gitfile=${XDG_CONFIG_HOME:-$HOME/.config}/git/accounts/$name
  say "Account $name ($email on $host)"

  mkdir -p "$HOME/.ssh" "$CODE_DIR/$name" "$(dirname "$gitfile")"
  chmod 700 "$HOME/.ssh"
  if [[ ! -f $key ]]; then
    ssh-keygen -q -t ed25519 -N "" -C "$name@$(hostname)" -f "$key"
    ok "created SSH key $key"
  fi

  # Identity and key for every repository under ~/code/NAME/, for any process.
  cat >"$gitfile" <<EOF
# Managed by homelab dev/setup.sh accounts: changes here are overwritten.
[user]
	name = $full
	email = $email
[core]
	sshCommand = ssh -i $key -o IdentitiesOnly=yes
EOF
  git config --global "includeIf.gitdir:$CODE_DIR/$name/.path" "$gitfile"
  ok "git in ~/code/$name/ commits as $full <$email> and pushes with its own key"

  # gh picks its login from this folder's mise.toml (the gh shim applies [env]).
  mkdir -p "$HOME/.config/gh-$name" "$HOME/.claude-$name" "$HOME/.codex_$name"
  chmod 700 "$HOME/.config/gh-$name" "$HOME/.claude-$name" "$HOME/.codex_$name"
  if [[ ! -f $CODE_DIR/$name/mise.toml ]] || grep -q 'homelab-dev accounts' "$CODE_DIR/$name/mise.toml"; then
    cat >"$CODE_DIR/$name/mise.toml" <<EOF
# Managed by homelab dev/setup.sh accounts. Applies to every project below this folder.
[env]
GH_CONFIG_DIR = "{{env.HOME}}/.config/gh-$name"
EOF
  fi

  if key_works "$name" "$host"; then
    ok "$host accepts the key"
  else
    warn "$host doesn't know this key yet. Add it to the $name account:"
    hint "$(cat "$key.pub")"
    if [[ $host == github.com ]]; then
      hint "on github.com: Settings > SSH and GPG keys > New SSH key, or with gh after the login below"
    fi
  fi
}

print_logins() {
  local entry name
  say "Log in (once per account, on this server)"
  for entry in "${ACCOUNTS[@]}"; do
    name=${entry%%|*}
    cat <<MSG
  $name:
    acct $name gh auth login --git-protocol ssh --skip-ssh-key --scopes admin:public_key
    acct $name gh ssh-key add ~/.ssh/id_ed25519_$name.pub --title $(hostname)
    acct $name claude auth login
    acct $name codex login --device-auth
MSG
  done
  cat <<'MSG'

  Then in T3 Code, Settings > Providers, add one instance per account:
    Claude: "Configure manually", config directory ~/.claude-NAME
    Codex:  CODEX_HOME ~/.codex, shadow home ~/.codex_NAME
  Each thread then picks its account in the model picker. (opencode: one account.)
MSG
}

mod_install() {
  first_run
  load_accounts
  ((${#ACCOUNTS[@]})) || die "no accounts in $CONF_DIR/accounts.conf"
  mise_global gh@latest
  link_bin acct
  wrap_gh
  # Outside ~/code/NAME there is no identity, so nothing gets committed as the wrong person.
  git config --global user.useConfigOnly true
  git config --global init.defaultBranch main
  git config --global push.autoSetupRemote true
  local entry
  for entry in "${ACCOUNTS[@]}"; do setup_account "$entry"; done
  print_logins
  return 0
}

mod_update() {
  mise_run upgrade gh
  wrap_gh
}

mod_remove() {
  load_accounts
  local entry name
  for entry in "${ACCOUNTS[@]}"; do
    name=${entry%%|*}
    git config --global --unset "includeIf.gitdir:$CODE_DIR/$name/.path" || true
  done
  unlink_bin acct
  block_del "$(login_file)" gh-account
  rm -f "$WRAP_CONF"
  mise_unglobal gh
  hint "kept: SSH keys, logins (~/.claude-*, ~/.codex_*, ~/.config/gh-*), ~/code and accounts.conf"
}

mod_status() {
  load_accounts
  ((${#ACCOUNTS[@]})) || return 1
  git config --global --get-regexp '^includeif\.gitdir:' >/dev/null || return 1
  local entry names=""
  for entry in "${ACCOUNTS[@]}"; do names+="${entry%%|*} "; done
  echo "accounts: $names"
}
