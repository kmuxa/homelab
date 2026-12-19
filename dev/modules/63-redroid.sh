#!/usr/bin/env bash
# desc: redroid: Android in a Docker container, for servers without KVM
# default: off
# needs: android-sdk
# size: ~2 GB

COMPOSE=(docker compose -f "$DEV_DIR/redroid/compose.yaml")

mod_check() {
  if ! has docker || ! docker info >/dev/null 2>&1; then
    bad "Docker isn't available to you (the repo's docker step sets it up)"
    return 1
  fi
  if ! grep -qw binder /proc/filesystems && ! ls /dev/binder* >/dev/null 2>&1; then
    bad "the kernel has no binder support loaded"
    hint "fix: set dev_redroid: true in ansible/config.yml and run (from ${DEV_DIR%/dev}) ./setup.sh --tags dev -e dev_enabled=true"
    return 1
  fi
  return 0
}

mod_install() {
  "${COMPOSE[@]}" pull --quiet
  "${COMPOSE[@]}" create
  # Started on demand (restart: "no"), so it is listed but never alerts.
  manifest_set android description "redroid: Android in a container, started when needed" container redroid
  ok "created (not started). Use it with:"
  hint "docker compose -f $DEV_DIR/redroid/compose.yaml start && adb connect 127.0.0.1:5555"
  hint "stop it when done to free its RAM: docker compose -f $DEV_DIR/redroid/compose.yaml stop"
  return 0
}
mod_update() { "${COMPOSE[@]}" pull --quiet && "${COMPOSE[@]}" create --force-recreate; }
mod_remove() {
  "${COMPOSE[@]}" down
  manifest_del android
  hint "its data volume is kept (docker volume rm redroid_redroid-data)"
}
mod_status() {
  docker ps -a --format '{{.Names}} {{.State}}' 2>/dev/null | awk '$1 == "redroid" {print "redroid " $2; f = 1} END {exit !f}'
}
