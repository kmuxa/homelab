#!/usr/bin/env bash
# Template for a module. Copy it to dev/modules.local/NN-yourname.sh (that
# folder is ignored by Git, so your modules survive "git pull"), or to
# dev/modules/ if you want to contribute it. The file name gives the module
# its name (the NN- prefix sets the run order and is dropped) and the header
# lines below fill the menu.
#
# Each function runs in its own subshell with "set -Eeuo pipefail", after
# dev/lib.sh and your settings are loaded, so you can use the helpers there:
# say/step/ok/warn/bad/hint, has, ask, arch, has_kvm, fetch, run_installer,
# mise_global/mise_unglobal/mise_has, block_set/block_del, link_bin, and the
# settings from ~/.config/homelab-dev/dev.conf. End each function with an
# explicit "return 0" if its last line could be a false test. A grep that may
# find nothing, inside $(...), needs "|| true", or the module stops there.
#
# Files go in $CONF_DIR (settings), $DATA_DIR (tools, data), $STATE_DIR (logs,
# state), ${XDG_CACHE_HOME:-$HOME/.cache} (downloads) or $CODE_DIR (projects),
# never straight into the home folder; CI checks (dev/check-home-paths.sh). If a
# tool defaults to a visible ~/something, point it elsewhere here (see 50-go.sh).
#
# desc: One line saying what it sets up
# default: off
# needs: mise
# size: ~100 MB

# Optional: return 1 (after saying why) if this server can't run the module.
mod_check() {
  return 0
}

# Install or fix. Must be safe to run again: check before changing anything.
mod_install() {
  mise_global ripgrep@latest
  ok "ripgrep $(mise_run exec -- rg --version | head -1)"
}

# Update to newer versions.
mod_update() {
  mise_run upgrade ripgrep
}

# Undo mod_install. Keep the user's data (projects, logins, settings).
mod_remove() {
  mise_unglobal ripgrep
}

# Print one line about the current state. Return 0 only if installed.
mod_status() {
  mise_has ripgrep || return 1
  echo "ripgrep $(mise_run exec -- rg --version | head -1)"
}
