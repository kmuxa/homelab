#!/usr/bin/env bash
# Sourced by dev/bin commands that connect to your other Tailscale devices.

# tailnet_addr NAME: the device's Tailscale address (100.x), or NAME unchanged
# if Tailscale doesn't know it. It asks Tailscale rather than DNS, because names
# don't resolve on a server that ignores Tailscale's DNS (accept-dns=false),
# which running your own DNS server there needs (AdGuard Home sets it).
tailnet_addr() {
  local name=${1%.} n ip
  if [[ ! $name =~ ^[0-9.]+$ && $name != *:* ]] && command -v tailscale >/dev/null; then
    for n in "$name" "${name%%.*}"; do
      ip=$(tailscale ip -4 "$n" 2>/dev/null | head -n1) || ip=""
      [[ -z $ip ]] || { echo "$ip"; return 0; }
    done
  fi
  echo "$name"
}
