#!/usr/bin/env bash
# desc: Go toolchain (and gopls for agents' code navigation)
# default: on
# needs: mise
# size: ~500 MB

mod_install() {
  mise_global "go@$GO_VERSION"
  mise_global go:golang.org/x/tools/gopls@latest 2>/dev/null || warn "gopls not installed (optional)"
  ok "$(mise_run exec -- go version)"
  return 0
}
mod_update() { mise_run upgrade go go:golang.org/x/tools/gopls; }
mod_remove() { mise_unglobal go:golang.org/x/tools/gopls go; }
mod_status() { mise_has go || return 1; mise_run exec -- go version; }
