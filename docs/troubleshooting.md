# Troubleshooting

Start with `sudo homelab-status`: most problems show up there, with a suggested fix. The log of each `setup.sh` run is in `~/.local/state/homelab/` on the server.

## Setup

| You see | Cause and fix |
|---|---|
| `run this on the server itself` | `setup.sh` was run on your own computer. Run it after `ssh homelab`, in the folder you cloned. |
| `run this as your normal user, not root` | Run `./setup.sh` without `sudo`. It asks for your password when it needs it. |
| `can't reach archive.ubuntu.com` | The server has no internet connection. Check `ip -br a` and `ip route`. A cable is the quickest fix. |
| `This needs Ubuntu Server 24.04 or 26.04 LTS` | Other releases aren't tested. To try anyway: `./setup.sh -e homelab_skip_os_check=true`. |
| `wifi_ssid is set, but this machine has no wireless interface` | Linux has no driver for the card, or it's turned off. Run `lspci -nnk \| grep -iA3 network` (or `lsusb` for USB adapters) and check the firmware settings. |
| `SSH password login is still ON because … has no SSH key yet` | That's a safeguard. Copy your key (guide, step 5) or set `ssh_authorized_keys`, then run `./setup.sh --tags ssh`. |
| `The new network configuration was rejected, so it was undone` | netplan didn't accept the settings. The error is just above that line. Check `wifi_ssid`, `wifi_password` and `wifi_interface`. |
| `Setup applied: version …, but … is at …` | `git pull` brought a newer version that hasn't been applied. Run `./setup.sh` in the checkout. It also shows after you edit a tracked file (`modified`): run `./setup.sh` again to record it, or undo the edit. |
| A step fails partway | Fix what the message says, then run `./setup.sh` again. Steps that are already done are skipped. Add `-v` for more detail. |

## SSH

| You see | Cause and fix |
|---|---|
| `Permission denied (publickey)` | Password login is off and your key isn't on the server. Log in at the machine and add your public key to `~/.ssh/authorized_keys`. |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | The server was reinstalled, or another device had this address. First read the real fingerprint at the server: `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Then, on your computer, `ssh-keygen -R SERVER_IP` (and `ssh-keygen -R homelab`), connect, and type `yes` only if the fingerprint matches. |
| `Connection timed out` | The address changed (reserve it in your router, guide step 8), the server is off, or you're away from home without Tailscale. |
| `setlocale: LC_ALL: cannot change locale` | Your computer sends a locale the server doesn't have. On the server: `sudo locale-gen en_US.UTF-8`, or the locale named in the message. |
| `unsuitable terminal` or `cannot initialize terminal type` | The server doesn't know your terminal (common with newer terminals). Add `SetEnv TERM=xterm-256color` to the `Host homelab` block on your computer. |
| The session freezes | Press **Enter**, then type `~.` to close it. Frequent freezes over Wi-Fi usually mean power saving is on: `homelab-status -s network`. |

## Network

| You see | Cause and fix |
|---|---|
| `Default route … have equal priority` | Both Ethernet and Wi-Fi are up with no preference. Run `./setup.sh --tags network`, or set route metrics by hand (guide, step 8). |
| Boot waits about 2 minutes | An interface that isn't connected is waiting for a network. Mark it `optional: true` in netplan (guide, step 8). |
| `Wi-Fi power saving: on` | `sudo systemctl enable --now wifi-powersave-off@INTERFACE` (guide, step 8). Some drivers don't support turning it off. |
| Wi-Fi doesn't connect | Run `sudo netplan get` to check the settings, then `journalctl -b -u 'netplan-wpa-*'` to see why it failed. Some older cards only support 2.4 GHz networks. |
| A container on the server's IP doesn't start after a reboot | It started before the network was up. Use `127.0.0.1` with Tailscale serve, or start it again: `docker compose up -d`. |

## Docker and apps

| You see | Cause and fix |
|---|---|
| `permission denied … docker.sock` | You're not in the `docker` group yet. Log out and back in, or wait for setup to add you. |
| `range of CPUs is from 0.01 to N` | An app asks for more CPUs than the machine has. Run `./install.sh APP` again, which caps the limit. |
| A page won't open from your computer | Ports listen on the server only. Use `ssh -L PORT:localhost:PORT homelab`, or Tailscale serve (guide, step 13). |
| An app keeps restarting | Run `docker logs --tail 50 CONTAINER`. `homelab-status -s services` names the failing container. |
| The disk fills up | Run `docker system df` to see what's using it, `docker system prune` to remove what's unused, and `sudo journalctl --vacuum-size=100M` to shrink the logs. |

## Unexpected restarts or shutdowns

After it starts again, see how the previous session ended:

**▶ SERVER** · one line at a time
```bash
journalctl --list-boots
journalctl -b -1 -n 50 --no-pager
journalctl -b -1 --no-pager | grep -iE 'thermal|temperature|critical|power key|lid|powering off|rebooting|unattended'
sensors
```

`-b -1` is the previous session, `-b -2` the one before.
- **A log that stops suddenly,** with no shutdown messages, points to a power cut or a heat cut-out.
- **Temperature warnings** point to heat. Clean the vents and give the machine open space.
- **"Power key pressed"** means the power button was pushed, by hand, by something resting on it, or because it sticks. On laptops, the setup makes short presses do nothing.
- **"Rebooting" right after "unattended-upgrade"** means automatic reboots are on (`unattended_upgrades_auto_reboot`).

## Getting help

When asking for help, include the output of `sudo homelab-status --no-color` (its first line has the version) and the last lines of the newest log in `~/.local/state/homelab/`. Remove anything private first: addresses, names, keys.
