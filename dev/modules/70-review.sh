#!/usr/bin/env bash
# desc: Review by hand over SSH: lazygit, delta (readable diffs) and micro (simple editor)
# default: on
# needs: mise
# size: ~60 MB

mod_install() {
  mise_global lazygit@latest delta@latest micro@latest
  # Use delta for git's diffs, unless you already chose a pager.
  if [[ -z $(git config --global core.pager || true) ]]; then
    git config --global core.pager delta
    git config --global interactive.diffFilter "delta --color-only"
    git config --global delta.navigate true
    git config --global merge.conflictStyle zdiff3
    ok "git diff and git log now show changes with delta"
  fi
  return 0
}
mod_update() { mise_run upgrade lazygit delta micro; }
mod_remove() {
  if [[ $(git config --global core.pager || true) == delta ]]; then
    git config --global --unset core.pager
    git config --global --unset interactive.diffFilter || true
  fi
  mise_unglobal lazygit delta micro
}
mod_status() { mise_has lazygit || return 1; echo "lazygit, delta, micro"; }
