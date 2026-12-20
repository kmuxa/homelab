# homelab

Turn any machine running **Ubuntu Server** into a secure, always-on home lab server that you reach over SSH, at home and away, and that runs your apps in Docker.

It works on a desktop, laptop, mini PC or virtual machine, connected by Ethernet, Wi-Fi or both. There are two ways to set it up, and they give the same result:

- **By hand,** following [the step-by-step guide](docs/guide.md), which explains every command.
- **Automatically,** by running `./setup.sh` on the server: an idempotent [Ansible](https://docs.ansible.com/) playbook that does the same steps, reports what it's doing as it goes, and is safe to run again at any time.

Either way, `homelab-status` checks the server at any time and tells you what's wrong and how to fix it.

## What you get

| Area | What is set up | Setting to change it |
|---|---|---|
| Updates | all updates installed, then automatic security updates (including Docker and Tailscale) | `unattended_upgrades_*` |
| Disk | the root volume grown to use the whole disk | `grow_root_lv` |
| Network | Wi-Fi if you give its details; with both Ethernet and Wi-Fi, Ethernet is preferred and Wi-Fi is the backup; Wi-Fi power saving off | `wifi_*`, `prefer_ethernet` |
| Power | never sleeps; on laptops, keeps running with the lid closed | `disable_sleep`, `laptop_*` |
| SSH | key-only logins, no root login, only your user (turned on only once a key is installed) | `ssh_*` |
| Firewall | ufw blocking all incoming connections except SSH and Tailscale | `firewall_*` |
| Remote access | [Tailscale](https://tailscale.com), so no router ports are opened | `tailscale_*` |
| Docker | from Docker's repository, small rotated logs, live restore, ports private by default | `docker_*` |
| Tuning | compressed swap (zram), an early out-of-memory guard (earlyoom), capped logs, unneeded services off | `zram_*`, `earlyoom_*`, `journald_max_use`, … |
| Status | the `homelab-status` command | — |
| Apps | optional apps installed from a menu: ad-blocking DNS, monitoring, logs, backups… | [docs/services.md](docs/services.md) |
| Your own apps | `homelab-app` installs apps that aren't part of this project (a Docker image, a GitHub release, a download, an npm or apt package) from a short description file, runs them as services, and tracks them so they can be removed cleanly. Dragonfly and `homelab-status` find them | [docs/apps.md](docs/apps.md) |
| Sessions | optional, run on **your computer**: type `t` to open a tmux session on the server named after the project you're in. Sessions survive closing the terminal and restarting either machine, the mouse wheel scrolls, and Ghostty reopens your tabs | [docs/sessions.md](docs/sessions.md) |
| Development | optional: AI coding agents (Claude Code, Codex, opencode) you drive from your phone with T3 Code, a lead agent that keeps them moving, several git and AI accounts, and toolchains for Android, Kotlin Multiplatform, Go and web (iOS on your Mac) | `dev_enabled`, then [docs/dev.md](docs/dev.md) |

Every setting, with its default and an explanation, is in [`ansible/group_vars/all.yml`](ansible/group_vars/all.yml).

## Requirements

- A 64-bit x86 or ARM machine with **Ubuntu Server 24.04 LTS or 26.04 LTS** freshly installed (the guide shows how), at least 2 GB of RAM and 25 GB of disk.
- An internet connection: Ethernet, Wi-Fi, or both.
- Another computer with an SSH client (macOS, Linux or Windows 10/11).
- Optional: a free Tailscale account.

> **Tested on:** Ubuntu Server on a Linux server. Other supported setups (the other LTS release, ARM, a laptop, a virtual machine) are written for but not yet verified. Reports are welcome.

## Quick start

1. Install Ubuntu Server and log in with an SSH key: [guide steps 1–5](docs/guide.md#1-what-you-need).
2. On the server:
   ```bash
   git clone https://github.com/kmuxa/homelab.git ~/apps/homelab && cd ~/apps/homelab
   cp ansible/config.example.yml ansible/config.yml   # optional: change settings
   ./setup.sh
   ```
3. Do what it lists at the end (for example, log in to Tailscale or reboot), then check:
   ```bash
   sudo homelab-status
   ```
4. Optional: install some apps with `~/apps/homelab/services/install.sh`.
5. Optional: add apps of your own, such as `homelab-app add OWNER/REPO` for something on GitHub: [docs/apps.md](docs/apps.md).
6. Optional: set it up for software development: [docs/dev.md](docs/dev.md).
7. Optional, on your computer: one tmux session per project with `tools/sessions/setup.sh`: [docs/sessions.md](docs/sessions.md).

To preview the changes first, run `./setup.sh --check`. To run only some parts, use `./setup.sh --tags docker`. To skip some, use `./setup.sh --skip-tags tailscale`. If you'd rather run Ansible from your own computer over SSH, see [guide step 6](docs/guide.md#6-automated-setup).

## Updating

Your settings and app data are never in Git, so updating keeps them: `ansible/config.yml` and
`ansible/inventory.yml`, and in `services/` the `telegram.env`, each app's `.env` and data folders. The service
manifests in `~/.config/services.d` are rewritten on every install and update.

```bash
cd ~/apps/homelab && git pull
./setup.sh                      # apply any server changes; safe to run again (--check to preview)
services/install.sh --update    # newer app images, restart, check each app comes back
```

Set up before the checkout moved to `~/apps/homelab`? Yours is at `~/homelab` and keeps working
there; to move it, see [Where things live](docs/guide.md#where-things-live-and-moving-the-checkout).

`~/apps/homelab` on the server is always a Git checkout, even if you ran the setup from your computer:
the playbook clones the repository there, and on later runs fast-forwards it (it never overwrites
edits you made on the server). If you set it up from your computer with an older version, which
copied only `services/`, run the playbook from your computer once more and it turns that folder
into a checkout, keeping your app data:
`ansible-playbook site.yml -K -e @config.yml --tags services`. From your computer the playbook
checks out GitHub's version (`homelab_repo`, `homelab_repo_version`), not your local copy, so push
any changes first.

`services/install.sh --update` also rewrites the service manifests, so monitoring tools pick up any
change at once. Diun tells you when new app images are out; `--update` is what installs them.
If `git pull` refuses because you changed a tracked file, keep your edit with `git stash`, pull,
then `git stash pop`. If `services/install.sh --list` mentions an app that has moved out (such as
Gatus), remove it with `services/install.sh --remove NAME`; its data is kept.

## Checking the server

```bash
sudo homelab-status            # everything
homelab-status -q              # only warnings and problems
homelab-status -s network      # one section
homelab-status --json          # for scripts and monitoring
homelab-status --version       # which version of the home lab this server runs
```

It checks the system (release, updates, reboot needed, failed services), resources (memory, disks, swap, temperature, battery), network (each interface, routes, DNS, internet, Wi-Fi signal and power saving), power, security (SSH, firewall, listening ports, accounts), Tailscale, Docker and your apps. It only reads, never changes anything, and exits with `0` (all good), `1` (warnings) or `2` (problems).

### Versions

Each release has a number in [`VERSION`](VERSION), with what changed in [`CHANGELOG.md`](CHANGELOG.md).
`homelab-status --version` prints it with the commit, such as `1.0.0 (4e4ecea)`, or
`1.0.0 (4e4ecea, modified)` if a tracked file was edited. The status report shows it at the
top (and as `version` in `--json`), and warns when `git pull` brought a version that
`./setup.sh` has not applied yet. Releases are tagged `vX.Y.Z` on GitHub when `VERSION` changes
on `main`.

## Layout

```
setup.sh                 runs the automated setup on the server
VERSION                  the release number (see CHANGELOG.md)
AGENTS.md                rules for coding agents (CLAUDE.md points to it)
CHANGELOG.md             what each version changed
bin/homelab-status       the status checker
bin/homelab-move         moves the checkout, with its apps and data, to another folder
bin/homelab-app          installs your own apps from a short description file (docs/apps.md)
apps/examples/           example descriptions for homelab-app
tools/                   setups run on your computer (and the server over SSH), one folder each
  sessions/setup.sh      one tmux session per project, from Ghostty (docs/sessions.md)
tests/                   tests for homelab-app (python3 -m unittest discover -s tests)
ansible/                 the playbook: one role per guide section
  site.yml               the order of the roles
  group_vars/all.yml     every setting and its default
  config.example.yml     copy to config.yml for your own settings
  roles/                 preflight, base, network, power, ssh, firewall,
                         tailscale, docker, tuning, services, dev, status
services/                optional apps: install.sh, plus one Compose folder per app
dev/                     optional dev setup: setup.sh, one script per module,
                         commands (acct, phone, avd, mac-build, dev-doctor, quiet,
                         dev-clean, dev-pause, dev-resume, lead-check, lead-pr),
                         gh wrapper, Mac script
docs/
  guide.md               the step-by-step guide
  services.md            the apps
  apps.md                your own apps: homelab-app and its description files
  sessions.md            one tmux session per project: tools/sessions
  dev.md                 software development: agents, phone, accounts, Android, iOS
  troubleshooting.md     common problems and fixes
```

## Security notes

- Nothing is exposed to the internet: there's no port forwarding, and you get in remotely through Tailscale.
- Password SSH logins are only turned off once a key is installed, so the setup can't lock you out.
- Docker ports bypass the firewall, so Docker is set to publish them on `127.0.0.1` unless you name an address.
- Secrets (the Wi-Fi password, app keys, alert tokens) stay on the server in files only root or your user can read, and are ignored by Git.
- Being in the `docker` group is equivalent to root. Only your user is added.

## Contributing

Issues and pull requests are welcome. This is a public project, so changes must work for any supported machine, not just the one you test on; see [`AGENTS.md`](AGENTS.md), which coding agents are also told to follow. Each pull request is checked by CI with `shellcheck`, `yamllint`, `ansible-lint`, a syntax check of the playbook and the Compose files, and a check that no script creates a new visible folder in the home folder. A change worth noting for users bumps [`VERSION`](VERSION) and adds a section to [`CHANGELOG.md`](CHANGELOG.md); merging it tags and publishes the release. To test a change for real, use a throwaway virtual machine (for example [Multipass](https://multipass.run) or [Lima](https://lima-vm.io)): run `./setup.sh` twice, and check the second run reports `changed=0`.

## License

[MIT](LICENSE). Contributions are accepted under the same license.
