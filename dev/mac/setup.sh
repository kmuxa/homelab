#!/usr/bin/env bash
# Prepare your Mac to build and run iOS apps for the homelab dev server.
# Run it ON THE MAC, as your normal user. Safe to run again.
#   dev/mac/setup.sh                    check and set up
#   dev/mac/setup.sh --authorize "KEY"  also let the server log in (key from: mac-build setup)
#   dev/mac/setup.sh --keep-awake       don't sleep while on power (laptops: lid open)
#   dev/mac/setup.sh --no-keep-awake    undo --keep-awake
#   dev/mac/setup.sh --check            only check, change nothing
set -euo pipefail

if [[ -t 1 ]]; then G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' B=$'\e[1m' D=$'\e[2m' O=$'\e[0m'; else G="" Y="" R="" B="" D="" O=""; fi
ok() { printf '  %s✓%s %s\n' "$G" "$O" "$*"; }
warn() { printf '  %s!%s %s\n' "$Y" "$O" "$*"; }
bad() { printf '  %s✗%s %s\n' "$R" "$O" "$*"; }
hint() { printf '    %s%s%s\n' "$D" "$*" "$O"; }
say() { printf '\n%s== %s ==%s\n' "$B" "$*" "$O"; }

CHECK=0 AUTH_KEY="" AWAKE=""
while (($#)); do
  case $1 in
    --check) CHECK=1 ;;
    --authorize) AUTH_KEY=${2:?--authorize needs the key}; shift ;;
    --keep-awake) AWAKE=on ;;
    --no-keep-awake) AWAKE=off ;;
    -h | --help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option $1 (see --help)" >&2; exit 64 ;;
  esac
  shift
done
[[ $(uname -s) == Darwin ]] || { echo "Run this on your Mac. On the server use dev/setup.sh" >&2; exit 1; }
AGENT=$HOME/Library/LaunchAgents/dev.homelab.keepawake.plist

say "Xcode"
if xcodebuild -version >/dev/null 2>&1; then
  ok "$(xcodebuild -version | head -1)"
  runtimes=$(xcrun simctl list runtimes 2>/dev/null || true)
  if grep -q '^iOS' <<<"$runtimes"; then
    ok "iOS simulator: $(grep '^iOS' <<<"$runtimes" | head -1 | cut -d' ' -f1-2)"
  else
    bad "no iOS simulator runtime"; hint "xcodebuild -downloadPlatform iOS"
  fi
  if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    warn "Xcode's first-launch setup isn't done"; hint "sudo xcodebuild -runFirstLaunch"
  fi
else
  bad "Xcode is not installed (the Command Line Tools alone can't build iOS apps)"
  hint "install Xcode from the App Store, open it once, then run this again"
fi

say "Tailscale"
if command -v tailscale >/dev/null || [[ -d /Applications/Tailscale.app ]]; then
  ok "installed$(tailscale status >/dev/null 2>&1 && echo ' and connected')"
else
  bad "not installed"; hint "install it from https://tailscale.com/download/mac and log in with the server's account"
fi

say "Remote Login (SSH), so the server can run builds"
if nc -z -G 2 127.0.0.1 22 >/dev/null 2>&1; then ok "on"; else
  bad "off"; hint "System Settings > General > Sharing > Remote Login: on (only for your user)"
fi
if [[ -n $AUTH_KEY ]]; then
  if ((CHECK)); then warn "--check: not adding the key"; else
    mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
    touch "$HOME/.ssh/authorized_keys"; chmod 600 "$HOME/.ssh/authorized_keys"
    if grep -qF "$AUTH_KEY" "$HOME/.ssh/authorized_keys"; then ok "server key already allowed"; else
      echo "$AUTH_KEY" >>"$HOME/.ssh/authorized_keys"; ok "server key allowed"
    fi
  fi
fi

say "Java for Kotlin Multiplatform (via mise)"
if command -v mise >/dev/null; then
  ok "mise $(mise --version | awk '{print $1}')"
elif ((CHECK)); then warn "mise not installed"; else
  if command -v brew >/dev/null; then brew install mise; else curl -fsSL https://mise.run | sh; fi
fi
MISE=$(command -v mise || echo "$HOME/.local/bin/mise")
if [[ -x $MISE ]] && ! ((CHECK)); then
  "$MISE" use -g --quiet java@temurin-21
  ok "$("$MISE" exec -- java -version 2>&1 | head -1)"
  # Builds started over SSH use a login shell: put the shims there.
  if ! grep -q 'mise activate zsh --shims' "$HOME/.zprofile" 2>/dev/null; then
    # shellcheck disable=SC2016  # $(...) must stay literal in ~/.zprofile
    printf '\n# homelab dev: tools for non-interactive shells (SSH builds)\neval "$(%s activate zsh --shims)"\n' "$MISE" >>"$HOME/.zprofile"
    ok "added mise shims to ~/.zprofile"
  fi
fi

say "T3 Code (lets agents on the server hand iOS tasks to this Mac)"
if command -v t3 >/dev/null || [[ -x $HOME/.local/bin/t3 ]]; then
  ok "installed"
elif ((CHECK)); then warn "not installed"; else
  curl -fsSL https://t3.codes/install.sh | sh
  "$HOME/.local/bin/t3" service install || true
fi
cat <<'MSG'
    To link it with the server (once):
      1. In T3 on both machines: Settings > Labs > Linked environments: on.
      2. Here on the Mac: t3 pair --tailscale   (shows a pairing code)
      3. On the server: t3 environment link --access auto-accept-edits \
           --pairing-code CODE https://MAC-NAME.TAILNET.ts.net
    Sign the Mac in to the same T3 account (t3 up --connect) to see it in the phone app.
MSG

say "Sleep"
if [[ $AWAKE == on && $CHECK == 0 ]]; then
  mkdir -p "$(dirname "$AGENT")"
  cat >"$AGENT" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>dev.homelab.keepawake</string>
  <!-- -s: no system sleep, only while on power. Closing the lid still sleeps. -->
  <key>ProgramArguments</key><array><string>/usr/bin/caffeinate</string><string>-s</string></array>
  <key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
</dict></plist>
PLIST
  launchctl bootout "gui/$(id -u)" "$AGENT" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$AGENT"
  ok "stays awake while on power (undo: --no-keep-awake)"
elif [[ $AWAKE == off && $CHECK == 0 ]]; then
  launchctl bootout "gui/$(id -u)" "$AGENT" 2>/dev/null || true
  rm -f "$AGENT"
  ok "sleeps normally again"
elif [[ -f $AGENT ]]; then
  ok "stays awake while on power"
else
  ok "sleeps normally: iOS jobs wait until it's awake (--keep-awake to change)"
fi
echo
