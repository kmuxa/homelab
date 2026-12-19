#!/usr/bin/env bash
# desc: mise: installs and switches tool versions per project, for you and your agents
# default: on
# needs:
# size: ~30 MB

mod_install() {
  if [[ -x $MISE ]]; then
    ok "mise $(mise_run --version | awk '{print $1}') is installed"
  else
    step "installing mise into ~/.local/bin"
    run_installer https://mise.run sh
  fi
  # Shims in the login profile: agents started by T3 Code (and scripts, cron,
  # editors) run a non-interactive login shell, so they only see shims. Shims
  # still use the versions in each project's mise.toml.
  block_set "$(login_file)" mise "$(cat <<'EOF'
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
eval "$("$HOME/.local/bin/mise" activate bash --shims)"
EOF
)"
  # Full activation for your own terminals: also loads each project's [env].
  # shellcheck disable=SC2016  # expanded when the shell starts, not now
  block_set "$HOME/.bashrc" mise 'eval "$("$HOME/.local/bin/mise" activate bash)"'
  # Lets agents and scripts run "mise install" in a cloned project without a prompt
  # for trust, but only for projects in ~/code.
  block_set "$(login_file)" mise-trust "export MISE_TRUSTED_CONFIG_PATHS=\"\$HOME/code\""
  return 0
}

mod_update() {
  mise_run self-update --yes 2>/dev/null || run_installer https://mise.run sh
  mise_run upgrade --yes 2>/dev/null || mise_run upgrade
  mise_run prune --yes 2>/dev/null || true
}

mod_remove() {
  warn "removing mise also removes every tool it installed (Go, Node, Java, Codex, …)"
  ask "Really remove mise and all its tools?" n || return 0
  mise_run implode --yes 2>/dev/null || rm -rf "$MISE" "$DATA_DIR/mise" "${XDG_CACHE_HOME:-$HOME/.cache}/mise"
  block_del "$(login_file)" mise
  block_del "$(login_file)" mise-trust
  block_del "$HOME/.bashrc" mise
}

mod_status() {
  [[ -x $MISE ]] || return 1
  echo "mise $(mise_run --version | awk '{print $1}'), global tools: $(mise_run ls -g --current 2>/dev/null | awk '{printf "%s ", $1}')"
}
