# Changelog

Each release of the home lab setup. The number is in [`VERSION`](VERSION);
`homelab-status --version` shows the one on a server.

Numbers follow [semantic versioning](https://semver.org): the last part goes up for
fixes, the middle part for new features, the first part when an update needs you
to do something by hand (the release notes then say what).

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
