# Notes for coding agents
<!-- Starter from homelab dev/templates/AGENTS.md: copy it to the project root,
     fill in the parts in brackets and commit it. Codex and opencode read
     AGENTS.md; for Claude Code add a CLAUDE.md containing just: @AGENTS.md
     Keep it short: agents read all of it at the start of every thread. -->

[One or two lines: what this project is.]

## Commands
Tools and versions come from `mise.toml`; tasks are defined there too.
Run builds and tests through `quiet`, which prints a short result and keeps
the full log in a file (shown at the end):

- build: `quiet mise run build`
- test: `quiet mise run test`
- Android on the phone: `quiet mise run phone`, then `phone shot` or
  `phone ui --brief` to check the screen
- iOS (on the Mac): `mise run ios`; exit code 75 means the Mac is asleep
  (try again later, don't wait)

Read a full log only when the short result isn't enough, and then grep it
rather than reading it whole.

## Layout
[The few folders that matter, one line each.]

## Rules
- Work on your branch and commit there; never push to main.
- [Style, naming, things never to touch.]
