#!/usr/bin/env bash
# desc: AI coding agents: Claude Code, Codex and opencode (log in per account later)
# default: on
# needs: mise
# size: ~400 MB

mod_install() {
  if [[ -x $BIN_DIR/claude ]]; then
    ok "Claude Code $("$BIN_DIR/claude" --version 2>/dev/null | head -1) (updates itself)"
  else
    step "installing Claude Code (native installer; it keeps itself up to date)"
    run_installer https://claude.ai/install.sh bash
  fi
  if ! mise_has codex || ! mise_has opencode; then
    step "installing Codex and opencode with mise"
    mise_global codex@latest opencode@latest
  fi
  ok "codex $(mise_run exec -- codex --version 2>/dev/null | awk '{print $NF}'), opencode $(mise_run exec -- opencode --version 2>/dev/null)"
  hint "log in per account with the accounts module (dev/setup.sh accounts), not here"
  return 0
}

mod_update() {
  "$BIN_DIR/claude" update || true
  mise_run upgrade codex opencode
}

mod_remove() {
  mise_unglobal codex opencode
  rm -f "$BIN_DIR/claude"
  rm -rf "$DATA_DIR/claude"
  hint "your logins and history (~/.claude*, ~/.codex*, ~/.local/share/opencode) are kept"
}

mod_status() {
  [[ -x $BIN_DIR/claude ]] || mise_has codex || return 1
  printf 'claude %s, codex %s, opencode %s\n' \
    "$("$BIN_DIR/claude" --version 2>/dev/null | awk '{print $1}' || echo -)" \
    "$(mise_run exec -- codex --version 2>/dev/null | awk '{print $NF}' || echo -)" \
    "$(mise_run exec -- opencode --version 2>/dev/null || echo -)"
}
