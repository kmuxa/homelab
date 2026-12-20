#!/usr/bin/env bash
# shellcheck disable=SC2016  # the patterns match a literal $HOME
# CI check: the setup creates no new visible folders in the home folder.
# Scripts may only use these visible names under ~ (everything else goes in
# ~/.config, ~/.local/share, ~/.local/state or ~/.cache: docs/dev.md, "Where
# things go"). Comment lines are not checked.
#   dev/check-home-paths.sh     exit 0 = fine, 1 = a script uses another one
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
ALLOWED="code apps Library"   # projects, running checkouts, the Mac's Library
# A name allowed in one file only: the code that moves it away, or detects it.
EXCEPTIONS="dev/modules/50-go.sh:go bin/homelab-move:homelab ansible/roles/preflight/tasks/main.yml:homelab tools/sessions/setup.sh:Applications"

bad=0
while IFS=: read -r file line text; do
  [[ $text =~ ^[[:space:]]*# ]] && continue
  while read -r name; do
    [[ " $ALLOWED " == *" $name "* || " $EXCEPTIONS " == *" $file:$name "* ]] && continue
    echo "$file:$line: uses ~/$name (put it under ~/.config, ~/.local/share, ~/.local/state or ~/.cache)"
    bad=1
  done < <(grep -oE '(\$HOME"?|\$\{HOME\}"?|\{\{ ?env\.HOME ?\}\}|~)/[A-Za-z0-9_][A-Za-z0-9_-]*' <<<"$text" | sed 's|.*/||' | sort -u)
done < <(git ls-files -- dev bin services ansible tools setup.sh ':!*.md' ':!dev/check-home-paths.sh' | xargs grep -nE '(\$HOME|\$\{HOME\}|env\.HOME|~)"?/[A-Za-z0-9_]' 2>/dev/null)
((bad == 0)) && echo "ok: no new visible folders in the home folder"
exit "$bad"
