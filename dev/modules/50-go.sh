#!/usr/bin/env bash
# desc: Go toolchain (and gopls for agents' code navigation)
# default: on
# needs: mise
# size: ~500 MB

GO_PATH=$DATA_DIR/go   # Go's module cache and "go install" programs; Go's default is a visible ~/go

go_run() { mise_run exec -- go "$@"; }

# Keep Go's files out of sight in ~/.local/share/go, unless you chose a GOPATH yourself.
set_gopath() {
  local cur
  cur=$(go_run env GOPATH 2>/dev/null) || return 0
  if [[ -n ${GOPATH:-} ]] || { [[ $cur != "$HOME/go" ]] && [[ $cur != "$GO_PATH" ]]; }; then
    ok "keeping your GOPATH ($cur)"
    return 0
  fi
  [[ $cur == "$GO_PATH" ]] || { go_run env -w GOPATH="$GO_PATH"; ok "Go keeps its files in $GO_PATH"; }
  # Move what an earlier Go left in ~/go.
  if [[ -d $HOME/go ]]; then
    if [[ ! -e $GO_PATH ]]; then
      mkdir -p "$(dirname "$GO_PATH")"
      mv "$HOME/go" "$GO_PATH" && ok "moved ~/go to $GO_PATH"
    else
      warn "both ~/go and $GO_PATH exist: ~/go is no longer used (delete it: chmod -R u+w ~/go && rm -rf ~/go)"
    fi
  fi
}

mod_install() {
  mise_global "go@$GO_VERSION"
  set_gopath
  mise_global go:golang.org/x/tools/gopls@latest 2>/dev/null || warn "gopls not installed (optional)"
  ok "$(go_run version)"
  return 0
}
mod_update() { mise_run upgrade go go:golang.org/x/tools/gopls; set_gopath; }
mod_remove() {
  mise_unglobal go:golang.org/x/tools/gopls go
  hint "kept Go's downloaded modules in $GO_PATH (delete: chmod -R u+w $GO_PATH && rm -rf $GO_PATH)"
}
mod_status() { mise_has go || return 1; mise_run exec -- go version; }
