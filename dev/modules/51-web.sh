#!/usr/bin/env bash
# desc: Web: Node.js LTS plus pnpm (add bun etc. with WEB_TOOLS in dev.conf)
# default: on
# needs: mise
# size: ~200 MB

mod_check() {
  # Node's Linux builds need libatomic, which minimal Ubuntu installs leave out.
  if ! grep -q 'libatomic\.so\.1' <<<"$(ldconfig -p 2>/dev/null)"; then
    bad "libatomic1 is missing (Node needs it): sudo apt install libatomic1"
    hint "or from ${DEV_DIR%/dev}: ./setup.sh --tags dev -e dev_enabled=true"
    return 1
  fi
  return 0
}

mod_install() {
  local t
  mise_global "node@$NODE_VERSION"
  for t in $WEB_TOOLS; do mise_global "$t@latest"; done
  ok "node $(mise_run exec -- node --version)${WEB_TOOLS:+, $WEB_TOOLS}"
  hint "preview a dev server on your phone: sudo tailscale serve --bg --https=8443 http://127.0.0.1:5173"
  return 0
}
mod_update() {
  # shellcheck disable=SC2086
  mise_run upgrade node $WEB_TOOLS
}
mod_remove() {
  # shellcheck disable=SC2086
  mise_unglobal node $WEB_TOOLS
}
mod_status() { mise_has node || return 1; echo "node $(mise_run exec -- node --version) $WEB_TOOLS"; }
