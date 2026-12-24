#!/usr/bin/env bash
# desc: T3 Code: drive your agents from the Android app (chat, diffs, PRs, alerts)
# default: on
# needs: ai-clis
# size: ~250 MB

T3=$BIN_DIR/t3
ENV_FILE=$HOME/.t3/service.env

# KEY=value in ~/.t3/service.env, replacing an older value.
service_env() { # key value
  local tmp
  mkdir -p "$(dirname "$ENV_FILE")"
  touch "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  grep -qx "$1=$2" "$ENV_FILE" && return 0
  tmp=$(mktemp)
  { grep -v "^$1=" "$ENV_FILE" || true; echo "$1=$2"; } >"$tmp"
  cat "$tmp" >"$ENV_FILE"
  rm -f "$tmp"
  CHANGED=1
}

# `t3 service status` exits 0 even when nothing is installed, so ask for JSON.
service_installed() { grep -Eq '"installed": *true' <<<"$("$T3" status --json 2>/dev/null)"; }
service_running() { systemctl --user is-active --quiet t3code.service 2>/dev/null; }

lingering() { [[ $(loginctl show-user "$USER" -p Linger --value 2>/dev/null) == yes ]]; }
tailscale_up() { has tailscale && grep -q '"BackendState": *"Running"' <<<"$(tailscale status --json 2>/dev/null)"; }

mod_check() {
  if ! lingering; then
    bad "user services stop when you log out, so T3 would stop too"
    hint "fix: sudo loginctl enable-linger $USER   (or run from ${DEV_DIR%/dev}: ./setup.sh --tags dev -e dev_enabled=true)"
    return 1
  fi
  return 0
}

mod_install() {
  CHANGED=0
  if [[ -x $T3 ]]; then
    ok "$("$T3" --version 2>/dev/null | head -1) is installed"
  else
    step "installing T3 Code (checksum-verified release into ~/.t3, command in ~/.local/bin)"
    run_installer https://t3.codes/install.sh sh
  fi
  # Usage telemetry off (prompts are never sent; this also stops the usage counts).
  service_env T3CODE_TELEMETRY_ENABLED false
  service_env DO_NOT_TRACK 1
  # Only this machine and Tailscale/T3 Connect reach it.
  service_env T3CODE_HOST 127.0.0.1

  if service_installed; then
    if ((CHANGED)) || ! service_running; then
      "$T3" service restart >/dev/null && ok "T3 service restarted with the new settings"
    fi
  else
    "$T3" service install >/dev/null
  fi
  manifest_set t3code description "T3 Code: drive your coding agents from the phone" \
    unit user:t3code.service healthUrl "http://127.0.0.1:${T3CODE_PORT:-3773}/"
  if service_running; then
    ok "T3 runs in the background and starts at boot (systemd user service t3code)"
  else
    bad "the T3 service isn't running: t3 service status, then journalctl --user -u t3code -n 50"
    return 1
  fi

  say "Connect your phone"
  if [[ $T3_CONNECT == yes ]]; then
    echo "  T3 Connect gives you alerts on the phone when an agent finishes or needs you."
    echo "  It needs a free T3 account; your code and prompts don't go through T3."
    if interactive && ask "Sign this server in to T3 Connect now?" y; then
      "$T3" up --connect --headless || warn "T3 Connect didn't finish; run later: t3 up --connect"
    else
      hint "later: t3 up --connect"
    fi
  fi
  if tailscale_up; then
    echo "  Pairing over Tailscale works without an account. Install \"T3 Code\" from Google Play first."
    echo "  Once per server, let your user share ports on your tailnet: sudo tailscale set --operator=$USER"
    if interactive && ask "Show the pairing QR code now?" y; then
      "$T3" pair --tailscale || warn "pairing failed; run later: t3 pair --tailscale"
    else
      hint "later: t3 pair --tailscale"
    fi
  else
    warn "Tailscale isn't running, so only T3 Connect can reach this server (sudo tailscale up)"
  fi
  if interactive && ask "Protect T3 from the out-of-memory killer (asks for sudo)?" y; then
    if "$T3" service protect; then "$T3" service restart >/dev/null; else warn "skipped; run later: t3 service protect"; fi
  fi
  hint "T3 runs agents through a login shell, so they see the same tools as you (mise shims)"
  return 0
}

mod_update() {
  "$T3" update --yes
}

mod_remove() {
  "$T3" uninstall --yes   # setup.sh already asked
  manifest_del t3code
  hint "kept: ~/.t3/userdata and ~/.t3/service.env (delete ~/.t3 to remove everything)"
}

mod_status() {
  [[ -x $T3 ]] || return 1
  local state="not installed (t3 service install)"
  if service_running; then state="running"; elif service_installed; then state="stopped"; fi
  echo "$("$T3" --version 2>/dev/null | head -1), service $state"
}
