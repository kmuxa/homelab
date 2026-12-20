# Sessions: one tmux session per project, from Ghostty

Type `t` in any terminal tab and you're on the server, in a tmux session named after the
folder you're in. Every tab opened in the same project lands in the same session; another
project gets its own. Sessions keep running when you close the tab, quit the terminal or
restart your computer, and they come back after the server restarts.

It's one script, [`tools/sessions/setup.sh`](../tools/sessions/setup.sh). You run it on
**your computer**, and it sets up both sides:

| Where | What it sets up |
|---|---|
| **▶ YOUR COMPUTER** (macOS or Linux) | the `t` command (you can pick another name), Tab completion of session names in zsh and bash, and **Ghostty**: reopen windows and tabs after a restart (macOS) |
| **▶ SERVER** (over SSH) | tmux (installed if missing), saving sessions every 15 minutes and bringing them back after a reboot ([tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect) and [tmux-continuum](https://github.com/tmux-plugins/tmux-continuum)), scrolling with the mouse wheel, copying to your computer's clipboard, 50,000 lines of scrollback, the session name in the tab title, and Ghostty's colours and features inside tmux |

> **Made for Ghostty.** The command and everything on the server work in any terminal.
> Only the part that reopens your tabs after a restart, and the terminal type it copies to
> the server, are Ghostty's. Using another terminal? See [Other terminals](#other-terminals).

It works with any Unix server you reach over SSH, not only a home lab one. Windows isn't
supported yet.

## Set it up

**▶ YOUR COMPUTER.** You need to be able to log in to the server with `ssh NAME`
([guide step 5](guide.md#5-first-login-and-ssh-keys) sets this up as `ssh homelab`). Then,
from a copy of this project:

```bash
tools/sessions/setup.sh
```

Or without a copy, download the one file:

```bash
curl -fsSLo /tmp/sessions-setup.sh https://raw.githubusercontent.com/kmuxa/homelab/main/tools/sessions/setup.sh
bash /tmp/sessions-setup.sh
```

It asks four things, then sets up your computer and the server. Press Enter to keep the
value in brackets:

| Question | Default | Notes |
|---|---|---|
| Server to connect to | `homelab` if that's in your `~/.ssh/config` | a `Host` from `~/.ssh/config`, or `user@address` |
| Command to type | `t` | it won't take a name that's already a command |
| Projects folder on the server | `code` (`~/code`) | a new session starts in the project's folder there, when it has one |
| Reopen Ghostty's windows and tabs after a restart | yes | macOS only: Ghostty can't do this on Linux yet |

Open a new tab afterwards, so your shell finds the command.

## Use it

| To | Type |
|---|---|
| Open the session for this project | `t` (the name is the git repository's folder, or the current folder; in your home folder it's `main`) |
| Open a session by name | `t NAME` (Tab completes the names). If there's none by that name, it lists the ones there are, in case it's a typo, and asks before starting one |
| See all sessions | `t -l` |
| Pick one from a list | `t -p` (with [fzf](https://github.com/junegunn/fzf) if you have it) |
| Use another server once | `t -H OTHER-SERVER` |
| Switch sessions while in tmux | **Ctrl+b** then **s** |

A new session for a project starts in the same folder on the server when it exists (for
`~/code/acme/api` on your computer: `~/code/acme/api`, then `~/code/api`, then
`~/code/*/api`), otherwise in your home folder.

### Leaving and ending

| To | Do |
|---|---|
| **Leave, and keep it running** | **Ctrl+b** then **d**. Closing the tab, quitting Ghostty or losing the connection does the same |
| **End a session** | `t -k NAME`, or `t -k` to pick one. Typing `exit` in its last window ends it too |
| End every session | `ssh SERVER tmux kill-server` |

Don't type `exit` to leave. It closes the window, and in the last window it ends the session.

### Scrolling, copying and keys

tmux keeps each window's output itself, so scrolling and copying go through tmux, not
Ghostty. Without the mouse turned on in tmux, the wheel sends arrow keys and steps through
your shell's history instead of scrolling; the setup turns it on (unless your own
`tmux.conf` sets `mouse`).

| To | Do |
|---|---|
| Scroll back | the mouse wheel or trackpad. Scrolling back to the bottom returns to normal, or press **q** |
| Scroll with keys | **Ctrl+b** then **[**, then arrows or **PgUp**/**PgDn**; **q** to stop |
| Copy | drag over the text: it goes to your computer's clipboard when you let go |
| Use Ghostty's own selection | hold **Shift** while you drag or click (to select across panes or open a link, for example) |
| Search back through the output | **Ctrl+b** then **[**, then **Ctrl+r** (or **?** with vi keys), type, **Enter** |
| Paste | **Cmd+V** as usual |

Other tmux keys worth knowing (all start with **Ctrl+b**, then the key):

| Key | Does |
|---|---|
| **d** | leave the session running |
| **s** | switch to another session |
| **c** / **n** / **p** / **0**–**9** | new window / next / previous / window number |
| **%** / **"** | split side by side / top and bottom; arrows move between panes |
| **z** | make this pane full size, and back |
| **Ctrl+s** / **Ctrl+r** | save the sessions now / bring back the last save |
| **?** | list every key |

## What survives what

| When | What happens |
|---|---|
| You close a tab, quit the terminal, or the connection drops | Nothing is lost: the sessions run on the server. `t` takes you back |
| Your computer restarts | The same. Ghostty reopens your windows and tabs, each in its folder, as local shells. Type `t` in each to get back into its session |
| The server restarts | The sessions are saved every 15 minutes. The first `t` after the restart brings them all back: windows, panes, folders and what was on the screen. Programs that were running (a dev server, an agent) are not restarted |

Ghostty saves its windows when you quit it (**Cmd+Q**) or the Mac restarts. To pick up a
changed setting without quitting, reload it with **Cmd+Shift+,**.

## Update or change your answers

Run it again. It never touches anything of yours; it only rewrites its own files and the
lines it added (marked `homelab-sessions`):

```bash
git pull && tools/sessions/setup.sh          # asks again; your last answers are the defaults
tools/sessions/setup.sh --yes                # same answers, no questions
```

Your answers are in `~/.config/homelab-sessions/config`.

## Where things go

| Where | What |
|---|---|
| your computer | the command in `~/.local/bin`; settings in `~/.config/homelab-sessions/`; one line in `~/.zshrc` (or `~/.bashrc`, `~/.bash_profile` on macOS); one line in Ghostty's config, loading `~/.config/ghostty/homelab-sessions.ghostty` |
| the server | a copy of the script in `~/.local/share/homelab-sessions/`; tmux settings in `~/.config/tmux/homelab-sessions.conf`, loaded by one line in your `tmux.conf`; plugins in `~/.local/share/tmux/plugins/`; saved sessions in `~/.local/share/tmux/resurrect/` |

Your own tmux settings stay in your `tmux.conf` (`~/.tmux.conf` or
`~/.config/tmux/tmux.conf`). If you set `status-right`, set it **before** the
`homelab-sessions` line, because session saving hooks into it. Already load tmux-resurrect or
tmux-continuum yourself, with TPM for example? The script sees that and uses yours.

To run only the server part, on the server: `bash setup.sh --server`.

## Undo

```bash
tools/sessions/setup.sh --uninstall
```

It removes the command, its lines in your shell, Ghostty and tmux settings, and the
plugins, here and on the server. Running sessions keep running, and saved sessions are kept.

## Other terminals

The command and the server side work as they are. Two things are Ghostty's:

- **Reopening tabs after a restart.** Each terminal does it its own way. On macOS, Terminal.app
  and iTerm2 follow *System Settings > Desktop & Dock > Close windows when quitting an
  application* (turn it off). For kitty, WezTerm and others, see their docs on sessions or
  startup layouts. Your tmux sessions are on the server either way: `t` in a tab gets you back.
- **The terminal type.** The script copies Ghostty's (`xterm-ghostty`) to the server so
  programs there draw properly. Most other terminals use `xterm-256color`, which every server
  already knows.

## Troubleshooting

| Problem | Fix |
|---|---|
| `t: command not found` | open a new tab; or add `~/.local/bin` to your `PATH` |
| `missing or unsuitable terminal: xterm-ghostty` | run the setup again so it copies Ghostty's terminal type to the server (it needs `tic`, from ncurses) |
| Sessions are gone after logging out | the server's systemd ends your programs at logout; the setup warns about this. Set `KillUserProcesses=no` in `/etc/systemd/logind.conf` and reboot |
| Sessions didn't come back after a server restart | they're saved every 15 minutes, so a newer one may not have been saved yet. Save by hand with **Ctrl+b** then **Ctrl+s**; restore with **Ctrl+b** then **Ctrl+r** |
| The mouse wheel steps through earlier commands instead of scrolling | tmux's mouse is off: run the setup again, or if your `tmux.conf` sets `mouse off`, change it to `set -g mouse on` |
| Tab doesn't complete session names (zsh) | your `.zshrc` doesn't turn on completion: add `autoload -Uz compinit && compinit` before the `homelab-sessions` line |

> **Tested on:** macOS with Ghostty 1.4 and tmux 3.5, against a stand-in server on the same
> Mac. Not yet run against a real Ubuntu server over SSH, or from a Linux computer.
> Reports are welcome.
