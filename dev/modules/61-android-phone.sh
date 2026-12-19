#!/usr/bin/env bash
# desc: Your Android phone as the test device, over Tailscale (no emulator needed)
# default: on
# needs: android-sdk
# size: tiny

mod_install() {
  link_bin phone
  if [[ -f $CONF_DIR/phone.conf ]]; then
    ok "phone already paired ($(sed -n 's/^PHONE_HOST=//p' "$CONF_DIR/phone.conf"))"
  else
    cat <<'MSG'
  On the phone, once:
    1. Install Tailscale and log in; in the Tailscale admin console, turn off key
       expiry for the phone. In Android settings, let Tailscale run without battery limits.
    2. Settings > About phone > tap "Build number" 7 times; then Developer options >
       Wireless debugging: on.
  Then on the server: phone pair
MSG
    if interactive && ask "Pair the phone now?" n; then "$BIN_DIR/phone" pair || true; fi
  fi
  return 0
}
mod_update() { ok "nothing to update"; }
mod_remove() { unlink_bin phone; }
mod_status() {
  [[ -L $BIN_DIR/phone ]] || return 1
  if [[ -f $CONF_DIR/phone.conf ]]; then echo "paired with $(sed -n 's/^PHONE_HOST=//p' "$CONF_DIR/phone.conf")"; else echo "not paired yet (phone pair)"; fi
}
