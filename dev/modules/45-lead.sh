#!/usr/bin/env bash
# desc: Lead agent: a T3 project with standing orders that keeps your other agents moving
# default: on
# needs: t3code accounts
# size: tiny

lead_dir() { load_accounts; echo "$CODE_DIR/$DEFAULT_ACCOUNT/_lead"; }

UNIT=homelab-lead-check
UNIT_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
user_systemd() { systemctl --user show-environment >/dev/null 2>&1; }

# The lead's alarm clock: lead-check (no AI) every few minutes, which wakes the
# lead only when a thread finished, failed, waits for you or stalled.
install_timer() {
  mkdir -p "$UNIT_DIR"
  cat >"$UNIT_DIR/$UNIT.service" <<EOF
# Managed by homelab dev/setup.sh lead.
[Unit]
Description=Wake the lead agent when a T3 thread needs it
After=t3code.service

[Service]
Type=oneshot
ExecStart=$BIN_DIR/lead-check --wake
Nice=10
EOF
  cat >"$UNIT_DIR/$UNIT.timer" <<EOF
# Managed by homelab dev/setup.sh lead. Interval: LEAD_CHECK_EVERY in dev.conf.
[Unit]
Description=Check T3 threads for the lead agent every $LEAD_CHECK_EVERY

[Timer]
OnBootSec=3min
OnUnitActiveSec=$LEAD_CHECK_EVERY
AccuracySec=30s

[Install]
WantedBy=timers.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now "$UNIT.timer" >/dev/null 2>&1
  manifest_set lead description "Lead agent: wakes the lead when a T3 thread needs it" unit "user:$UNIT.timer" parent t3code
}

remove_timer() {
  systemctl --user disable --now "$UNIT.timer" >/dev/null 2>&1 || true
  rm -f "$UNIT_DIR/$UNIT.service" "$UNIT_DIR/$UNIT.timer"
  systemctl --user daemon-reload 2>/dev/null || true
  manifest_del lead
}

mod_install() {
  load_accounts
  [[ -n $DEFAULT_ACCOUNT ]] || die "no accounts yet: run dev/setup.sh accounts"
  local dir; dir=$(lead_dir)
  mkdir -p "$dir"
  if [[ ! -f $dir/LEAD.md ]]; then
    cp "$DEV_DIR/templates/LEAD.md" "$dir/LEAD.md"
    ok "wrote $dir/LEAD.md: the lead's standing orders (edit them)"
  else
    ok "keeping your $dir/LEAD.md"
  fi
  # Claude Code reads CLAUDE.md at start, and "@LEAD.md" pulls the orders in
  # with it; Codex and opencode read AGENTS.md, a link to the orders. Either way
  # the lead starts with its orders loaded, without spending a turn reading them.
  # Files from older versions (a one-line "Read LEAD.md") are replaced.
  local old='Read LEAD.md and follow it: it is your job description.'
  if [[ ! -e $dir/CLAUDE.md ]] || [[ $(<"$dir/CLAUDE.md") == "$old" ]]; then
    printf '@LEAD.md\n' >"$dir/CLAUDE.md"
  fi
  if [[ ! -e $dir/AGENTS.md ]] || [[ ! -L $dir/AGENTS.md && $(<"$dir/AGENTS.md") == "$old" ]]; then
    ln -sfn LEAD.md "$dir/AGENTS.md"
  fi
  if [[ ! -d $dir/.git ]]; then
    git -C "$dir" init -q
    git -C "$dir" add -A
    git -C "$dir" -c user.useConfigOnly=false commit -qm "Lead agent standing orders" || true
  fi

  # Agents that T3 runs get T3's own tools (start, message and read threads,
  # schedule tasks, hand work to a linked Mac), so the lead needs no extra setup.
  local t3=$BIN_DIR/t3 i
  # A freshly started service takes a few seconds to answer.
  for ((i = 0; i < 30; i++)); do
    curl -fsS -o /dev/null "http://127.0.0.1:${T3CODE_PORT:-3773}/" 2>/dev/null && break
    sleep 1
  done
  if "$t3" thread list --project "$dir" >/dev/null 2>&1; then
    ok "the lead is a project in T3"
  elif "$t3" project add --title Lead "$dir" >/dev/null 2>&1; then
    ok "added the lead to T3 as the project \"Lead\""
  else
    warn "couldn't add the project to T3 (is it running? t3 service status); add $dir in the app"
  fi

  link_bin lead-check lead-pr
  # Wake on changes when this server's T3 and systemd allow it; otherwise the
  # T3 scheduled heartbeat (the lead then checks every thread on each run).
  local why="" heartbeat
  if ! user_systemd; then
    why="no systemd user manager here"
  elif why=$("$BIN_DIR/lead-check" --probe); then
    why=""
  fi
  if [[ -z $why ]]; then
    install_timer
    "$BIN_DIR/lead-check" --changes >/dev/null 2>&1 || true   # takes stock of the threads there now
    ok "lead-check runs every $LEAD_CHECK_EVERY and wakes the lead only when a thread needs it (no AI usage otherwise)"
    heartbeat="  2. No heartbeat needed: lead-check wakes the lead. If you added T3's scheduled
     heartbeat before, delete it (T3: scheduled tasks)."
  else
    remove_timer
    warn "lead-check can't run here, so the lead needs T3's scheduled heartbeat:"
    hint "$why"
    heartbeat="  2. Heartbeat: in T3, add a scheduled task for the Lead project: every 15 minutes,
     in the project checkout, destination \"One thread, continuing the conversation\",
     prompt: Heartbeat: follow LEAD.md"
  fi

  say "Finish setting up the lead (once)"
  cat <<MSG
  1. On the phone, open the project "Lead" in T3 and start a thread there
     (Claude or Codex, Auto-accept edits). Pick a cheaper, faster model
     (e.g. Sonnet or Haiku, a Codex mini): the lead triages and delegates,
     the workers it starts do the heavy work. Talk to it like a person:
     "in ~/code/work/shop keep these 3 tasks moving, tell me when CI is green".
$heartbeat
  3. Protect your main branches on GitHub (Settings > Branches), so nothing
     reaches main without your review and merge.
MSG
  return 0
}

# Checks the server again (after a T3 update lead-check may work) and the interval.
mod_update() { mod_install >/dev/null; mod_status; }

mod_remove() {
  local dir; dir=$(lead_dir)
  remove_timer
  unlink_bin lead-check lead-pr
  "$BIN_DIR/t3" project remove "$dir" >/dev/null 2>&1 && ok "removed the Lead project from T3 (its threads stay in T3's history)"
  hint "kept your orders in $dir (delete the folder by hand if you want it gone);"
  hint "if you made one, delete the heartbeat in T3's scheduled tasks"
}

mod_status() {
  local dir; dir=$(lead_dir)
  [[ -f $dir/LEAD.md ]] || return 1
  "$BIN_DIR/t3" thread list --project "$dir" >/dev/null 2>&1 || return 1
  if systemctl --user is-active --quiet "$UNIT.timer" 2>/dev/null; then
    echo "$dir, lead-check every $(sed -n 's/^OnUnitActiveSec=//p' "$UNIT_DIR/$UNIT.timer")"
  else
    echo "$dir, on T3's heartbeat"
  fi
}
