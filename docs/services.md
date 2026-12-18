# Apps

`services/` holds a set of optional, self-hosted apps, each its own Docker Compose project in its own folder, with `services/install.sh` to install and manage them. They need Docker (guide, step 13). Tailscale is optional.

| App | Ticked by default | What it does | Port | RAM (rough) |
|---|---|---|---|---|
| [gatus](https://gatus.io) | yes | Uptime checks for the other apps, with optional alerts | 8882 | ~40 MB |
| [adguard-home](https://adguard.com/adguard-home.html) | yes | Ad-blocking DNS for your devices | 3000, DNS 53 | 30-130 MB |
| [imgproxy](https://imgproxy.net) | yes | Resizes and converts images, local or remote | 8080 | 100+ MB |
| [beszel](https://beszel.dev) | yes | Server and container monitoring with history and alerts | 8090 | ~50 MB |
| [dozzle](https://dozzle.dev) | yes | Live container logs in the browser | 8888 | ~30 MB |
| [diun](https://crazymax.dev/diun/) | yes | Tells you about new image versions (never updates by itself) | none | ~30 MB |
| [backrest](https://github.com/garethgeorge/backrest) | no | Scheduled, encrypted backups (restic) | 9898 | ~100 MB |

## Installing

**▶ SERVER**
```bash
~/homelab/services/install.sh
```

A menu lets you tick apps on and off. The installer then works through them one by one, showing each step: preparing settings, pulling and starting, waiting until the app is running (and healthy, if it has a health check), and sharing it. If an app doesn't come up, it shows the container's last log lines, carries on with the others, and lists the result for each app at the end.

- **Web pages** listen on the server only (`127.0.0.1`). If Tailscale is logged in, each page is also shared with your Tailscale devices at `https://SERVER-NAME.YOUR-TAILNET.ts.net:PORT`. Sharing needs `sudo`, so you'll be asked for your password. The first time, Tailscale may ask you to turn on HTTPS for your tailnet; the server's name then appears in public certificate logs.
- **Without Tailscale,** open a page from your computer with `ssh -L 8888:localhost:8888 homelab`, then <http://localhost:8888>.
- **Settings and secrets** are generated into each app's `.env` file (mode 600), which stays on the server and is ignored by Git.
- Unticking an installed app in the menu doesn't remove it. Use `--remove`.

## Everyday commands

Run these in `~/homelab/services` on the server:

| Command | Does |
|---|---|
| `./install.sh --list` | lists what's available and what's installed |
| `./install.sh --status` | shows the state of Docker and the apps (uses `homelab-status`) |
| `./install.sh backrest dozzle` | installs the named apps without the menu |
| `./install.sh --update` | pulls newer images, restarts, and checks each app comes back |
| `./install.sh --remove dozzle` | stops and removes the containers, keeping the app's data |
| `./install.sh --telegram` | sets up or changes Telegram alerts |
| `./install.sh --no-serve …` | skips sharing over Tailscale |

## App notes

### Gatus

Gatus checks each installed app every 2 minutes, plus the server's own internet connection (a DNS lookup through 1.1.1.1). `install.sh` writes `gatus/config/config.yaml` and rewrites it whenever you add or remove an app, so don't edit it. Put your own checks in `gatus/config/custom.yaml` instead: Gatus merges every file in that folder and reloads them by itself. See the [Gatus documentation](https://github.com/TwiN/gatus#configuration) for what a check can do.

### AdGuard Home

- **With Tailscale running,** DNS answers on the server's Tailscale address only. Finish in the [Tailscale admin console](https://login.tailscale.com/admin/dns): add that address as a custom nameserver and turn on *Override local DNS*. All your Tailscale devices then block ads, at home and away. The installer also stops the server itself from using that DNS, so the server doesn't depend on its own container.
- **Without Tailscale,** DNS answers on the server's local network address. Set your router to hand out that address as the DNS server, and reserve the server's address in the router (guide, step 8) so it doesn't change.
- In AdGuard's setup wizard, set the web interface port to **3000** (not the suggested 80), and leave DNS on 53.
- Before removing it, point your devices back at another DNS server, or they lose name lookups.

### imgproxy

It serves only signed URLs, using a key and salt generated at install. Put local images in `services/imgproxy/images/`, then:

```bash
./imgurl.sh photo.jpg 400                    # 400 px wide, as WebP
./imgurl.sh https://example.com/a.png 0 300 avif
```

It can't fetch from addresses on your home network, and it has no cache, so every request is processed again.

### Beszel

After install, open its page, create your account, click **Add System**, choose Docker, and set *Host / IP* to `/beszel_socket/beszel.sock`. Paste the key and token it shows into the installer's prompt (or run `./install.sh beszel` later), which starts the agent.

### Dozzle, Diun, Beszel's agent

These read the Docker socket, which gives broad control of Docker. That's fine on a private network, but never expose them to the internet.

### Backrest

It sees the whole `services` folder as `/userdata`. Back it up to *another* machine or a cloud storage provider. Exclude `backrest/cache` and `backrest/tmp`. Databases copied while running may not restore cleanly, so stop an app before taking a backup you'll rely on.

## Telegram alerts (optional)

The installer offers to connect a Telegram bot the first time you install an app that can send alerts. Create one by messaging [@BotFather](https://t.me/BotFather) with `/newbot`, then paste the token. The installer finds your chat ID by itself, sends a test message, and keeps both in `services/telegram.env` (mode 600). Gatus and Diun are configured automatically. For Beszel (*Settings → Notifications*) and Backrest (a hook), paste the `telegram://…` URL the installer prints.

Nothing on the server can tell you that the server itself, or your internet connection, is down. For that, use a check from outside, such as a "dead man's switch" service that alerts you when the server stops sending it regular pings.

## Hardware video transcoding

Media apps such as Jellyfin can use the processor's built-in graphics to convert video. Check that the server has a render device, and note its group number:

```bash
ls -l /dev/dri/                        # renderD128 is the usual one
getent group render | cut -d: -f3      # the group number
```

Then give the container access in its `compose.yaml`:

```yaml
    devices: ["/dev/dri/renderD128:/dev/dri/renderD128"]
    group_add: ["RENDER_GROUP_NUMBER"]
```

## Adding your own app

Create `services/APP/compose.yaml` following the pattern of the others:
- pin at least the major version of the image;
- publish ports as `127.0.0.1:PORT:PORT`;
- join the external `homelab` network;
- set `mem_limit`, `cpus` and `security_opt: ["no-new-privileges:true"]`.

`homelab-status` reports on it automatically. Start it with `docker compose up -d` in its folder. To give it a menu entry, add a line to the `APPS` list in `install.sh`.
