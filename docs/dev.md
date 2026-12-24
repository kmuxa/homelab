# Software development on the server

This turns the home lab server into a lean development machine where **AI agents
(Claude Code, Codex, opencode) do most of the work**. You drive them **from your
Android phone with a chat app**, not a terminal. A **lead agent** keeps the other
agents moving on your standing instructions. You can still review and code by hand
over SSH from a computer.

It covers Android, Kotlin Multiplatform (Android + iOS), Go and web. iOS apps are
built on **your Mac** over Tailscale, because only macOS can build them.

Labels are the same as in [the main guide](guide.md#how-to-read-this-guide):
**▶ SERVER**, **▶ YOUR COMPUTER**, **▶ PHONE**, **▶ MAC**.

## Contents

1. [What you get](#1-what-you-get)
2. [Install, resume, update](#2-install-resume-update)
3. [Accounts](#3-accounts)
4. [Your phone: T3 Code](#4-your-phone-t3-code)
5. [The lead agent](#5-the-lead-agent)
6. [Tools per project (mise)](#6-tools-per-project-mise)
7. [Android: test on your phone](#7-android-test-on-your-phone)
8. [iOS and Kotlin Multiplatform: your Mac](#8-ios-and-kotlin-multiplatform-your-mac)
9. [From a computer](#9-from-a-computer)
10. [Add your own module](#10-add-your-own-module)
11. [Choices and alternatives](#11-choices-and-alternatives)
12. [Troubleshooting](#12-troubleshooting)

---

## 1. What you get

| Piece | Choice | Why |
|---|---|---|
| Phone app | [**T3 Code**](https://github.com/pingdotgg/t3code) (Android app on Google Play; the server part runs as a background service) | Chat-style threads, one git worktree per task, diffs, commit and pull requests from the phone. Runs the real Claude Code, Codex and opencode CLIs with your own subscriptions. Alerts when an agent finishes or needs you. |
| Lead agent | A T3 thread with standing orders (`LEAD.md`) and T3's MCP tools, woken by `lead-check` (a script on a systemd timer) only when a thread needs it | Watches the other threads, nudges or answers them, opens PRs, and only pings you when it matters. No extra daemon, and no usage while nothing happens. |
| Agents | Claude Code, Codex, opencode | Several accounts each, picked per thread. |
| Tool versions | [**mise**](https://mise.jdx.dev): Java, Go, Node, pnpm, gh, Codex… | One small binary. Everything goes in your home folder, each project pins its own versions in `mise.toml`, and agents see the same tools you do. |
| Android | Your **own phone over Tailscale** (adb wireless debugging); optional headless emulator slimmed with [avdslim](https://github.com/kdbhalala/avdslim) | The phone costs the server nothing. The emulator needs KVM and 2–3 GB of RAM. |
| iOS | **Your Mac**: Xcode and the simulator, reached over Tailscale SSH (`mac-build`) or as a T3 linked machine | Only macOS can build iOS apps. Jobs wait while the Mac sleeps. |
| Review by hand | T3's diff view on the phone; `lazygit`, `delta`, `micro` over SSH | Small single binaries. |

Only a few things are installed system-wide (by Ansible, with sudo): build
packages, lingering for your user services, and KVM access. Everything else lives
in your home folder, and each part can be removed on its own. Docker is used only
for redroid (Android without KVM) and for whatever databases your projects need.

**Server size.** T3 Code itself uses about 330 MB of RAM when idle (measured
with T3 Code 0.1.16), and each running agent adds a few hundred MB more.
4 GB of RAM is enough for agents plus Go and web work. Android
and Kotlin builds are happier with 8 GB or more, and the emulator needs about
3 GB more. Leave 40 GB of free disk for the Android SDK and Gradle caches.
**Android needs an x86_64 server:** Google doesn't publish its Android build
tools (`aapt2`, `adb`, the emulator) for Linux on ARM.

## 2. Install, resume, update

**▶ SERVER.** The system-wide part, once:

```bash
cd ~/apps/homelab
echo 'dev_enabled: true' >> ansible/config.yml   # or: ./setup.sh --tags dev -e dev_enabled=true
./setup.sh --tags dev
```

This installs `git`, `curl`, `unzip`, `zip`, `jq`, `ripgrep`, `rsync`,
`build-essential`, `xz-utils` and `libatomic1` (`dev_packages`). It also keeps your background services running after you log out
(`loginctl enable-linger`), raises the file-watch limit, and adds you to the
`kvm` group if the machine has KVM. Log out and back in if it says so.
Add `dev_android_emulator: true` for the emulator's libraries, or
`dev_redroid: true` for redroid's kernel module.

Then the rest, as your user, without sudo:

```bash
~/apps/homelab/dev/setup.sh
```

A checklist shows the modules. Defaults are ticked, and anything a ticked module
needs is added. Keys: **Space** to tick, **Enter** to install, `q` to quit. Each
module says what it did, and what you still need to do by hand, such as logging in.
Open a new SSH session afterwards (or run `exec bash -l`), then check the result:

```bash
dev-doctor
```

Then finish by hand, in this order (each step is explained in its section):

1. **Log in** once per account: GitHub, its SSH key, Claude and Codex
   ([section 3](#3-accounts)).
2. **Connect your phone** to T3 Code ([section 4](#4-your-phone-t3-code)).
3. **Start the lead's thread** ([section 5](#5-the-lead-agent)).
4. Optional: your phone as the Android test device ([section 7](#7-android-test-on-your-phone)),
   your Mac for iOS ([section 8](#8-ios-and-kotlin-multiplatform-your-mac)).

### Connecting a phone later

If the phone wasn't ready during setup, nothing needs reinstalling. Join it to
your tailnet (install Tailscale on it and log in to the same account), and check
on the **▶ SERVER** that `tailscale status` lists it. There are then two separate
connections, and you can make either one without the other:

| To | On the server | Details |
|---|---|---|
| Chat with your agents (the T3 Code app) | `t3 pair --tailscale`, or `t3 up --connect` | [section 4](#4-your-phone-t3-code) |
| Install and test Android apps on the phone | `phone pair` the first time, `phone connect PORT` after that | [section 7](#7-android-test-on-your-phone) |

`dev-doctor` says which of the two is missing. If `t3` or `phone` isn't found,
install its module first: `~/apps/homelab/dev/setup.sh t3code android-phone`.

An agent can check with `dev-doctor` and `phone status`, and run `phone connect
PORT` or `phone pair HOST PAIRING_PORT CODE` with the numbers you read to it from
the phone. Run the `sudo` command and the T3 pairing yourself: the QR code gives
access to your agents and expires after 5 minutes.

### If something fails

Setup can be run again at any time: it keeps what is already done and picks
up where it stopped.

- A module that fails says why, and the summary at the end prints the command
  to resume with, for example `~/apps/homelab/dev/setup.sh accounts lead`. Modules
  that were skipped because they need a failed one are in that command too.
- Fix the reason first. The usual ones: no network (just run it again); a
  missing system package (`./setup.sh --tags dev` from `~/apps/homelab`, see above);
  a module that can't run on this machine, such as Android on an ARM server
  (untick it). Then run the printed command.
- A login or pairing step you skipped or that failed can be done later on its
  own: each section below gives its command (`acct NAME …`, `t3 pair
  --tailscale`, `phone pair`, `mac-build setup`).
- `dev-doctor` checks everything and prints a fix for each problem it finds;
  `./setup.sh --status` shows what is installed.
- Section 12 lists known problems and their fixes.

### Updating

```bash
cd ~/apps/homelab && git pull
./setup.sh                              # if the server part changed (CHANGELOG.md says)
~/apps/homelab/dev/setup.sh --update
exec bash -l
dev-doctor -q
```

`--update` upgrades the tools, T3 Code (`t3 update`), the agents and the SDK,
rewrites the settings the modules manage (Gradle memory, the `gh` wrapper),
links new commands and checks the lead again. A new module from the update
isn't installed until you pick it (`~/apps/homelab/dev/setup.sh` shows the menu).
Your own files are never overwritten: if the update notes changed defaults for
`LEAD.md`, compare and copy what you want:

```bash
diff ~/code/NAME/_lead/LEAD.md ~/apps/homelab/dev/templates/LEAD.md
```

If an update fails partway, run the same command again.

| Command (in `~/apps/homelab/dev`) | Does |
|---|---|
| `./setup.sh` | menu |
| `./setup.sh go web` | install named modules, plus what they need |
| `./setup.sh --all` | every default module |
| `./setup.sh --list` / `--status` | what exists / what's installed |
| `./setup.sh --update [NAME…]` | update installed modules |
| `./setup.sh --remove NAME…` | remove modules; your projects, logins and settings stay. A module that others still need is kept until those go too |
| `./setup.sh --repair` | point the commands and the `gh` wrapper at this checkout, after it moved (`bin/homelab-move` runs it for you) |

| Module | Default | Gives you |
|---|---|---|
| `mise` | on | mise, with shims on the login PATH so agents find every tool |
| `ai-clis` | on | Claude Code (native installer, updates itself), Codex, opencode (pick with `AI_CLIS`) |
| `accounts` | on | git identities, SSH keys, `gh`, folders for each account's AI logins, `acct` |
| `t3code` | on | T3 Code as a user service, phone pairing, T3 Connect |
| `lead` | on | the lead agent's project and orders |
| `go`, `web`, `jvm` | on | Go + gopls; Node LTS + pnpm; JDK 21 + Gradle memory caps |
| `android-sdk` | on | SDK command-line tools, adb, Google's `android` CLI (x86_64 only) |
| `android-phone` | on | the `phone` command |
| `mac` | on | the `mac-build` command |
| `review` | on | lazygit, delta, micro |
| `android-emulator` | off | headless emulator (avdslim), the `avd` command |
| `redroid` | off | Android in a container, for machines without KVM |

Settings, all optional: copy [`dev/templates/dev.example.conf`](../dev/templates/dev.example.conf)
to `~/.config/homelab-dev/dev.conf` to change versions, which agents to install,
Gradle memory, how many builds run at once, the SDK path or the emulator.

### Where things go

Nothing new appears in your home folder except `~/code`:

| What | Where |
|---|---|
| your projects | `~/code/NAME/REPO` |
| settings (`dev.conf`, `accounts.conf`, …) | `~/.config/homelab-dev/` |
| tools (mise, Go, Node, Java…), Android SDK | `~/.local/share/` (mise, `android-sdk`), commands in `~/.local/bin` |
| Go's module cache and `go install` programs | `~/.local/share/go` (setup moves an old `~/go` there) |
| logs and state (`quiet` logs, lead-check) | `~/.local/state/homelab-dev/` |
| AI logins | `~/.claude-NAME`, `~/.codex_NAME`, `~/.config/gh-NAME` |
| builds copied to the Mac | `~/Library/Caches/homelab-dev/builds` on the Mac |

Tools that insist on their own hidden folder keep it (`~/.gradle`, `~/.android`,
`~/.t3`).

## 3. Accounts

**The folder is the identity.** Repositories under `~/code/NAME/` commit and push
as account NAME, whether you run git or an agent does. Clone your projects
there, with SSH URLs, once the account is logged in (below):

```bash
cd ~/code/NAME && git clone git@github.com:OWNER/REPO.git
```

Then add the folder as a project in T3 ([section 4](#4-your-phone-t3-code)).
Keep the server's own running checkouts (`~/apps/homelab`, a monitoring stack) out of
`~/code`: agents work and make worktrees there, and the live setup shouldn't be
their workspace. To work on one of those repositories, clone it a second time
into `~/code/NAME/`. Outside `~/code/NAME/`,
git refuses to commit (`user.useConfigOnly`), so nothing goes out under the
wrong name.

The first run of `dev/setup.sh accounts` asks for your accounts and saves them in
`~/.config/homelab-dev/accounts.conf` (format: [`accounts.example.conf`](../dev/templates/accounts.example.conf)).
To add one later, edit that file and run `dev/setup.sh accounts` again. For each account it:

- creates the SSH key `~/.ssh/id_ed25519_NAME` and the folder `~/code/NAME/`;
- writes `~/.config/git/accounts/NAME` (name, email, and `core.sshCommand` with that
  key) and includes it for that folder (`includeIf "gitdir:…"`), so plain
  `git@github.com:…` URLs just work;
- gives `gh` its own login per account: `~/code/NAME/mise.toml` sets `GH_CONFIG_DIR`,
  and mise applies it whenever `gh` runs below that folder. T3 keeps its
  worktrees elsewhere, so a small `gh` wrapper ([`dev/wrap/gh`](../dev/wrap/gh))
  looks up the repository's main checkout and uses its account's login there
  too. A login you set yourself (`acct NAME gh …`) always wins;
- makes empty login folders for Claude (`~/.claude-NAME`) and Codex (`~/.codex_NAME`).

**▶ SERVER.** Then log in, once per account (replace `personal` with each
account's name; `acct` lists them). Each command prints a link or code to open
on your phone or computer. If one fails or times out, run it again:

```bash
acct personal gh auth login --git-protocol ssh --skip-ssh-key --scopes admin:public_key
acct personal gh ssh-key add ~/.ssh/id_ed25519_personal.pub --title homelab
acct personal claude auth login
acct personal codex login --device-auth
```

`admin:public_key` lets `gh ssh-key add` upload the key. The server has no
browser or keyring: open the printed link on your phone or computer, and gh
keeps its login in `~/.config/gh-NAME/hosts.yml`, readable only by you (the
same way Claude and Codex keep theirs). On github.com gh gets a short-lived
token and renews it by itself whenever it runs, so there is nothing to refresh
by hand. Only if renewing fails (after a long time unused, or a revoked app)
does gh say *the token has expired*: run the login again. `dev-doctor` checks
each account's login.

`acct NAME COMMAND` runs a command with that account's Claude, Codex and gh
logins. `acct NAME` alone opens a shell as NAME, and `acct` lists accounts and
marks the one the current folder uses. Run the logins from your home folder.

**In T3 Code**, add one provider instance per account (Settings → Providers):

- **Claude:** "Configure manually", config directory `~/.claude-NAME`.
- **Codex:** CODEX_HOME `~/.codex`, shadow home `~/.codex_NAME` (T3's documented way
  to run several Codex accounts side by side).
- **opencode:** one account (T3 documents no multi-account setup for it).

Each thread then picks its account in the model picker. T3 has no automatic
account switching, on purpose. When one account hits its limit, pick another
instance for the thread.

## 4. Your phone: T3 Code

**▶ SERVER.** `dev/setup.sh t3code` installs T3 Code into `~/.t3` and runs it as
a systemd user service, listening on 127.0.0.1 only, with usage telemetry turned
off. It then offers two ways to connect:

1. **T3 Connect** (`t3 up --connect`): needed for **alerts on the phone** when an
   agent finishes, fails or needs you. It uses a free T3 account and a tunnel.
   Your code and prompts go straight from the server to the AI provider, not
   through T3.
2. **Tailscale pairing** (`t3 pair --tailscale`): shows a QR code. Private, and
   needs no account.

Tailscale pairing shares T3 on your tailnet with `tailscale serve`, which needs
two things once:

- HTTPS certificates turned on for your tailnet, on the
  [DNS page](https://login.tailscale.com/admin/dns) of the Tailscale admin console.
- Your user allowed to change Tailscale's settings on the server:
  `sudo tailscale set --operator=$USER`. This also lets agents, which run as your
  user, change them without sudo. To undo it later:
  `sudo tailscale set --operator=`.

Then run `t3 pair --tailscale` with the phone at hand: the code expires after 5
minutes (`--ttl 15m` for longer; run it again for a new one). `t3 auth session
list` shows the paired devices.

**▶ PHONE.** Install **T3 Code** from Google Play and **Tailscale**, and keep
Tailscale connected if you paired over it. Scan the QR
code, or sign in with the same T3 account. Allow T3's notifications when the
app asks, and in its settings turn on **Publish agent activity** (to mobile
clients). Don't force-stop the app: that pauses alerts.

**Daily flow, from the phone:**

1. Pick the project (add it once with its path, e.g. `~/code/work/my-app`).
2. Start a thread per task, choosing **New worktree**, the agent, and the
   account. Describe the task as you would to a colleague; voice typing works well.
3. Leave it. Answer when it asks something or needs approval.
4. Read the diff, ask for changes, then commit and open the PR from the thread.

Run several threads at once: each has its own worktree and branch, so they don't
collide. Use **Supervised** permission mode for threads that touch anything
risky. T3 keeps running when you close the app; the server does the work.

**Previewing a web app on the phone:** have the agent start the dev server on
127.0.0.1, then share it on your tailnet only:
`sudo tailscale serve --bg --https=8443 http://127.0.0.1:5173`. Open
`https://SERVER.TAILNET.ts.net:8443` on the phone.

**Fallback without T3:** for Claude only, `claude remote-control` in a project
folder lets you continue sessions in the official Claude app (Code tab). It needs
a Pro or Max plan login.

## 5. The lead agent

The lead is a T3 thread whose job is managing the other threads, so you don't
have to prompt each one. `dev/setup.sh lead` creates its project at
`~/code/DEFAULT_ACCOUNT/_lead/`, which holds:

- `LEAD.md`, its standing orders. **Edit them.** The defaults: when woken,
  handle only the threads that changed; open a PR for finished work
  (`lead-pr`); nudge failed or stalled threads (at most 3 times); answer
  questions that the docs already answer; escalate decisions, permission
  prompts and anything about secrets, payments or deploys; never merge, never
  push to main; at most 4 workers at once. It keeps its counts and queued work
  in `NOTES.md`, so a new lead thread picks up where the last one stopped.
- `CLAUDE.md` (`@LEAD.md`) and `AGENTS.md` (a link to `LEAD.md`), so Claude Code,
  Codex and opencode start with the orders already loaded.

It also adds the folder to T3 as the project **Lead**. Nothing else is needed for
the lead to reach the other threads: T3 gives every agent it runs its own tools
for that (`t3_thread_launch`, `t3_thread_read`, `t3_thread_send`,
`t3_thread_wait`, and `delegate_task` for a linked Mac). A worker can't get more
permissions than the thread that started it.

**How the lead is woken.** `lead-check` looks at every T3 project's threads
through T3's own command line (no AI involved) every 3 minutes, from a systemd
user timer. Only when a thread has finished, failed, is waiting for an answer
or an approval, or has made no progress for 20 minutes does it send the lead
one short message listing those threads. Quiet hours cost no usage at all, and
the lead reacts within minutes. It also says when the Mac is back while iOS
work is queued.

The setup checks that this server can do it: jq, a T3 with
`thread list --json` and `thread send`, a running T3 that answers, and a
systemd user manager. If one is missing it says which, and falls back to T3's
scheduled heartbeat (below). `dev/setup.sh --update lead` checks again, for
example after `t3 update`.

| Command | What it does |
|---|---|
| `lead-check` | every open thread, one line each: status, last activity, project |
| `lead-check --changes` | only what changed since the last check |
| `lead-check --probe` | whether lead-check works with this server's T3, and if not why |
| `lead-pr [FOLDER]` | push the branch and open its PR (or show the open one), with the GitHub login of the repository's account, also from a T3 worktree |

Settings in dev.conf: `LEAD_CHECK_EVERY` (3min), `LEAD_STALL_MIN` (20),
`LEAD_THREAD` (default: the newest open thread in the Lead project),
`LEAD_PROJECTS` (T3 projects outside `~/code/NAME/`).

**Finish it once (▶ PHONE):**

1. Open the project **Lead** in T3 and start a thread (Claude or Codex,
   Auto-accept edits). Pick a cheaper, faster model for it (Sonnet or Haiku, a
   Codex mini): the lead only triages and delegates, so the strong model is
   better spent on the workers. When its conversation gets long, start a new
   thread there: lead-check always wakes the newest one.
2. **Only if setup said lead-check can't run here:** add a scheduled task for
   the Lead project: every 15 minutes, in the project checkout, destination
   **One thread, continuing the conversation**, prompt `Heartbeat: follow
   LEAD.md`.
3. Protect your main branches on GitHub (Settings → Branches), so nothing
   reaches main without your merge.

Then talk to the lead like a person, for example: *"In ~/code/work/shop, add
Google sign-in (one worker) and fix the flaky checkout test (another). Run the
tests, have a second worker review the sign-in diff, open PRs, and tell me when
CI is green."* The lead starts the workers, hears when each one needs it, and
reports back.

**Limits to know:**

- The lead hears about changes within `LEAD_CHECK_EVERY` (3 minutes), not
  instantly: T3 has no hook to call on a change.
- Permission prompts always come to you.
- Threads you settle or snooze in T3 are left alone.
- Without lead-check (the heartbeat fallback), each heartbeat costs a little
  usage: lengthen the interval for quiet periods. Claude's own `/loop` expires
  after 30 days, so use T3's scheduled task.
- Checked against T3 Code 0.1.17. T3 changes quickly, so if a menu name here
  doesn't match, look for the same idea nearby; `lead-check --probe` and
  `dev-doctor` tell you if the parts lead-check uses have changed.

## 6. Tools per project (mise)

Global defaults are installed by the modules. **Each project pins its own
versions** in a `mise.toml` at its root. Commit it, so the server, the Mac, CI
and every agent use the same versions. Starters:
[`android-kmp.toml`](../dev/templates/mise/android-kmp.toml),
[`go.toml`](../dev/templates/mise/go.toml),
[`web.toml`](../dev/templates/mise/web.toml).

**▶ SERVER**, in a project folder:

| To… | Run |
|---|---|
| use a version in this project | `mise use go@1.26` (writes `mise.toml`, installs it) |
| install what a cloned project asks for | `mise install` |
| see versions and what's outdated | `mise ls` · `mise outdated` |
| upgrade within the pinned range | `mise upgrade` (or `mise upgrade --bump` to move the pins) |
| change the global default | `mise use -g node@lts` |
| add a new tool | `mise use -g ripgrep` · from GitHub releases: `mise use -g github:owner/repo` |
| remove a tool from a project / everywhere | `mise unuse go` · `mise unuse -g go` |
| delete versions nothing uses | `mise prune` |
| run project tasks | `mise run test` (tasks are defined in `mise.toml`) |

Switching is automatic: change folder and the versions change, for you and for
agents. Agents run through shims, which read the nearest `mise.toml`. Projects
under `~/code` are trusted automatically. Anything else asks once (`mise trust`).

Gradle daemons are capped at a quarter of RAM (1–4 GB), use half the CPU cores,
and exit after 10 idle minutes. Kotlin compiles inside the Gradle daemon rather
than in a second daemon with its own heap (`~/.gradle/gradle.properties`,
`GRADLE_XMX` in dev.conf). Stop them at once with `./gradlew --stop`.

**Tell agents how to build.** Copy
[`dev/templates/AGENTS.md`](../dev/templates/AGENTS.md) to each project (plus a
`CLAUDE.md` containing `@AGENTS.md`) and fill it in. Agents then use the project's
commands at once, instead of exploring the build on every new worktree.

### Saving memory, disk and usage

| Command | What it does |
|---|---|
| `quiet CMD…` | Runs a build or test with short output: one line on success, the errors and the last lines on failure, the full log in a file (`quiet --last`). Agents use it so logs don't fill their context. Only `HEAVY_JOBS` run at once (1 below 8 GB of RAM, else 2); the rest wait, so parallel agents don't each start a 2–4 GB Gradle daemon. |
| `dev-clean` | Deletes build outputs (`build/`, `.gradle/`, `node_modules/`…, only what git ignores) in checkouts and worktrees untouched for 3 days, plus tool versions and packages nothing uses. Shows the list and asks first. |
| `dev-pause` · `dev-resume` | Stops T3 Code (with every agent and the lead), the emulator, redroid and the build daemons, without removing anything; `dev-resume` starts T3 again. `dev-pause --builds` leaves the agents running. |

Only T3 Code runs all the time. The emulator and redroid run only when started,
and every other module is files on disk. Recent T3 runs agents in their own
systemd slice, with capped memory and low CPU and disk priority, so a heavy
build slows down before the server or your other apps do (`dev-doctor` checks
it works here).

## 7. Android: test on your phone

Cheapest first:

| Option | Server cost | Needs |
|---|---|---|
| **1. Your phone over Tailscale** (default) | none | Android 11+, Wireless debugging, phone on Wi-Fi |
| 2. Headless emulator ([avdslim](https://github.com/kdbhalala/avdslim)) | ~2–3 GB RAM while running | KVM (`/dev/kvm`), x86_64 server |
| 3. redroid (Android in a container) | ~1.5–2 GB while running | binder kernel module; no KVM needed |

**Your phone (▶ PHONE, once):**

1. Tailscale installed and logged in, allowed to run without battery limits. In the
   Tailscale admin console, turn off key expiry for the phone.
2. Settings → About phone → tap Build number 7 times. Then Developer options →
   **Wireless debugging** on.

**▶ SERVER:** `phone pair` lists your Tailscale devices and asks for the pairing
port and code (Wireless debugging → Pair device with pairing code; keep that screen
open), then for the connection port. On the same network it finds the ports by itself:
press Enter instead of typing the pairing port. An agent can pair without questions:
`phone pair HOST PAIRING_PORT CODE`. Daily use:

```bash
phone status && eval "$(phone env)" && ./gradlew installDebug
phone open com.example.app            # open the app (its applicationId)
phone shot                            # screenshot, for you or an agent
phone ui --brief                      # elements with text or a tap action, one per line (for agents)
phone ui                              # the full UI tree as XML
phone connect 41235                   # after Wireless debugging was toggled (new port)
```

`phone status` connects and fails if the phone isn't reachable, and `phone env` points
Gradle and adb at the phone, which `adb devices` can list twice (over Tailscale and
over Wi-Fi). In a project with **product flavors**, `installDebug` builds and installs every
flavor: name the one you want, such as `./gradlew installDevDebug`.

**Reconnecting.** Pairing is done once; the port is what changes. When `phone status`
says the phone refuses the port, turn Wireless debugging on again and run `phone connect`
(same network) or `phone connect PORT` with the port under **IP address & Port** on that
screen. That isn't the port in the pairing window. Pair again only if the server is
no longer under **Paired devices** on the phone.

Caveats:

- Wireless debugging only works while the phone is on **Wi-Fi**; mobile data
  isn't enough.
- Its port changes when you toggle it. On the same network `phone` finds the new one;
  elsewhere, `phone connect NEWPORT` saves it.
- Android 17 turns adb off on Wi-Fi networks you haven't allowed: add your
  networks to Wireless debugging's allowed list.
- If pairing over the Tailscale address fails, pair once while the server and
  phone share a Wi-Fi network, using the phone's local address. After that,
  `phone connect` over Tailscale works.
- A spare **test phone** can instead use `adb tcpip 5555`. That also works over
  mobile data, but needs USB after every reboot, and port 5555 is then open on
  every network the phone joins.

**The emulator (`dev/setup.sh android-emulator`):** checks for KVM and installs
the emulator, a Google APIs system image and avdslim. It then creates a slim
virtual device and bakes a snapshot. `avd start` boots it headless and
read-only, and it stops itself after 60 minutes (`avd start 120` for longer).
`avd stop` stops it, `avd shot` takes a screenshot. Builds install with
`./gradlew installDebug` as usual. Starting it again replaces the earlier stop
timer.

**redroid (`dev/setup.sh redroid`):** set `dev_redroid: true` and run
`./setup.sh --tags dev` first. Then
`docker compose -f ~/apps/homelab/dev/redroid/compose.yaml start && adb connect 127.0.0.1:5555`.
Stop it when done.

## 8. iOS and Kotlin Multiplatform: your Mac

**What the server does:** shared Kotlin code, Android, JVM, and the KMP host tests
(`./gradlew allTests`). Linux can't link iOS frameworks, build Xcode projects, or
run the iOS simulator, so iOS targets are skipped quietly
(`kotlin.native.ignoreDisabledTargets`) and **the Mac builds them**.

**▶ MAC, once:** install Xcode (open it once) and Tailscale, clone this repository,
then on the server run `mac-build setup`. It asks for the Mac's Tailscale name,
creates a key, and prints the one command to run on the Mac:

```bash
dev/mac/setup.sh --authorize "ssh-ed25519 AAAA… mac-build@homelab"
```

That script checks Xcode, the iOS simulator runtime and Remote Login (turn it on
in System Settings → General → Sharing, for your user only). It allows the
server's key, installs mise with JDK 21 (for the Gradle step of KMP iOS builds),
and installs T3 Code. `dev/mac/setup.sh --check` only reports. On a laptop,
`--keep-awake` keeps it awake while on power (the lid must stay open);
`--no-keep-awake` undoes it.

**▶ SERVER, in a project** (agents can run these too):

```bash
mac-build ios-sim            # sync, build for the simulator, install, launch, screenshot → build/mac/
mac-build run -- ./gradlew :shared:iosSimulatorArm64Test
mac-build check              # exit 0 = reachable, 75 = Mac asleep or offline
```

`mac-build` copies the project with rsync (skipping build outputs and caches) to
`~/Library/Caches/homelab-dev/builds/PROJECT` on the Mac (`MAC_DIR` in
`~/.config/homelab-dev/mac.conf`; a Mac set up earlier keeps `~/builds`). It builds without code signing, which the
simulator doesn't need, and brings the screenshot back. You see it in the T3
thread, so you check iOS from your Android phone.

**When the Mac sleeps,** `mac-build` exits with 75. The lead agent notes the
work as queued in its `NOTES.md` and tells you once; lead-check wakes it when
the Mac is reachable again. Nothing on the server waits.

**With T3 on both machines** you can also link them. In T3 on both, turn on
Settings → Labs → Linked environments. Then run `t3 pair --tailscale` on the Mac
for a pairing code, and on the server:

```bash
t3 environment link --access auto-accept-edits --pairing-code CODE https://MAC-NAME.TAILNET.ts.net
```

Sign the Mac in to the same T3 account (`t3 up --connect`) to see it in the phone
app. Agents on the server can then hand whole iOS tasks to the Mac
(`delegate_task`), and you can move a thread there with "Continue on another
machine". `--access` caps what server agents may do on the Mac.

**Other iOS options,** best first:

1. **Your Mac** (above): real Xcode and simulator, no running cost.
2. **GitHub Actions macOS runner:** no Mac needed. Push and let CI build and
   test (`gh workflow run`, `gh run watch`). Minutes are metered for private
   repos, and there's no simulator to look at.
3. **A rented cloud Mac:** only if you have no Mac. Billing is hourly or daily
   (AWS's Mac instances have a 24-hour minimum).
4. **[x86Sim](https://github.com/x86sim/x86sim)** runs the real iOS simulator on
   x86-64 Linux by translation. It's young, needs about 45 GB and kernel 6.11 or
   later, and only runs apps already built. Experimental.
5. **touchHLE:** not useful for development (it runs early iPhone OS games only).

To see the simulator live rather than as screenshots,
[tapflow](https://github.com/jo-duchan/tapflow) streams it from the Mac to a
browser, including your phone's.

## 9. From a computer

- **SSH:** `ssh homelab`, then `lazygit` for reviewing and staging. `git diff`
  shows changes through delta, and `micro` is a simple editor.
- **Editors:** VS Code Remote-SSH, Zed remote and JetBrains Gateway work with the
  same tools: mise shims are on the login PATH.
- **T3 desktop** or <https://app.t3.codes> over Tailscale: same threads as the phone.
- **Long jobs by hand:** inside `tmux new -A -s main`, so they survive a dropped
  connection. Or one session per project with `t`: [sessions](sessions.md).

## 10. Add your own module

A module is for a developer tool. To run an app 24/7 (a bot runner, a web app), use
[`homelab-app`](apps.md) instead: it takes a short description file, not a script.

Copy [`dev/modules/_template.sh`](../dev/modules/_template.sh) to
`dev/modules.local/NN-name.sh`. That folder is ignored by Git, so your modules
survive `git pull`. Fill in the header (`desc`, `default`, `needs`, `size`) and
the functions:

- `mod_install`: idempotent;
- `mod_update`;
- `mod_remove`: keep the user's data;
- `mod_status`: print one line, return 0 if installed;
- optionally `mod_check`: say why the module can't run here.

**Where files go:** never directly in the home folder. Use `$CONF_DIR`
(settings), `$DATA_DIR` (tools and data), `$STATE_DIR` (logs and state),
`${XDG_CACHE_HOME:-$HOME/.cache}` (what can be downloaded again) and
`$CODE_DIR` (projects). If a tool defaults to a visible folder in your home
(as Go's `~/go` does), point it elsewhere in the module. CI fails on a new
visible home folder in the scripts (`dev/check-home-paths.sh`).

It appears in the menu and in `--list`. Helpers from
[`dev/lib.sh`](../dev/lib.sh) are available, for example
`mise_global rust@latest` and `block_set "$(login_file)" name "export X=1"`. To
share a module with everyone, put it in `dev/modules/` and open a pull request.

## 11. Choices and alternatives

Picked for being light on the server, good on a phone, and able to supervise
agents:

| Tool | Why not the default |
|---|---|
| [bb](https://github.com/get-bb/bb) | Strong supervision (manager threads, automations, fan-out workflows), but the Android app is a sideloaded APK, sign-in is off by default, and alerts go through Expo. A good second choice. |
| [Orca](https://github.com/stablyai/orca) | Lean `orca-ide serve` and a coordinator/worker mode, but its mobile app and remote server are beta, and the coordinator is experimental. |
| [Yep Anywhere](https://github.com/kzahel/yepanywhere) | Light chat-style web UI; the Android app is in open testing, and its agent API is alpha. |
| Pane, herdr, Rex | Pane runs an Electron daemon, and its Android app is an APK. herdr's phone app is terminal-style. Rex is iOS-only. |
| OpenClaw / Hermes Agent | Always-on chat agents (Telegram etc.) that can drive coding agents. They are heavier and add attack surface, and their own docs warn about using Claude subscriptions through them. |
| Termux + SSH + tmux | Works anywhere, but a terminal on a phone is slow going. Kept as the emergency fallback (section 12). |
| A container per toolchain | Several always-on containers cost RAM, and agents need the tools on PATH. mise gives isolation per project without that cost. |

## 12. Troubleshooting

Start with `dev-doctor`: it checks what agents see on PATH, T3 and lingering,
the limits T3 puts on agents (their own systemd slice with capped memory and
CPU), the lead's lead-check timer, Tailscale, each account's key and logins,
the phone, KVM, the Mac, memory and disk, and prints a fix for each problem.

| Problem | Fix |
|---|---|
| An agent says `go`/`java`/`node` not found, but your shell finds it | Open a new SSH session (setup changed `~/.profile`), then `t3 service restart` |
| `Permission denied (publickey)` on push | That account's key isn't on its git host: `acct NAME gh ssh-key add ~/.ssh/id_ed25519_NAME.pub` |
| `Author identity unknown` | The repo is outside `~/code/NAME/`: move it there |
| gh: *the token has expired* | Its renewal was refused (unused for long, or revoked): `acct NAME gh auth login --git-protocol ssh --skip-ssh-key` |
| `gh ssh-key add`: missing scope | `acct NAME gh auth refresh -h github.com -s admin:public_key`, then add the key again |
| `gh` uses the wrong account | The repository must be cloned below `~/code/NAME/` (T3 worktrees of it are fine); check with `acct` and `gh auth status`. `dev-doctor` says if agents miss the `gh` wrapper |
| No alerts on the phone | Needs T3 Connect on both the server and the phone, and "Publish agent activity" on. Don't force-stop the app. |
| T3 stops after you log out | `sudo loginctl enable-linger $USER` |
| `phone status` says the phone refuses the port | It is on your tailnet, but Wireless debugging is off or its port changed: turn it on, then `phone connect PORT`. No need to pair again |
| `t3 pair --tailscale` says this user is not Tailscale's operator | `sudo tailscale set --operator=$USER`, then run it again |
| `t3 pair --tailscale` says the HTTPS port already serves something else | Pick a free one: `t3 pair --tailscale --tailscale-serve-port 8444` |
| `phone status` says not reachable | On the phone: Tailscale on, Wi-Fi on, Wireless debugging on; then `phone connect NEWPORT` |
| Pairing fails with `protocol fault (couldn't read status message): Success` | adb couldn't reach that address. The pairing screen must still be open, with its current port and code. If you typed a name into `adb pair` yourself, use the address from `tailscale ip -4 NAME`: names don't resolve on a server that runs its own DNS ([AdGuard Home](services.md#adguard-home)) |
| `sdkmanager` warns that it is deprecated | Harmless. Setup uses its replacement, `android sdk`, since 2.3.0: update with `git pull`. The `android init` it suggests is optional (skills for agents) |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | The app was signed with another key: `adb uninstall APP_ID` (this deletes its data) |
| Gradle runs out of memory | Raise `GRADLE_XMX` in `~/.config/homelab-dev/dev.conf`, then `dev/setup.sh jvm` |
| The lead isn't woken | `lead-check --probe` says why; `journalctl --user -u homelab-lead-check -n 20` shows the last runs |
| `mac-build` exits 75 | The Mac is asleep, offline, or has Remote Login off. Try again later, or `dev/mac/setup.sh --keep-awake` |
| Android modules refuse to install | The server is ARM: Google ships no Linux ARM build tools. Use an x86_64 server for Android |
| Emulator module refuses | No `/dev/kvm`. Use your phone, or redroid |

**Emergency terminal from the phone:** if T3 is down, use Termux (from F-Droid)
with `pkg install openssh`, then `ssh USER@SERVER` over Tailscale and
`tmux new -A -s main`. Run `t3 doctor` and `t3 service restart`, then check
`journalctl --user -u t3code -n 50`.
