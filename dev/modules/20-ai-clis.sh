#!/usr/bin/env bash
# desc: AI coding agents: Claude Code, Codex and opencode (log in per account later)
# default: on
# needs: mise
# size: ~400 MB

# AI_CLIS in dev.conf picks which ones (default: claude codex opencode).
want() { [[ " $AI_CLIS " == *" $1 "* ]]; }
# The ones installed with mise (Claude Code has its own installer).
mise_clis() { local t; for t in codex opencode; do want "$t" && echo "$t"; done; return 0; }

mod_install() {
  if want claude; then
    if [[ -x $BIN_DIR/claude ]]; then
      ok "Claude Code $("$BIN_DIR/claude" --version 2>/dev/null | head -1) (updates itself)"
    else
      step "installing Claude Code (native installer; it keeps itself up to date)"
      run_installer https://claude.ai/install.sh bash
    fi
  fi
  local t
  for t in $(mise_clis); do
    if ! mise_has "$t"; then
      step "installing $t with mise"
      mise_global "$t@latest"
    fi
    ok "$t $(mise_run exec -- "$t" --version 2>/dev/null | awk '{print $NF}')"
  done
  # Agents taken out of AI_CLIS since the last run.
  for t in codex opencode; do
    want "$t" || ! mise_has "$t" || { mise_unglobal "$t"; ok "removed $t (not in AI_CLIS)"; }
  done
  hint "log in per account with the accounts module (dev/setup.sh accounts), not here"
  return 0
}

mod_update() {
  if want claude && [[ -x $BIN_DIR/claude ]]; then "$BIN_DIR/claude" update || true; fi
  local -a clis
  mapfile -t clis < <(mise_clis)
  ((${#clis[@]} == 0)) || mise_run upgrade "${clis[@]}"
}

mod_remove() {
  mise_unglobal codex opencode
  rm -f "$BIN_DIR/claude"
  rm -rf "$DATA_DIR/claude"
  hint "your logins and history (~/.claude*, ~/.codex*, ~/.local/share/opencode) are kept"
}

mod_status() {
  [[ -x $BIN_DIR/claude ]] || mise_has codex || mise_has opencode || return 1
  local out="" t
  [[ ! -x $BIN_DIR/claude ]] || out="claude $("$BIN_DIR/claude" --version 2>/dev/null | awk '{print $1}')"
  for t in codex opencode; do
    mise_has "$t" && out+="${out:+, }$t $(mise_run exec -- "$t" --version 2>/dev/null | awk '{print $NF}')"
  done
  echo "$out"
}
