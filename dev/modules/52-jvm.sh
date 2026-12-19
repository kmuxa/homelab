#!/usr/bin/env bash
# desc: Java (JDK) for Android and Kotlin Multiplatform, with Gradle memory caps
# default: on
# needs: mise
# size: ~350 MB

# Gradle daemons are the biggest memory users on a small server: cap them and
# let them exit when idle. Every build that runs while the others are busy
# starts its own daemon, so the cap is per build. Kotlin compiles inside the
# Gradle daemon (in-process) instead of in a second daemon with its own heap.
# Projects use their own Gradle wrapper, so no global Gradle or Kotlin is installed.
gradle_settings() {
  local xmx=$GRADLE_XMX mem workers
  if [[ -z $xmx ]]; then
    mem=$(mem_mb)
    xmx=$((mem / 4))
    ((xmx < 1024)) && xmx=1024
    ((xmx > 4096)) && xmx=4096
    xmx="${xmx}m"
  fi
  # Half the cores per build, so two builds (or a build and the agents) fit.
  workers=$(($(nproc) / 2))
  ((workers >= 1)) || workers=1
  mkdir -p "$HOME/.gradle"
  block_set "$HOME/.gradle/gradle.properties" jvm "$(cat <<EOF
# Values here win over a project's own gradle.properties. Change GRADLE_XMX in
# ~/.config/homelab-dev/dev.conf and run: dev/setup.sh jvm
org.gradle.jvmargs=-Xmx$xmx -XX:MaxMetaspaceSize=512m -XX:+UseParallelGC -Dfile.encoding=UTF-8
kotlin.compiler.execution.strategy=in-process
org.gradle.daemon.idletimeout=600000
org.gradle.workers.max=$workers
org.gradle.caching=true
org.gradle.parallel=true
# iOS targets can't build on Linux: skip them quietly (the Mac builds them).
kotlin.native.ignoreDisabledTargets=true
EOF
)"
}

mod_install() {
  mise_global "java@$JAVA_VERSION"
  ok "$(mise_run exec -- java -version 2>&1 | head -1)"
  gradle_settings
  return 0
}
mod_update() { mise_run upgrade java; gradle_settings; }
mod_remove() {
  mise_unglobal java
  block_del "$HOME/.gradle/gradle.properties" jvm
}
mod_status() { mise_has java || return 1; mise_run exec -- java -version 2>&1 | head -1; }
