#!/usr/bin/env bash
# desc: Lead agent: a T3 project with standing orders that keeps your other agents moving
# default: on
# needs: t3code accounts
# size: tiny

lead_dir() { load_accounts; echo "$CODE_DIR/$DEFAULT_ACCOUNT/_lead"; }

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
  # Both Claude Code (CLAUDE.md) and Codex/opencode (AGENTS.md) read these at start.
  local f
  for f in CLAUDE.md AGENTS.md; do
    [[ -f $dir/$f ]] || printf 'Read LEAD.md and follow it: it is your job description.\n' >"$dir/$f"
  done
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

  say "Finish setting up the lead (once)"
  cat <<MSG
  1. On the phone, open the project "Lead" in T3 and start a thread there
     (Claude or Codex, Auto-accept edits). Talk to it like a person:
     "in ~/code/work/shop keep these 3 tasks moving, tell me when CI is green".
  2. Heartbeat: in T3, add a scheduled task for the Lead project: every 15 minutes,
     in the project checkout, destination "One thread, continuing the conversation",
     prompt: Heartbeat: follow LEAD.md
  3. Protect your main branches on GitHub (Settings > Branches), so nothing
     reaches main without your review and merge.
MSG
  return 0
}

mod_update() { ok "nothing to update (edit LEAD.md to change the lead)"; }

mod_remove() {
  local dir; dir=$(lead_dir)
  "$BIN_DIR/t3" project remove "$dir" >/dev/null 2>&1 && ok "removed the Lead project from T3 (its threads stay in T3's history)"
  hint "kept your orders in $dir (delete the folder by hand if you want it gone);"
  hint "delete the heartbeat in T3's scheduled tasks"
}

mod_status() {
  local dir; dir=$(lead_dir)
  [[ -f $dir/LEAD.md ]] || return 1
  "$BIN_DIR/t3" thread list --project "$dir" >/dev/null 2>&1 || return 1
  echo "$dir"
}
