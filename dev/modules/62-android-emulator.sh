#!/usr/bin/env bash
# desc: Headless Android emulator, slimmed with avdslim (needs KVM; your phone is lighter)
# default: off
# needs: android-sdk
# size: ~4 GB

sdk() { export ANDROID_HOME; mise_run exec -- "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" "$@"; }
abi() { [[ $(arch) == arm64 ]] && echo arm64-v8a || echo x86_64; }
image() { echo "system-images;android-$EMULATOR_API;google_apis;$(abi)"; }

mod_check() {
  if [[ ! -e /dev/kvm ]]; then
    bad "no /dev/kvm: this machine (or VM) has no hardware virtualisation, and the emulator would crawl"
    hint "use your phone instead (phone pair), or the redroid module"
    return 1
  fi
  if ! has_kvm; then
    bad "/dev/kvm exists but you can't use it"
    hint "fix: sudo usermod -aG kvm $USER, then log out and back in (from ${DEV_DIR%/dev}: ./setup.sh --tags dev -e dev_enabled=true does this)"
    return 1
  fi
  if (($(mem_mb) < 6000)); then
    warn "only $(mem_mb) MB of RAM: the emulator needs about 2-3 GB on top of your builds"
  fi
  return 0
}

mod_install() {
  step "installing the emulator and $(image)"
  sdk --install emulator "$(image)" >/dev/null
  mise_global github:kdbhalala/avdslim@latest
  local avdslim
  avdslim=$(mise_run which avdslim)
  ok "avdslim $("$avdslim" --version 2>/dev/null | head -1)"
  export ANDROID_HOME ANDROID_SDK_ROOT=$ANDROID_HOME
  export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH"
  if mise_run exec -- "$ANDROID_HOME/emulator/emulator" -list-avds 2>/dev/null | grep -qx "$EMULATOR_NAME"; then
    ok "virtual device $EMULATOR_NAME exists"
  else
    step "creating the slim virtual device $EMULATOR_NAME (API $EMULATOR_API, $EMULATOR_RAM MB)"
    mise_run exec -- "$avdslim" create "$EMULATOR_NAME" --api="$EMULATOR_API" --ram="$EMULATOR_RAM"
    step "baking a slim snapshot (first boot takes a few minutes)"
    mise_run exec -- "$avdslim" bake "$EMULATOR_NAME" --headless
  fi
  link_bin avd
  hint "start it when needed: avd start (stops itself after 60 minutes, or: avd start 120; avd stop to stop now)"
  return 0
}

mod_update() {
  sdk --install emulator "$(image)" >/dev/null
  mise_run upgrade github:kdbhalala/avdslim
}

mod_remove() {
  "$BIN_DIR/avd" stop 2>/dev/null || true
  unlink_bin avd
  mise_unglobal github:kdbhalala/avdslim
  sdk --uninstall "$(image)" emulator >/dev/null || true
  rm -rf "$HOME/.android/avd/$EMULATOR_NAME.avd" "$HOME/.android/avd/$EMULATOR_NAME.ini"
}

mod_status() {
  [[ -L $BIN_DIR/avd ]] || return 1
  "$BIN_DIR/avd" status 2>/dev/null || true
}
