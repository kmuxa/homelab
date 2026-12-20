# Setting up the server, step by step

This guide turns a machine running Ubuntu Server into an always-on home lab server that you reach over SSH, at home and away. It works for a desktop, laptop, mini PC or virtual machine, connected by Ethernet, Wi-Fi or both.

Every step here is also automated. Sections 1 to 5 are always done by hand. After that, you can either run [`setup.sh`](../setup.sh) (section 6) or keep following the guide. Both paths give the same result, and each manual section names the Ansible role that does the same thing, so you can mix them: for example, run the automation and read the guide to see what it did.

## Contents

1. [What you need](#1-what-you-need)
2. [Prepare the machine](#2-prepare-the-machine)
3. [Make the USB installer](#3-make-the-usb-installer)
4. [Install Ubuntu Server](#4-install-ubuntu-server)
5. [First login and SSH keys](#5-first-login-and-ssh-keys)
6. [Automated setup](#6-automated-setup) *(or continue by hand)*
7. [Packages and updates](#7-packages-and-updates)
8. [Network: Ethernet, Wi-Fi or both](#8-network-ethernet-wi-fi-or-both)
9. [Power](#9-power)
10. [SSH hardening](#10-ssh-hardening)
11. [Firewall](#11-firewall)
12. [Remote access with Tailscale](#12-remote-access-with-tailscale)
13. [Docker](#13-docker)
14. [Tuning](#14-tuning)
15. [The status checker](#15-the-status-checker)
16. [Check your setup](#16-check-your-setup)
17. [Living with it](#17-living-with-it)

## How to read this guide

Every command block has a label:

| Label | Meaning |
|---|---|
| **▶ YOUR COMPUTER** | Run it in a terminal on the computer you work from, **not** logged into the server |
| **▶ SERVER** | Run it on the server: after `ssh homelab`, or at its own keyboard |
| **📄 File contents** | Text that goes inside a file. Don't run it as a command |
| **✏️ Change first** | Contains placeholders. Replace them before running |

- **Placeholders:** `USER` is your username on the server, `SERVER_IP` its local IP address, and `homelab` the short name you'll use for it over SSH (pick any). Text after `#` is a comment.
- **Your computer** can run macOS, Linux or Windows 10/11. All three include an OpenSSH client: use Terminal, a Linux terminal, or PowerShell on Windows. Where Windows differs, the guide says so.
- **Check the prompt before you paste,** so a server command doesn't run on your computer, or the other way round.
- Blocks marked **"one line at a time"** contain commands that ask questions, reboot or log you out, which would swallow the lines after them. Other blocks can be pasted whole. Before pasting a whole block that uses `sudo`, run `sudo -v` first, so the password prompt doesn't swallow a line.
- A line ending in `\`, and everything from `<<'EOF'` to `EOF`, is one command.

---

## 1. What you need

- **The server:** any 64-bit x86 (Intel/AMD) or ARM machine that can run Ubuntu Server, with at least 2 GB of RAM (4 GB or more is comfortable for several apps) and 25 GB of disk. An SSD makes everything feel much faster than a hard drive.
- **A network connection:** Ethernet, Wi-Fi, or both. Ethernet is more reliable for a server. With both, the setup uses Ethernet first and falls back to Wi-Fi.
- **A USB stick** of 4 GB or more, which gets erased.
- **Another computer** to work from, with an SSH client (built into macOS, Linux and Windows 10/11).
- **Optional:** a free [Tailscale](https://tailscale.com) account, to reach the server from outside your home without opening ports on your router.

## 2. Prepare the machine

**▶ At the machine.**

- **Back up anything you want to keep.** The install erases the whole disk.
- **Firmware (BIOS/UEFI) settings,** usually reached by pressing F2, F10, F12, Del or Esc at power-on:
  - Turn on the setting that powers the machine back on after a power cut. It's often called *Restore on AC power loss* or *After power failure: Power on*. Many laptops don't have it.
  - Make sure USB booting is allowed. You can leave Secure Boot on: Ubuntu supports it.
  - If the Wi-Fi card can be turned off in the firmware, make sure it's on.
- **Laptops:** clean the fan and vents, and remove a swollen battery. The setup keeps a laptop running with the lid closed, but it still needs open air around it, so don't put it in a drawer or bag.
- **Have a fallback connection ready** if you plan to use Wi-Fi only: an Ethernet cable, or a phone with USB tethering. Some Wi-Fi cards need drivers the installer may lack.

## 3. Make the USB installer

**▶ YOUR COMPUTER.**

1. Download the **Ubuntu Server** ISO for the current LTS release from <https://ubuntu.com/download/server>. Pick *ARM* only if the server has an ARM processor.
2. Check the download isn't corrupted. Compare the result with the matching line of `SHA256SUMS`, which is in the same folder as the ISO on <https://releases.ubuntu.com/>:
   - macOS: `shasum -a 256 ~/Downloads/ubuntu-*-live-server-*.iso`
   - Linux: `sha256sum ~/Downloads/ubuntu-*-live-server-*.iso`
   - Windows (PowerShell): `Get-FileHash $HOME\Downloads\ubuntu-*-live-server-*.iso`
3. Write it to the USB stick with [balenaEtcher](https://etcher.balena.io/) (any system) or [Rufus](https://rufus.ie/) (Windows). This erases the stick.

## 4. Install Ubuntu Server

**▶ At the machine.** Plug in the USB stick and power on. Open the boot menu (often F12, F11, F9, Esc or Option ⌥ on Macs) and pick the USB stick. Then:

1. **Language and keyboard:** your choice.
2. **Type of install:** *Ubuntu Server (minimized)* leaves out packages and services a server doesn't need. Plain *Ubuntu Server* is fine too.
3. **Network:**
   - **Ethernet** is set up by itself if the cable is plugged in.
   - **Wi-Fi:** select the wireless interface (its name starts with `wl`), choose your network and enter the password. **Do this even if Ethernet is also connected and you might use Wi-Fi later:** setting up Wi-Fi here is what installs the Wi-Fi software, and without it the server can only use Wi-Fi after it has reached the internet another way.
   - Wait until an address appears before you continue.
4. **Proxy and mirror:** leave as suggested.
5. **Storage:** *Use an entire disk*, and keep *Set up this disk as an LVM group* ticked. Leave encryption off unless you can type a passphrase at the machine after every reboot, including after power cuts. The installer gives the main volume only part of the disk; step 7 gives it the rest.
6. **Profile:** pick the server's name (for example `homelab`), your username and a strong password.
7. **SSH:** tick **Install OpenSSH server**. Leave *Import SSH identity* off for now. You'll copy your key in step 5, and importing one now turns off password login before you can test it.
8. **Featured snaps:** select none. Docker is installed properly in step 13.
9. When it finishes, choose **Reboot now** and remove the USB stick when asked.

Log in at the machine with your username and password, then find its IP address:

**▶ SERVER** (at its keyboard)
```bash
ip -br a
```
Your address is on the line for your Ethernet (`en…`/`eth…`) or Wi-Fi (`wl…`) interface, without the `/24` at the end, for example `192.168.1.50`. That is `SERVER_IP` from here on.

## 5. First login and SSH keys

You'll log in with an SSH key instead of a password: it's both safer and quicker.

**Do you already have a key?** List your public keys:

**▶ YOUR COMPUTER**
```bash
ls ~/.ssh/*.pub
```
If a file ending in `.pub` is listed (such as `id_ed25519.pub`), you have one. If not, create one and set a passphrase when asked:

**▶ YOUR COMPUTER**
```bash
ssh-keygen -t ed25519
```

Copy it to the server, then log in with it. You'll be asked for the server password once, and the second command should not ask for it at all:

**▶ YOUR COMPUTER** · one line at a time · ✏️ **Change first:** `USER`, `SERVER_IP`
```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub USER@SERVER_IP
ssh USER@SERVER_IP
```

**On Windows,** which has no `ssh-copy-id`, use this in PowerShell instead of the first line:
```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh USER@SERVER_IP "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

**Give it a short name.** Add this to `~/.ssh/config` on your computer (on Windows: `%USERPROFILE%\.ssh\config`), creating the file if needed. After that, `ssh homelab` is all you type.

**📄 File contents** · ✏️ **Change first:** `SERVER_IP`, `USER`
```
Host homelab
  HostName SERVER_IP          # becomes the Tailscale name in step 12
  User USER
  IdentityFile ~/.ssh/id_ed25519
  ServerAliveInterval 30      # notice a dropped connection quickly
```

If you see **"REMOTE HOST IDENTIFICATION HAS CHANGED"**, another device or an earlier install used this address. See [troubleshooting](troubleshooting.md#ssh).

## 6. Automated setup

Run this to have everything from step 7 onwards done for you. Otherwise, skip to step 7.

You can run it **on the server** (A, simplest) or **from your computer** over SSH (B).

### A. Run it on the server

Get this repository onto the server:

**▶ SERVER** · one line at a time
```bash
sudo apt update && sudo apt install -y git
git clone https://github.com/kmuxa/homelab.git ~/apps/homelab
cd ~/apps/homelab
```

**Optional: change the settings.** The defaults suit most machines. To change them, copy the example file and edit it. Each setting is explained in [`ansible/group_vars/all.yml`](../ansible/group_vars/all.yml).

**▶ SERVER** · one line at a time
```bash
cp ansible/config.example.yml ansible/config.yml
nano ansible/config.yml                      # save: Ctrl+O, Enter; quit: Ctrl+X
```
> **Your server's name is kept.** Setup never renames the server unless you set `homelab_hostname`. `homelab` in this guide is just an example name, and the `Host` name in your SSH config is only a nickname on your computer, so use whatever you like.

The settings you're most likely to want:

| Setting | What it does |
|---|---|
| `homelab_timezone` | for example `Europe/Berlin` (list them with `timedatectl list-timezones`) |
| `wifi_ssid`, `wifi_password` | connect to Wi-Fi, if the installer didn't |
| `tailscale_enabled: false` | skip Tailscale |
| `ssh_authorized_keys` | add public keys (password login stays on until at least one key exists) |

**Adding your key to `config.yml`.** Step 5 already put your key on the server, so this is optional, but listing it here makes the playbook keep it. `ssh_authorized_keys` takes the key's text, not a file name: print it on your computer with `cat ~/.ssh/id_ed25519.pub` and paste the whole `ssh-ed25519 …` line into `ansible/config.yml`, with the leading `- ` and no `#`:

```yaml
ssh_authorized_keys:
  - ssh-ed25519 AAAAC3Nza... you@laptop
```

Then run it:

**▶ SERVER**
```bash
./setup.sh
```

It works in four phases and tells you which one it's in. It checks the machine, installs Ansible (in its own folder, not system-wide), applies each step, and finishes with a status report. Every step is listed as `ok` (already right) or `changed` (just fixed). It ends with anything you need to do yourself, such as logging in to Tailscale or rebooting. It's safe to run again at any time: steps that are already done are skipped.

| You want to | Run |
|---|---|
| See what would change, without changing anything | `./setup.sh --check` |
| Run only some parts | `./setup.sh --tags docker,ssh` |
| Skip some parts | `./setup.sh --skip-tags tailscale` |
| Change a setting for one run | `./setup.sh -e homelab_timezone=UTC` |

### B. Run it from your computer instead

You need Ansible on your computer (macOS: `brew install ansible`; Linux: `sudo apt install ansible` or `pipx install ansible`; Windows: use WSL) and SSH key login to the server from step 5.

**1. Know the server's IP address.** It's the `SERVER_IP` you found at the end of [step 4](#4-install-ubuntu-server) (run `ip -br a` on the server to see it again), and you should be able to log in with `ssh USER@SERVER_IP`.

**2. Get this repository onto your computer and create the inventory:**

**▶ YOUR COMPUTER** · one line at a time
```bash
git clone https://github.com/kmuxa/homelab.git ~/homelab
cd ~/homelab/ansible
cp inventory.example.yml inventory.yml
cp config.example.yml config.yml        # optional: your settings
nano inventory.yml
```

**📄 File contents** · `ansible/inventory.yml` · ✏️ **Change first:** `ansible_host`, `ansible_user`
```yaml
homelab:
  hosts:
    server:
      ansible_host: 192.168.1.50      # the IP address from step 1
      ansible_user: USER              # the username you log in with; it must be able to use sudo
      # ansible_ssh_private_key_file: ~/.ssh/id_ed25519
```

In this mode, `config.yml` is on your computer, so `ssh_authorized_keys` is easy: run `cat ~/.ssh/id_ed25519.pub` and paste the line in as shown in A.

**3. Run it:**

**▶ YOUR COMPUTER** · from `~/homelab/ansible`
```bash
ansible-galaxy collection install -r requirements.yml
ansible-playbook site.yml -K -e @config.yml
```
`-K` asks for the server user's sudo password. Add `--check` first to preview. If you didn't create a `config.yml`, leave out `-e @config.yml`.

The playbook also clones this repository to `~/apps/homelab` on the server, so the apps and updates work there the same way as in A. It checks out the version on GitHub (set `homelab_repo` to use your fork), not the copy on your computer.

Also worth doing now: [reserve the server's address in your router](#keep-the-same-address), so your SSH config keeps working.

When it's finished, go to [step 12](#on-your-computer) to set up your computer for Tailscale (if you use it), then [step 16](#16-check-your-setup).

---

## 7. Packages and updates

*Automated by: role `base` (tag `base`)*

Install updates and the basic tools:

**▶ SERVER** · one line at a time
```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y --no-install-recommends ca-certificates curl git htop locales lm-sensors lvm2 \
  nano pciutils python3 rsync tmux ufw unattended-upgrades usbutils
sudo locale-gen en_US.UTF-8          # stops locale warnings when you SSH in from another computer
```

If a blue screen asks about the console, choose **Guess optimal character set** (UTF-8).

**Turn on automatic security updates:**

**▶ SERVER** · paste the whole block
```bash
sudo tee /etc/apt/apt.conf.d/20auto-upgrades >/dev/null <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
sudo tee /etc/apt/apt.conf.d/52homelab-unattended-upgrades >/dev/null <<'EOF'
// Also keep Docker and Tailscale up to date (once their repositories are added).
Unattended-Upgrade::Origins-Pattern {
        "origin=Docker,codename=${distro_codename},label=Docker CE";
        "origin=Tailscale,codename=${distro_codename}";
};
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Automatic-Reboot-Time "04:00";
EOF
sudo systemctl enable --now unattended-upgrades
```
Change `Automatic-Reboot` to `"true"` if you'd rather it reboots by itself (at the `Automatic-Reboot-Time`, 04:00 here) after updates that need it.

**Time zone and name** (optional):

**▶ SERVER** · one line at a time · ✏️ **Change first:** the zone and name
```bash
timedatectl list-timezones | grep -i berlin      # find yours
sudo timedatectl set-timezone Europe/Berlin
sudo hostnamectl set-hostname homelab            # then edit the 127.0.1.1 line in /etc/hosts to match
```

**Use the whole disk.** The installer gives the main volume only part of the disk. Check, then grow it:

**▶ SERVER** · one line at a time
```bash
sudo vgs                                          # VFree is the unused space
sudo lvextend --resizefs -l +100%FREE "$(findmnt -no SOURCE /)"
df -h /                                           # now shows the full size
```

## 8. Network: Ethernet, Wi-Fi or both

*Automated by: role `network` (tag `network`)*

Ubuntu Server configures the network with **netplan**: YAML files in `/etc/netplan/`, read in name order, with later files adding to or overriding earlier ones. The installer wrote one already. Leave it alone and add your changes in a new file, `60-homelab.yaml`.

**Look at what's there first:**

**▶ SERVER** · one line at a time
```bash
ip -br link                 # interfaces: en…/eth… = Ethernet, wl… = Wi-Fi
sudo netplan get            # the combined configuration
```

Then follow the case that matches yours.

### Ethernet only

Nothing to do: the installer set it up.

### Wi-Fi only, or adding Wi-Fi

Skip this if the installer already connected to your Wi-Fi. Otherwise, install the Wi-Fi tools (this needs internet, for example through a temporary cable or USB tethering), then write the file:

**▶ SERVER** · one line at a time
```bash
sudo apt install -y --no-install-recommends iw wpasupplicant wireless-regdb
sudo nano /etc/netplan/60-homelab.yaml
```

**📄 File contents** · ✏️ **Change first:** `wlp2s0` (your interface), the network name and password, and the country code
```yaml
network:
  version: 2
  wifis:
    wlp2s0:
      dhcp4: true
      regulatory-domain: "US"          # your two-letter country code; unlocks the right channels
      access-points:
        "Your network name":
          password: "your Wi-Fi password"
```

### Both Ethernet and Wi-Fi

With both connected, Linux needs to know which one to prefer, and boot shouldn't wait for whichever one is unplugged. Give each a *route metric* (lower wins) and mark both *optional*. Leave out the `access-points` part if the installer already set up the Wi-Fi.

**📄 File contents** of `/etc/netplan/60-homelab.yaml` · ✏️ **Change first:** the interface names, network and password
```yaml
network:
  version: 2
  ethernets:
    enp3s0:
      dhcp4: true
      optional: true                   # don't hold up boot when the cable is unplugged
      dhcp4-overrides:
        route-metric: 100              # Ethernet first
  wifis:
    wlp2s0:
      dhcp4: true
      optional: true
      dhcp4-overrides:
        route-metric: 600              # Wi-Fi is the backup
      access-points:
        "Your network name":
          password: "your Wi-Fi password"
```

### Apply it

The file holds a password, so only root may read it. `netplan try` applies the change and undoes it after 120 seconds unless you press Enter, so a mistake can't cut you off:

**▶ SERVER** (best done at the machine's keyboard) · one line at a time
```bash
sudo chmod 600 /etc/netplan/60-homelab.yaml
sudo netplan generate        # checks the file; no output means it's fine
sudo netplan try             # press Enter to keep the change
ip route show default        # with both: two routes, Ethernet with the lower metric
```

### Turn off Wi-Fi power saving

Wi-Fi power saving is a common cause of laggy or dropped SSH sessions on a server. This service turns it off whenever the interface appears:

**▶ SERVER** · paste the whole block
```bash
sudo tee /etc/systemd/system/wifi-powersave-off@.service >/dev/null <<'EOF'
[Unit]
Description=Turn off Wi-Fi power saving on %I
BindsTo=sys-subsystem-net-devices-%i.device
After=sys-subsystem-net-devices-%i.device

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=-/usr/sbin/iw dev %i set power_save off

[Install]
WantedBy=sys-subsystem-net-devices-%i.device
EOF
sudo systemctl daemon-reload
for i in $(ls /sys/class/net); do
  [ -d /sys/class/net/$i/wireless ] && sudo systemctl enable --now "wifi-powersave-off@$i"
done
iw dev | grep Interface | awk '{print $2}' | xargs -I{} iw dev {} get power_save    # "off"
```

### Keep the same address

So the address doesn't change, reserve it in your router. Most routers call this a *DHCP reservation*, *static lease* or *address reservation*, under the LAN or DHCP settings. You'll need the server's MAC address: run `ip -br link` and read the `xx:xx:xx:xx:xx:xx` on the interface's line. The name tells you which is which: `en…` (such as `eno1`) is Ethernet and `wl…` (such as `wlp0s20f3`) is Wi-Fi. Ignore `lo`, `docker0`, `tailscale0` and the like, which are virtual. With both Ethernet and Wi-Fi, each has its own MAC address and gets its own reservation. If you use Tailscale (step 12), its name works whatever the local address is, so this matters less.

## 9. Power

*Automated by: role `power` (tag `power`)*

A server should never go to sleep:

**▶ SERVER**
```bash
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
```

**Laptops only:** keep running with the lid closed. A short press of the power button then does nothing; holding it down still forces the machine off.

**▶ SERVER** · one line at a time
```bash
sudo mkdir -p /etc/systemd/logind.conf.d
printf '[Login]\nHandleLidSwitch=ignore\nHandleLidSwitchExternalPower=ignore\nHandleLidSwitchDocked=ignore\nHandlePowerKey=ignore\n' | sudo tee /etc/systemd/logind.conf.d/60-homelab.conf
sudo systemctl kill --signal=HUP systemd-logind
```

**Turn the screen off after a minute** (useful for laptops, and for any machine with a monitor attached). This takes effect after the next reboot:

**▶ SERVER** · one line at a time
```bash
echo 'GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT consoleblank=60"' | sudo tee /etc/default/grub.d/90-homelab.cfg
sudo update-grub
```

## 10. SSH hardening

*Automated by: role `ssh` (tag `ssh`)*

**Only do this once you can log in with your key (step 5),** or you'll lock yourself out. It turns off password logins and root logins, and allows only your user:

**▶ SERVER** · one line at a time
```bash
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\nX11Forwarding no\nMaxAuthTries 3\nAllowUsers %s\n' "$USER" | sudo tee /etc/ssh/sshd_config.d/00-homelab.conf
sudo sshd -t && sudo systemctl restart ssh
sudo sshd -T | grep -E '^(passwordauthentication|permitrootlogin|allowusers)'
```

The file starts with `00` because sshd uses the first value it reads for each setting. **Keep this session open** and check that a new `ssh homelab` from your computer still works before closing it.

## 11. Firewall

*Automated by: role `firewall` (tag `firewall`)*

Block everything coming in except SSH (and Tailscale, if you'll use it):

**▶ SERVER** · one line at a time (answer `y` to the last one)
```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow OpenSSH
sudo ufw allow in on tailscale0       # only if you'll use Tailscale (step 12)
sudo ufw enable
```

> **Docker bypasses this firewall.** A container port published as `8080:8080` is reachable from your network even though ufw says otherwise. Step 13 makes Docker publish ports on `127.0.0.1` (this machine only) by default to prevent surprises.

## 12. Remote access with Tailscale

*Automated by: role `tailscale` (tag `tailscale`). Optional.*

[Tailscale](https://tailscale.com) connects your devices into a private network, so you can reach the server from anywhere without opening ports on your router. The free plan is enough. Alternatives include [WireGuard](https://www.wireguard.com/) on your router, or [Headscale](https://headscale.net/) (self-hosted).

### On the server

**▶ SERVER** · one line at a time
```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up            # open the link it prints and sign in
tailscale status             # lists the server's Tailscale name and address
```

Then, in the [admin console](https://login.tailscale.com/admin/machines), open the `⋯` menu next to the server and choose **Disable key expiry**. Otherwise the server drops off your network every few months until you log it in again.

### On your computer

Install Tailscale from <https://tailscale.com/download> and sign in with the same account. Then, in your SSH config (step 5), change the `HostName` line to the server's Tailscale name:

**📄 File contents** (the `Host homelab` block in `~/.ssh/config`)
```
  HostName homelab           # the name from "tailscale status"
```

`ssh homelab` now works at home and away.

## 13. Docker

*Automated by: role `docker` (tag `docker`)*

**First, the settings,** so they apply from the first start. These set small, rotated logs, keep containers running while Docker itself updates, and make published ports private to this machine unless you name an address:

**▶ SERVER** · paste the whole block
```bash
sudo mkdir -p /etc/docker
sudo tee /etc/docker/daemon.json >/dev/null <<'EOF'
{
  "log-driver": "local",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "ip": "127.0.0.1",
  "default-network-opts": {
    "bridge": { "com.docker.network.bridge.host_binding_ipv4": "127.0.0.1" }
  },
  "live-restore": true
}
EOF
```

**Then install Docker from Docker's own repository** (Ubuntu's `docker.io` package lags behind):

**▶ SERVER** · paste the whole block
```bash
for pkg in docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc; do
  sudo apt-get remove -y $pkg 2>/dev/null
done
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "$VERSION_CODENAME")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
sudo apt update
sudo apt install -y --no-install-recommends docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker "$USER"
```

Membership of the `docker` group is equivalent to root, so only add users you trust completely. **Log out and back in** for it to take effect, then test:

**▶ SERVER**
```bash
docker run --rm hello-world
```

**Reaching a container's web page.** Because of the settings above, a port published as `3001:3001` listens only on the server itself. To open it from your computer, either:
- forward it over SSH: `ssh -L 3001:localhost:3001 homelab` (**▶ YOUR COMPUTER**), then open <http://localhost:3001>; or
- share it with your Tailscale devices only: `sudo tailscale serve --bg --https=3001 http://127.0.0.1:3001` (**▶ SERVER**), then open `https://homelab.YOUR-TAILNET.ts.net:3001`.

To make a port reachable from your whole home network (a media server for a TV, say), name the server's address: `SERVER_IP:8096:8096`. Do this only on purpose, because the firewall won't stop it.

## 14. Tuning

*Automated by: role `tuning` (tag `tuning`)*

**Compressed swap in memory (zram)** gives you more usable memory at little cost:

**▶ SERVER** · paste the whole block
```bash
sudo modprobe zram || sudo apt install -y linux-modules-extra-$(uname -r) linux-image-extra-virtual
sudo apt install -y --no-install-recommends systemd-zram-generator
printf '[zram0]\nzram-size = min(ram / 2, 4096)\ncompression-algorithm = zstd\n' | sudo tee /etc/systemd/zram-generator.conf
sudo systemctl daemon-reload && sudo systemctl restart systemd-zram-setup@zram0.service
zramctl                                  # lists /dev/zram0
```
The first line only installs something on cloud and minimal kernels, which keep zram in a separate package.

**An early out-of-memory guard (earlyoom).** Apps have memory limits, but builds and other work outside containers don't. When memory and swap are nearly gone, earlyoom ends the biggest program, preferring compilers, Java (Gradle) and emulators, and sparing SSH, Tailscale and Docker. Without it, the server stalls before the kernel's own out-of-memory killer acts, and SSH stops responding. Skip this if `systemctl is-active systemd-oomd` prints `active`.

**▶ SERVER** · paste the whole block
```bash
sudo apt install -y --no-install-recommends earlyoom
printf 'EARLYOOM_ARGS="%s"\n' '-m 5 -s 10 -r 3600 --prefer ^(java|cc1|cc1plus|compile|ld|rustc|qemu-system-.*)$ --avoid ^(sshd|tailscaled|dockerd|containerd|containerd-shim|systemd|systemd-.*|init)$' | sudo tee /etc/default/earlyoom
sudo systemctl enable earlyoom && sudo systemctl restart earlyoom
journalctl -u earlyoom -n 5 --no-pager    # shows the limits it uses
```
It acts when free memory is under 5% and free swap is under 10%. `journalctl -u earlyoom` shows what it ended, if anything.

**Cap the system log** at 200 MB:

**▶ SERVER** · one line at a time
```bash
sudo mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=200M\n' | sudo tee /etc/systemd/journald.conf.d/60-homelab.conf
sudo systemctl restart systemd-journald
```

**Turn off what a home server doesn't need.** Some of these may be missing already; "not found" is fine.

**▶ SERVER** · one line at a time
```bash
snap list                                 # if only core*, bare and snapd are listed, it's safe to remove:
sudo apt purge -y snapd
sudo systemctl disable --now multipathd.service multipathd.socket ModemManager.service   # enterprise storage, mobile modems
cloud-id                                  # if this prints "none" (installed from USB), then:
sudo touch /etc/cloud/cloud-init.disabled # cloud setup tool; only slows boot here
```

## 15. The status checker

*Automated by: role `status` (always runs)*

`homelab-status` checks everything this guide sets up and tells you what's wrong and how to fix it. Install it from this repository, and tell it where the checkout is (it reads your apps and the home lab version from there):

**▶ SERVER** · one line at a time
```bash
git clone https://github.com/kmuxa/homelab.git ~/apps/homelab      # if you haven't already
sudo install -m 0755 ~/apps/homelab/bin/homelab-status /usr/local/bin/homelab-status
sudo install -m 0755 ~/apps/homelab/bin/homelab-app /usr/local/bin/homelab-app    # for your own apps, see below
sudo mkdir -p /etc/homelab
printf "HOMELAB_USER='%s'\nHOMELAB_DIR='%s'\n" "$USER" "$HOME/apps/homelab" | sudo tee /etc/homelab/homelab.conf
```

The automated setup also records each run in `/etc/homelab/last-run`, so the report can say when a newer version was pulled but not applied. Set up by hand, the report says the last run is *not recorded*, which is fine.

### Apps of your own: `homelab-app`

The apps in [`services/`](services.md) come with this project. For anything else (a program on GitHub, a Docker image, a download, an npm or apt package), `homelab-app` installs it from a short description file, runs it as a service, and remembers what it created so it can be removed cleanly. It needs Python 3.12 or newer, which Ubuntu 24.04 and 26.04 have. The command is the one installed above; it also needs Docker (step 13) for Docker images and Tailscale (step 12) to share an app's web page, but only for the apps that use them.

**▶ SERVER**
```bash
homelab-app add OWNER/REPO       # writes ~/.config/homelab/apps/NAME.toml, then offers to install
homelab-app list                 # every app on the server
homelab-app remove NAME          # removes it; its data in ~/apps/NAME/data stays
```

Each app gets its folder in `~/apps/NAME/` and a manifest in `~/.config/services.d/`, which `homelab-status` and Dragonfly read. The description file format, examples and limits are in [docs/apps.md](apps.md). Without the command, you can still do the same by hand: a Compose file in a folder under `~/apps/`, `docker compose up -d`, and a JSON file for the manifest ([format](services.md#service-manifests-what-monitoring-tools-watch)).

## 16. Check your setup

**▶ SERVER**
```bash
sudo homelab-status
```

It checks the system, resources, network, power, security, remote access, Docker and your apps. Each line is one of:

| Mark | Meaning |
|---|---|
| `✓` | as it should be |
| `!` | a warning: worth fixing, with the fix on the next line |
| `✗` | a problem: fix it, with the fix on the next line |
| `·` | information |
| `-` | skipped (for example, it needs sudo) |

Run it with `sudo` for every check; without it, the few checks that need root are skipped. Other options:

| Option | Does |
|---|---|
| `-q` | shows only warnings and problems |
| `-s docker` | checks one section (repeatable): `system`, `resources`, `network`, `power`, `security`, `remote`, `docker`, `services` |
| `--json` | prints machine-readable output, for scripts or monitoring |
| `--sudo` | asks for your password first, so every check runs |
| `--no-color` | plain text, for pasting into a message |
| `--version` | prints the home lab version, such as `1.0.0 (de5b031)`, and exits |

The exit code is `0` when all is well, `1` with warnings and `2` with problems, so you can use it in scripts or a cron job.

Then test what matters:
1. `sudo reboot`, wait two minutes, and `ssh homelab` from your computer. On a laptop, do this with the lid closed.
2. With Tailscale: connect your computer to another network (a phone hotspot, say) and `ssh homelab` again.
3. With both Ethernet and Wi-Fi: unplug the cable, and the connection should carry on over Wi-Fi within a few seconds.

**Next:** install some apps with [`services/install.sh`](services.md), or add your own with [`homelab-app`](apps.md).

## 17. Living with it

### Updates

Security updates install by themselves (step 7), including Docker and Tailscale. Once in a while, also run:

**▶ SERVER** · one line at a time
```bash
sudo apt update && sudo apt full-upgrade
sudo homelab-status -q                    # says if a reboot is needed
~/apps/homelab/services/install.sh --update    # newer versions of your apps
homelab-app update                             # newer versions of your own apps
```

To update the setup itself: `cd ~/apps/homelab && git pull && ./setup.sh`. `homelab-status --version` shows which version you're on, and [`CHANGELOG.md`](../CHANGELOG.md) what each version changed; until `./setup.sh` has applied a pulled version, `homelab-status` warns *Setup applied: version …*. With the development setup, also run `~/apps/homelab/dev/setup.sh --update` ([docs/dev.md](dev.md#updating)). `~/apps/homelab` is a Git checkout whichever way you ran the setup. A server set up from a computer with an older version only had `services/` copied; running the playbook from your computer again (`--tags services` is enough) turns it into a checkout and keeps your app data.

### Where things live, and moving the checkout

The server keeps its home folder tidy: everything that runs the server lives in
`~/apps/` (this repository at `~/apps/homelab`, with each app's data in
`services/APP/`, and apps you added with `homelab-app` in `~/apps/NAME/`), your own development work in `~/code/` (see
[docs/dev.md](dev.md)), and tools keep their files in the usual hidden places
(`~/.config`, `~/.local/share`, `~/.local/state`, `~/.cache`).

The checkout can be anywhere: set `homelab_dir` in `ansible/config.yml`. Left
empty, it is the checkout `setup.sh` runs from on the server, else
`~/apps/homelab`.

**A server set up before this** has the checkout at `~/homelab`, and keeps
working there. To move it (apps, data and settings included):

**▶ SERVER**
```bash
~/homelab/bin/homelab-move ~/apps/homelab
```

It stops the containers that use the folder (your apps, and others that mount
it, such as a monitoring stack), moves the folder, records the new place
(`homelab_dir`, `/etc/homelab/homelab.conf`, other Compose projects' `.env`
files that named the old path), repairs the dev setup if it is installed, and
starts everything again. AdGuard's DNS is down for that minute. If it stops
partway, fix what it says and run the command it prints: it picks up where it
stopped. Afterwards, open a new SSH session; if you run the setup from your own
computer, set `homelab_dir: "/home/YOU/apps/homelab"` in your `ansible/config.yml`
there too.

### Shutting down and restarting

**▶ YOUR COMPUTER**
```bash
ssh -t homelab sudo reboot        # restart
ssh -t homelab sudo poweroff      # shut down: someone must press the power button to start it again
```
When you're away from home, use `reboot`, never `poweroff`.

### Security habits

Attackers find and use weaknesses faster than ever, so update quickly and expose as little as possible.

- **Never forward router ports** to the server. Use Tailscale (or another VPN) to get in.
- **On the router:** change the admin password, use WPA2 or WPA3 with a long password, and turn off WPS and UPnP.
- **Containers:** prefer official images and pin at least the major version. Never use `--privileged`, and never mount `/var/run/docker.sock`, without a clear reason: either gives the container control of the server.
- **Secrets** belong in `.env` files with `chmod 600`, never in Git.
- **Turn on two-factor authentication** for the accounts that control the server: Tailscale, GitHub, your email.
- **Backups:** a copy on the same disk is not a backup. Keep at least one copy on another machine, and one the server can't overwrite (a drive you unplug, for example).

**Has someone got in?** Run these now and then, so you know what normal looks like:

**▶ SERVER** · one line at a time
```bash
journalctl -u ssh --since "7 days ago" --no-pager | grep -E 'Accepted|Failed|Invalid'   # logins
cat ~/.ssh/authorized_keys        # every key here should be yours
getent group sudo docker          # only users you know
sudo ss -tulpn                    # listening services you recognise
docker ps -a                      # only containers you created
systemctl list-timers; sudo ls /etc/cron.d; crontab -l      # no unfamiliar scheduled jobs
```
Also check the [Tailscale machine list](https://login.tailscale.com/admin/machines) for devices you don't recognise. If you find something wrong, disconnect the server from the network, remove it from Tailscale, change every secret stored on it, and reinstall instead of trying to clean it.

### Working on the server

- **Editors:** `nano` and `vim` are already there. VS Code's *Remote - SSH*, JetBrains Gateway and Zed's remote development all connect with your `homelab` SSH name.
- **Long jobs:** run them inside `tmux`, so they survive a dropped connection. `tmux new -A -s main` starts or reattaches; **Ctrl+b** then **d** leaves it running. For one session per project, opened with one short command and kept across restarts, see [sessions](sessions.md).
- **Git:** give the server its own SSH key (`ssh-keygen -t ed25519 -C homelab`) and add it to your Git host. You can then revoke it without touching your computer's key.
- **Copy files:** `scp file.txt homelab:~/` or `rsync -av folder/ homelab:~/folder/` (**▶ YOUR COMPUTER**).
- **Close a frozen SSH session:** press **Enter**, then type `~.`

Something not working? See [troubleshooting](troubleshooting.md).
