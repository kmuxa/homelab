# Notes for coding agents

This is a **public** project. Anyone with a machine running Ubuntu Server can use it, so every change must work for them, not just for the maintainer.

## Rules every agent follows

1. **Write for all users, not for the machine you are on.** Never base a decision on this computer's hardware, hostname, username, paths, network, installed tools, firewall, or restrictions, or on anything you notice about the maintainer's setup. If something only works here, it does not belong in the repo.
2. **Nothing personal in the repo.** No real usernames, hostnames, IP addresses, domains, emails, keys or tokens in code, docs, examples or commit messages. Use placeholders (`<your server>`, `example.com`) and settings with sensible defaults. Per-user values live in `ansible/config.yml` and similar files, which are ignored by Git.
3. **Don't hard-code `/home/<name>`.** Use `$HOME`, the configured user, or the existing variables. Don't create new visible folders in the home folder (CI checks this with `dev/check-home-paths.sh`).
4. **Support what the README says is supported**: Ubuntu Server 24.04 and 26.04 LTS, x86-64 and ARM64, Ethernet, Wi-Fi or both, desktop, laptop, mini PC or VM. Don't assume a laptop, Wi-Fi, a particular CPU, or a particular amount of RAM above the stated minimum.
5. **Stay idempotent.** `./setup.sh` must be safe to run again, and the second run must report `changed=0`. Never overwrite a user's edits or data.
6. **Keep it generic.** Prefer settings (documented in `ansible/group_vars/all.yml`) over constants, and keep the by-hand guide in `docs/` in step with the automated setup.
7. **Don't look up Tailscale names through DNS.** They don't resolve on a server that ignores Tailscale's DNS (`tailscale set --accept-dns=false`), which any DNS server running on it needs: AdGuard Home sets it, and Pi-hole or similar would too. In `dev/bin`, get the address with `tailnet_addr` from `dev/tailnet.sh`. A new service that changes the server's DNS says so in `docs/services.md`, and is tested with `phone status` and `mac-build check` while it runs.

## Testing status

The setup has so far been tested on **Ubuntu Server on a Linux server** only. Other Ubuntu releases, architectures, and hardware are expected to work because the code is written for them, but are not yet verified. When you test something, say what it was tested on, and don't claim more. Don't change behaviour for other users just because it worked, or failed, on the test server.

## Before you commit

- Run what CI runs: `shellcheck`, `yamllint`, `ansible-lint`, the playbook syntax check, and `dev/check-home-paths.sh` (see `.github/workflows/ci.yml`).
- A change users should know about bumps `VERSION` and adds a section to `CHANGELOG.md`.
- Update `README.md` and `docs/` when behaviour or settings change.
