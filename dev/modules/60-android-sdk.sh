#!/usr/bin/env bash
# desc: Android SDK (command-line tools, adb), plus Google's android CLI for agents
# default: on
# needs: jvm
# size: ~1 GB+

REPO_XML=https://dl.google.com/android/repository/repository2-3.xml
SDKM=$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager

sdk() { export ANDROID_HOME; mise_run exec -- "$SDKM" --sdk_root="$ANDROID_HOME" "$@"; }

mod_check() {
  if [[ $(arch) != amd64 && ${ANDROID_ON_ARM:-no} != yes ]]; then
    bad "Google publishes the Android build tools (adb, aapt2, emulator) for Linux on x86_64 only"
    hint "on this $(arch) server Gradle builds fail at aapt2. Use an x86_64 server for Android,"
    hint "or set ANDROID_ON_ARM=yes in ~/.config/homelab-dev/dev.conf to install anyway"
    return 1
  fi
  has unzip || { bad "unzip is missing: sudo apt install unzip"; return 1; }
  return 0
}

install_cmdline_tools() {
  local xml zip url sha tmp
  tmp=$(mktemp -d)
  step "finding the latest Android command-line tools"
  fetch "$REPO_XML" "$tmp/repo.xml"
  # The cmdline-tools;latest package, Linux archive: its file name and SHA-1.
  xml=$(awk '/<remotePackage path="cmdline-tools;latest">/,/<\/remotePackage>/' "$tmp/repo.xml")
  url=$(grep -oE 'commandlinetools-linux-[0-9]+_latest\.zip' <<<"$xml" | head -1)
  sha=$(grep -B2 "$url" <<<"$xml" | grep -oE '<checksum type="sha1">[0-9a-f]+' | grep -oE '[0-9a-f]{40}' | head -1)
  [[ -n $url && -n $sha ]] || { rm -rf "$tmp"; die "couldn't read the download list from Google"; }
  step "downloading $url"
  zip=$tmp/$url
  fetch "https://dl.google.com/android/repository/$url" "$zip"
  echo "$sha  $zip" | sha1sum -c --quiet - || { rm -rf "$tmp"; die "checksum mismatch for $url"; }
  unzip -q "$zip" -d "$tmp/x"
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  rm -rf "$ANDROID_HOME/cmdline-tools/latest"
  mv "$tmp/x/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
  rm -rf "$tmp"
  ok "command-line tools in $ANDROID_HOME"
}

mod_install() {
  [[ -x $SDKM ]] || install_cmdline_tools
  step "accepting the SDK licenses (Gradle then downloads the platforms a project needs)"
  { yes 2>/dev/null || true; } | sdk --licenses >/dev/null
  local p
  for p in $ANDROID_PACKAGES; do
    # A package "a;b" lives in $ANDROID_HOME/a/b.
    [[ -d $ANDROID_HOME/${p//;//} ]] && continue
    step "installing $p"
    sdk --install "$p" >/dev/null
  done
  block_set "$(login_file)" android "$(cat <<EOF
export ANDROID_HOME="$ANDROID_HOME"
export PATH="\$ANDROID_HOME/cmdline-tools/latest/bin:\$ANDROID_HOME/platform-tools:\$ANDROID_HOME/emulator:\$PATH"
EOF
)"
  ok "$("$ANDROID_HOME/platform-tools/adb" version 2>/dev/null | head -1 || echo 'adb not installed')"

  # The command-line tools include Google's agent-friendly android CLI
  # (android sdk, android emulator, android docs, android init).
  if [[ $ANDROID_CLI == yes && -x $ANDROID_HOME/cmdline-tools/latest/bin/android ]]; then
    [[ -f $HOME/.androidrc ]] || echo "--sdk=$ANDROID_HOME" >"$HOME/.androidrc"
    ok "Google's android CLI: $("$ANDROID_HOME/cmdline-tools/latest/bin/android" --version 2>/dev/null | head -1)"
    hint "give an agent the android skill: cd into a project and run: android init"
  fi
  return 0
}

mod_update() {
  sdk --update
  :
}

mod_remove() {
  if interactive && ! ask "Delete the SDK in $ANDROID_HOME (all platforms and system images)?" n; then
    block_del "$(login_file)" android
    hint "kept $ANDROID_HOME; only removed it from your PATH"
    return 0
  fi
  rm -rf "$ANDROID_HOME"
  block_del "$(login_file)" android
  rm -f "$HOME/.androidrc"
}

mod_status() {
  [[ -x $SDKM ]] || return 1
  echo "$ANDROID_HOME ($("$ANDROID_HOME/platform-tools/adb" version 2>/dev/null | head -1 || echo 'no adb'))"
}
