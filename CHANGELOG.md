# Changelog

Each release of the home lab setup. The number is in [`VERSION`](VERSION);
`homelab-status --version` shows the one on a server.

Numbers follow [semantic versioning](https://semver.org): the last part goes up for
fixes, the middle part for new features, the first part when an update needs you
to do something by hand (the release notes then say what).

## 2.6.0 — 2026-12-31

- New optional app: EspoCRM, for leads and customers (pipeline, email, calls). It is off by default and uses about
  250 MB of memory. `services/install.sh espocrm` installs it and lists the first steps
  ([docs/services.md](docs/services.md#espocrm)).
- Apply it with `git pull`, then `services/install.sh espocrm` if you want it.

## 2.5.2 — 2026-12-31

- Liezer has an installer of its own now, like Dragonfly, so `services/install.sh` no longer has it.

## 2.5.1 — 2026-12-31

- `services/install.sh liezer` gets its private images by itself: with a GitHub login of `gh` on the server, or
  with a token it asks for. It then says what is left to do in the browser.
- Diun no longer checks Liezer, whose images it can't read.

## 2.5.0 — 2026-12-31

- `services/install.sh` can install Liezer, an app for recurring tasks that is still being tried out. Its
  images aren't public yet, so the menu, `--list` and `--all` leave it out unless it is installed
  ([docs/services.md](docs/services.md#liezer-not-public-yet)).
- `./install.sh --telegram` updates Liezer too.
- Compiled Python files are no longer in the repo.

## 2.4.0 — 2026-12-30

- Beszel 0.22, which adds API keys. Its database is upgraded on the first start, so to go back you need a copy of
  `services/beszel/data` from before.
- imgproxy counts requests and errors (port 8081, for other containers only), and its manifest tells
  dashboards how to read them.
- Manifests say more: the lead agent's timer names T3 Code as its `parent`, and `homelab-app` writes a
  downloaded app's `version` and `path`, plus `title`, `icon` and `parent` from its description file.
- The docs say to label images you build yourself `diun.enable: "false"`.
- Apply it with `git pull`, then `services/install.sh --update imgproxy beszel` and `dev/setup.sh lead`; for apps
  installed with `homelab-app`, `homelab-app update NAME`.

## 2.3.1 — 2026-12-24

- The guide says how to connect a phone after setup, for T3 Code and for Android testing
  ([docs/dev.md](docs/dev.md#connecting-a-phone-later)), and what `t3 pair --tailscale` needs first:
  HTTPS certificates on the tailnet and `sudo tailscale set --operator=$USER`.
- `phone status` and `phone connect` tell a phone that is on the network but refuses the port (Wireless
  debugging is off, or its port changed) from one that can't be reached, and say that pairing again
  isn't needed.
- Fix: `phone` tries again when adb's handshake fails, which happens now and then with a phone that is
  fine. Before, `phone status` then said it wasn't reachable.
- `dev-doctor` warns when T3 Connect is off and no device is paired with T3.
- Apply it with `git pull`.

## 2.3.0 — 2026-12-22

- Fix: `phone pair` works with a Tailscale name on a server that ignores Tailscale's DNS, which the
  AdGuard Home installer sets. Before, adb failed with "protocol fault (couldn't read status message):
  Success". `mac-build` and `dev-doctor` had the same problem with the Mac's name.
- New: `phone open APP_ID` opens an installed app, and `phone pair HOST PAIRING_PORT CODE` pairs
  without questions, for agents.
- `phone` finds the ports by itself when the phone is on the server's network: press Enter for
  the pairing port, and a port that changed after toggling Wireless debugging is picked up. When
  pairing fails, it says what to check.
- The Android modules use Google's `android sdk` instead of the deprecated `sdkmanager`, so its warning
  is gone, and a package that doesn't install is now an error.
- Fix: `services/install.sh --remove` works when the app's `.env` is missing. Removing AdGuard Home
  says how to turn Tailscale's DNS back on for the server.
- The guide covers product flavors (`installDebug` installs all of them) and what running your own DNS
  server changes for Tailscale names.
- Apply it with `git pull`; if a command isn't found afterwards, `dev/setup.sh --repair`.
- Tested on Ubuntu Server 26.04 (x86-64) with an Android 16 phone over Tailscale. Pairing is covered by
  tests with a fake adb; the emulator module and an iOS build were not run.

## 2.2.2 — 2026-12-20

- Fix: when an app's port is already shared with `tailscale serve`, `homelab-app install` no longer
  asks for sudo to share it again, and it writes the app's `https://<server>.ts.net:<port>` address in
  its service manifest. Before, the manifest said `http://localhost:<port>`, so Dragonfly's Open link
  opened the wrong machine on a phone or laptop. A share you made yourself is left alone by `remove`.
  Apply it with `git pull && ./setup.sh`, then `homelab-app install NAME` once per such app.

## 2.2.1 — 2026-12-20

- Fix: `homelab-app install FILE` now also saves the compose file that FILE's `[source] file` points to
  (when it is a relative path) next to the saved spec. Before, `homelab-app install NAME` afterwards
  failed with "[source] file: … not found". Apply it with `git pull && ./setup.sh` (the `status` part always runs, so `--tags` is not needed).

## 2.2.0 — 2026-12-20

- New: `tools/sessions/setup.sh`, run on your computer. It installs a short command (`t`)
  that opens a tmux session on the server named after the project you're in, so each project
  has its own session in every tab. Sessions survive closing the terminal and restarting either
  machine (saved and restored with tmux-resurrect and tmux-continuum), and Ghostty reopens your
  windows and tabs. It sets up the server over SSH, and is safe to run again to update.
  See [docs/sessions.md](docs/sessions.md).
- In those sessions the mouse wheel scrolls back through the output (instead of stepping
  through the shell's history), dragging copies to your computer's clipboard, and there are
  50,000 lines of scrollback. The keys are in the guide.
- New folder `tools/` for setups that run on your computer rather than on the server.
- Nothing changes on the server unless you run it.
- Tested on macOS with Ghostty 1.4 and tmux 3.5, against a stand-in server on the same Mac;
  not yet against a real Ubuntu server over SSH.

## 2.1.1 — 2026-12-19

- README and the step-by-step guide now cover `homelab-app` (the guide installs it by hand and
  lists it under updates), and `docs/apps.md` explains how to use an app with no web page, using Orca
  as the example: pair its desktop or phone app with the server.

## 2.1.0 — 2026-12-19

- New command `homelab-app`: install your own apps from a short description file instead of a
  script. It handles Docker images, GitHub releases and downloads (tarballs, zips, AppImages),
  mise tools and apt packages, runs them as systemd user services, shares their web page over
  Tailscale, and writes a service manifest so Dragonfly and `homelab-status` find them.
  It remembers what it created, so `homelab-app remove` is exact and keeps your data.
  `homelab-app add OWNER/REPO` writes the description for you. See [docs/apps.md](docs/apps.md).
- `./setup.sh` installs the command to `/usr/local/bin`. Nothing changes for existing apps.
- Tested by unit tests only (the whole install, update and remove cycle with the system calls
  faked); not yet run on a real server.

## 2.0.2 — 2026-12-19

- After installing Dozzle, the installer now points to `~/apps/dragonfly/install.sh`,
  where Dragonfly is checked out by default, instead of `~/dragonfly`. If yours is
  somewhere else, set `DRAGONFLY_DIR` (for example `DRAGONFLY_DIR=/opt/dragonfly`).
  This also fixes the CI check that the setup makes no new visible folders in the home folder.

## 2.0.1 — 2026-12-19

- `./install.sh --telegram` now links to your new bot and waits up to a minute for
  your message, rather than checking once when you press Enter. It makes clear the
  message is sent in the Telegram app, and shows Telegram's error if there is one.

## 2.0.0 — 2026-12-19

- Dozzle has moved behind Dragonfly's Google login, at `<your Dragonfly address>/logs/`.
  It no longer has its own login or port 8888. Dragonfly sends Dozzle your Google email,
  which Dozzle trusts (forward-proxy login), so Dozzle is only on `dragonfly-logs`, an
  internal network it shares with Dragonfly alone.
- **By hand:** update Dragonfly to 1.1.0 or later first (`~/dragonfly/install.sh --update`),
  then run `./install.sh --update dozzle`, then `~/dragonfly/install.sh` once more so
  it finds Dozzle. The installer stops sharing port 8888 over Tailscale; if it can't, run
  `sudo tailscale serve --https=8888 off`.

## 1.0.1 — 2026-12-19

- `homelab-status` installed by hand now finds the checkout at `~/apps/homelab`
  (it looked in `~/homelab`, the old default), as the playbook does.
- Docs brought up to date: the guide's manual steps match the playbook again
  (reboot time, `multipathd.socket`, `/etc/homelab/homelab.conf`), and the
  status options, `dev/setup.sh --repair`, `bin/homelab-move` and the version
  check are documented.

## 1.0.0 — 2026-12-19

The first numbered release: everything up to now.

- Ansible setup of Ubuntu Server 24.04 and 26.04: updates, disk, network, power,
  SSH, firewall, Tailscale, Docker, tuning, and the `homelab-status` checker.
- Optional apps from `services/install.sh`, each described in a manifest in
  `~/.config/services.d` for any monitoring tool.
- Optional development setup in `dev/`, with Dragonfly able to stop and start
  the apps it safely can, and runaway builds stopped before they stall the server.
- `homelab-status` shows the version, and warns when the checkout is newer than
  what `./setup.sh` last applied.
