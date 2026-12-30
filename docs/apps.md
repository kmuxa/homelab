# Your own apps

`homelab-app` installs, updates and removes apps that aren't part of this project, from a short
description file instead of a shell script. Everything it installs is tracked, so you can see it
in one place, remove it cleanly, and have [Dragonfly](services.md#service-manifests-what-monitoring-tools-watch)
and `homelab-status` find it automatically.

> **Tested on:** the unit tests only (they run the whole install, update and remove cycle against a
> local file, with `systemctl`, `sudo` and Docker faked). Not yet run on a real server.

## Which tool for which app

| The app is… | Use | Where it lives |
|---|---|---|
| a Docker image | `homelab-app` (`type = "compose"`) | `~/apps/NAME/` |
| a program on GitHub releases, or any download link (tarball, zip, AppImage) | `homelab-app` (`type = "download"`) | `~/apps/NAME/` |
| on npm, pipx, cargo or Go | `homelab-app` (`type = "mise"`) | `~/.local/share/mise` |
| an apt package | `homelab-app` (`type = "apt"`) | the system |
| a developer tool for you or your agents (compilers, SDKs, AI CLIs) | a [dev module](dev.md#10-add-your-own-module) | `~/.local/share` |
| one of this project's own apps (AdGuard Home, Beszel, Dozzle…) | [`services/install.sh`](services.md) | `services/NAME/` |

Ansible sets up the *machine*, mise manages *tool versions*, and `homelab-app` manages *apps*:
it remembers what each one created, so removing is exact.

## Quick start

**▶ SERVER**
```bash
homelab-app add stablyai/orca        # a GitHub repo: finds the Linux file for your CPU
homelab-app add louislam/uptime-kuma:1   # a Docker image
homelab-app add https://example.com/tool-linux-x64.tar.gz   # a download link
```

It asks a few questions (name, how to start it, which port), writes the description file to
`~/.config/homelab/apps/NAME.toml`, shows it, and offers to install. Then:

```bash
homelab-app list                # every app on this server, installed or not
homelab-app plan orca           # what installing would do, without doing it
homelab-app install orca        # install, or re-apply after editing the file
homelab-app status              # is it running?
homelab-app update              # update one app (or all)
homelab-app remove orca         # remove it; your data stays (--purge deletes that too)
homelab-app check file.toml     # look for mistakes in a description file
```

Run it as your normal user. It asks for `sudo` only where it must (apt, Tailscale, linger).
`homelab-app` is installed by `./setup.sh`; before that, run `bin/homelab-app` from the checkout.
It needs Python 3.12 or newer, which Ubuntu 24.04 and 26.04 have.

## The description file

One file per app, `~/.config/homelab/apps/NAME.toml`. That folder is yours: it is not in this
repository, so your apps stay private. Examples: [`apps/examples/`](../apps/examples/).

```toml
name = "orca"                      # lowercase letters, digits, -
description = "What it is"
notes = ["Printed after install: the things only you can do, such as logging in"]

[source]                           # WHAT it is: choose one type
type = "download"
repo = "stablyai/orca"
asset = "orca-server-linux-{arch}.tar.gz"

[run]                              # HOW it runs (apps that aren't Docker)
command = "{dir}/bin/orca-ide serve --port 6768"

[web]                              # its web page (optional)
port = 6768
```

Optional, for a dashboard such as Dragonfly: `title` (how its name is written), `icon` (a name such as
`di:jellyfin`, or an image's URL) and `parent` (the name of the app it belongs to).

### `[source]`

| `type` | Settings | What happens |
|---|---|---|
| `download` | `url` (a `https://` link), **or** `repo` and `asset` (a GitHub release file name; `*` matches anything, e.g. `app-*-linux-{arch}.tar.gz`). Optional: `version` (a release tag; default latest), `sha256`, `checksum_url`, `extract` (`auto`, `tar`, `zip`, `none`), `flatten` (default true: `app-1.2/…` becomes `app/…`), `bin` (files to link into `~/.local/bin`) | Downloads, checks the checksum (GitHub publishes one for each release file; `sha256` or `checksum_url` can give another), unpacks to `~/apps/NAME/app/`. A single file (an AppImage) is made executable and linked. Updating swaps the files and restarts the service |
| `compose` | `image` and `port` (the port inside the container), plus optional `env` and `volumes`; **or** `file` (your own Compose file, next to the description) | Writes `~/apps/NAME/compose.yaml` with this project's defaults (published on `127.0.0.1` only, memory limit, `no-new-privileges`, on the `homelab` network), then `docker compose up -d` |
| `mise` | `tool` (`npm:NAME`, `pipx:NAME`, `cargo:NAME`, `go:NAME`, `github:owner/repo`…), optional `version` | `mise use -g`. Updating is `mise upgrade` |
| `apt` | `packages = ["name", …]` | `apt-get install` with sudo. Removing leaves the packages' settings alone. Needing an extra apt repository: add it by hand first |

### `[run]` (not for Docker apps)

A systemd **user** service, `homelab-app-NAME.service`, that starts at boot and restarts on failure.

| Setting | Meaning |
|---|---|
| `command` | what to run. systemd runs it directly, not through a shell: for pipes or `&&`, use `sh -c '…'` |
| `env` | environment variables, written to `~/apps/NAME/env` (mode 600). Put **secrets** in `~/apps/NAME/.env` instead, which you create and which is never overwritten |
| `workdir` | default `{dir}` |
| `memory_max` | such as `512M` or `2G`: the service is stopped if it grows past that |
| `restart` | `on-failure` (default), `always` or `no` |

The first install also enables *linger*, so the service survives you logging out.
Logs: `journalctl --user -u homelab-app-NAME -e`.

### `[web]`

| Setting | Meaning |
|---|---|
| `port` | the port the app listens on (for Docker apps, the one opened on this server) |
| `health` | a path such as `/health` (default `/`); a monitoring tool checks it |
| `share` | `true` (default): share it over Tailscale HTTPS on the same port when Tailscale is running |

### `[hooks]`, `needs`

`[hooks] post_install = ["…"]` and `pre_remove = ["…"]` are shell commands, for the odd step no
setting covers. They run in the app folder with `APP_NAME`, `APP_DIR`, `APP_DATA` and
`APP_PROGRAM` set. `needs = ["docker", "tailscale", "mise"]` stops early with a clear message if
something isn't there (Docker and mise are checked automatically for the types that use them).

### Placeholders

Use these in `command`, `env`, `asset`, `url`, `volumes` and hooks instead of typing paths, so the
file also works for other users and machines:

| | |
|---|---|
| `{dir}` | the program's files, `~/apps/NAME/app` |
| `{data_dir}` | the app's data, `~/apps/NAME/data` (kept on remove) |
| `{app_dir}` | `~/apps/NAME` |
| `{bin_dir}` | `~/.local/bin` |
| `{arch}` | `x64` or `arm64` |
| `{arch_gnu}` | `x86_64` or `aarch64` |
| `{arch_deb}` | `amd64` or `arm64` |
| `{version}` | the release tag without the leading `v` (downloads) |
| `{name}`, `{home}` | the app's name, your home folder |

## Where everything goes, and what is tracked

```
~/.config/homelab/apps/NAME.toml   the description (yours; back it up or keep it in your own Git repo)
~/apps/NAME/app/                   the program's files          (replaced on update)
~/apps/NAME/data/                  your data                    (kept on remove unless --purge)
~/apps/NAME/env, .env              settings, and your secrets
~/.config/systemd/user/homelab-app-NAME.service
~/.local/bin/…                     commands from `bin`
~/.local/state/homelab/apps/NAME.json   what homelab-app created: this is what `remove` follows
~/.config/services.d/NAME.json     the service manifest: how Dragonfly and homelab-status find it
```

Nothing is left loose in your home folder, and removing follows the record of what was created,
not the description file, so it works even if you've since edited or deleted the description.
`homelab-app list` shows these apps next to the ones the setup installed (from the manifests),
so there is one place to look. It never touches an app it didn't install: a name already used by
another app, or an existing `~/apps/NAME` folder, is refused.

## Example: Orca (how you use an app with no web page)

[Orca](https://orca.dev) runs bots on your own Claude Code or Codex subscription. `apps/examples/orca.toml`
installs its headless server. Per Orca's documentation (the example is untested):

- **There is no web page on the server.** You use it from Orca's own app: the desktop app (macOS,
  Windows, Linux) or the phone app (iOS, Android, beta). You pair the app with the server once:
  `orca-ide pair --address <your server's Tailscale name>` prints a link for the desktop app
  (Settings → Remote Orca Servers → Add server), and `orca-ide pair --mobile …` shows a QR code
  for the phone. Each paired device gets its own token, which you can revoke with `orca-ide pair revoke`.
- **Bots are created in that app** (Bots in the sidebar, then New bot) and stay on the server, so
  they keep running when your laptop is closed. They use the Claude or Codex login on the server:
  `acct NAME claude auth login`, so they follow the same [accounts](dev.md#3-accounts) as your agents.
- **Tailscale is the recommended way, not the only one.** Orca accepts connections from localhost,
  your LAN and Tailscale, and refuses public internet addresses unless you add `--allow-public`.
  Don't forward its port from your router, and don't use `--allow-public`.
- **Slack, GitHub and Linear bots need no open port.** The server connects out to Orca Cloud, after
  `orca-ide auth login` on the server.
- The server's `share` is left off in the example, because the clients talk to Orca's own port and
  not to a web page, so there is nothing for Tailscale's HTTPS sharing to show.

## Ask your AI to write it

The format is small and checked, so an AI assistant can write it reliably. Give it the app's
GitHub or Docker link and this page, and ask for a description file. Then:

```bash
homelab-app check orca.toml --plan   # mistakes, and what it would do
homelab-app install orca.toml
```

## Limits

- It is for apps that can run headless as a service, from a Docker image, a download, an apt
  package or a tool mise knows. A GUI-only app, one that must be built from source, or one that
  needs a kernel module needs your own steps: use `[hooks]`, or a [dev module](dev.md#10-add-your-own-module).
- `add` guesses the right release file from its name. It shows its choice, and you can edit the file.
- Release files that are only `.deb` or `.rpm` aren't handled by `download`; use `apt` with the
  `.deb`'s repository if there is one.
- `update` of a download without a GitHub release replaces the program only when the file's
  checksum changed.
