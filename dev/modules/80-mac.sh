#!/usr/bin/env bash
# desc: iOS on your Mac: build, run in the simulator and screenshot from the server
# default: on
# needs:
# size: tiny

mod_check() {
  has rsync || { bad "rsync is missing: sudo apt install rsync"; return 1; }
  return 0
}

mod_install() {
  link_bin mac-build
  if [[ -f $CONF_DIR/mac.conf ]]; then
    ok "Mac set up ($(sed -n 's/^MAC_HOST=//p' "$CONF_DIR/mac.conf"))"
  else
    cat <<'MSG'
  iOS apps can only be built on a Mac. This links yours over Tailscale:
    1. On the Mac: install Xcode, Tailscale, and clone this repo.
    2. Here: mac-build setup   (it prints the one command to run on the Mac)
  With T3 Code on the Mac too (dev/mac/setup.sh installs it), agents here can
  also hand iOS tasks to the Mac directly.
MSG
    if interactive && ask "Set up the Mac connection now?" n; then "$BIN_DIR/mac-build" setup || true; fi
  fi
  return 0
}
mod_update() { ok "nothing to update"; }
mod_remove() { unlink_bin mac-build; hint "kept: ~/.config/homelab-dev/mac.conf and ~/.ssh/id_ed25519_mac"; }
mod_status() {
  [[ -L $BIN_DIR/mac-build ]] || return 1
  if [[ -f $CONF_DIR/mac.conf ]]; then echo "Mac: $(sed -n 's/^MAC_HOST=//p' "$CONF_DIR/mac.conf")"; else echo "no Mac yet (mac-build setup)"; fi
}
