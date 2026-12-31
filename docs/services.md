# Apps

`services/` holds a set of optional, self-hosted apps, each its own Docker Compose project in its own folder, with `services/install.sh` to install and manage them. They need Docker (guide, step 13). Tailscale is optional.

| App | Ticked by default | What it does | Port | RAM (rough) |
|---|---|---|---|---|
| [adguard-home](https://adguard.com/adguard-home.html) | yes | Ad-blocking DNS for your devices | 3000, DNS 53 | 30-130 MB |
| [imgproxy](https://imgproxy.net) | yes | Resizes and converts images, local or remote | 8080 | 100+ MB |
| [beszel](https://beszel.dev) | yes | Server and container monitoring with history and alerts | 8090 | ~50 MB |
| [dozzle](https://dozzle.dev) | yes | Live container logs in the browser, inside Dragonfly at `/logs/` | none | ~30 MB |
| [diun](https://crazymax.dev/diun/) | yes | Tells you about new image versions (never updates by itself) | none | ~30 MB |
| [backrest](https://github.com/garethgeorge/backrest) | no | Scheduled, encrypted backups (restic) | 9898 | ~100 MB |
| [espocrm](https://www.espocrm.com) | no | Customers and leads: pipeline, email, calls, tasks | 8095 | ~250 MB |

## Installing

**▶ SERVER**
```bash
~/apps/homelab/services/install.sh
```

A checklist lets you pick apps: move with the **Up/Down** arrow keys (or `k`/`j`), tick or untick with **Space**, `a` ticks all, `n` none, **Enter** installs the ticked apps and `q` quits. Apps already installed start ticked. The installer then works through them one by one, showing each step: preparing settings, pulling and starting, waiting until the app is running (and healthy, if it has a health check), and sharing it. If an app doesn't come up, it shows the container's last log lines, carries on with the others, and lists the result for each app at the end.

- **Web pages** listen on the server only (`127.0.0.1`). If Tailscale is logged in, each page is also shared with your Tailscale devices at `https://SERVER-NAME.YOUR-TAILNET.ts.net:PORT`. Sharing needs `sudo`, so you'll be asked for your password. The first time, Tailscale may ask you to turn on HTTPS for your tailnet; the server's name then appears in public certificate logs.
- **Without Tailscale,** open a page from your computer with `ssh -L 8090:localhost:8090 homelab`, then <http://localhost:8090>.
- **Settings and secrets** are generated into each app's `.env` file (mode 600), which stays on the server and is ignored by Git.
- Unticking an installed app in the menu doesn't remove it. Use `--remove`.

## Everyday commands

Run these in `~/apps/homelab/services` on the server:

| Command | Does |
|---|---|
| `./install.sh --list` | lists what's available and what's installed |
| `./install.sh --status` | shows the state of Docker and the apps (uses `homelab-status`) |
| `./install.sh backrest dozzle` | installs the named apps without the menu |
| `./install.sh --update` | pulls newer images, restarts, and checks each app comes back |
| `./install.sh --remove dozzle` | stops and removes the containers, keeping the app's data |
| `./install.sh --telegram` | sets up or changes Telegram alerts |
| `./install.sh --no-serve …` | skips sharing over Tailscale |

## Service manifests: what monitoring tools watch

Uptime checks and their alerts belong to a separate monitoring tool, not this repository. Any tool
that reads service manifests picks up what the home lab installs. Every install, update and remove
writes one JSON file per installed app to `~/.config/services.d/` (`SERVICES_DIR` to change it), and
deletes the file of an app that's gone, so a new app is watched without any further step. The dev
setup does the same for what it installs: T3 Code (a systemd user service on `127.0.0.1:3773`), the
lead agent's timer, and redroid (started on demand, so it's listed but never alerts). Files that
other installers put in the folder are left alone. The files hold no secrets.

```json
{"schema": 1, "id": "beszel", "description": "Server and container monitoring with history",
 "url": "https://homelab.example.ts.net:8090", "healthUrl": "http://beszel:8090/api/health",
 "network": "homelab", "role": "metrics"}
```

| Key | Meaning |
|---|---|
| `schema`, `id` | always `1`, and the app's name |
| `description`, `url` | what it is, and its web page (`http://localhost:PORT` when Tailscale isn't in use) |
| `healthUrl` | answers 200 when the app is up. Container apps use their address on the `homelab` Docker network, so a check must run in a container on that network; native services use `127.0.0.1` |
| `network` | the Docker network `healthUrl` resolves on |
| `unit` | a systemd unit that must be active, such as `user:t3code.service` |
| `container` | the container it runs as, when that differs from `id` (redroid) |
| `role` | `metrics` (Beszel) or `logs` (Dozzle): links a monitoring tool may show next to each container |
| `alert` | `false` when it should never alert |
| `name`, `icon`, `version` | how the app is written on a dashboard's card, its icon, and its version |
| `parent` | the `id` of the service it belongs to, such as `t3code` for the lead agent's timer |
| `path` | its folder, whose size a dashboard may show |
| `stats` | figures a dashboard may show: `{"type": "prometheus", "url": …, "items": [{"label": …, "metric": …}]}`. imgproxy has it, for its requests and errors |

Diun has no `healthUrl`, because it has no web page. Older versions wrote a single
`services/monitoring.json` instead; `install.sh` deletes it.

Older versions installed Gatus here. If it is still running, `./install.sh --list` says so; remove it with `./install.sh --remove gatus` (its data stays in `services/gatus`).

## Labels for monitoring tools

Monitoring tools that can stop, start and restart containers to free memory read these labels.
`svc.control: "true"` marks an app as safe to stop and keeps it listed while it is stopped: here
that's imgproxy, Dozzle, Diun, Backrest, EspoCRM and redroid. `svc.url` is the app's web page, which
`install.sh` writes to the app's `.env` as `WEB_URL`. Stopping Backrest pauses its scheduled backups too, and stopping EspoCRM pauses its reminders and email.

`svc.control: protect` keeps two apps from ever being stopped that way. AdGuard Home has it because
stopping it takes DNS away from every device that uses it. Beszel's hub and agent have it because
metrics links lead to them. Apps installed before the labels existed get them with `./install.sh --update`.

## App notes

### AdGuard Home

- **With Tailscale running,** DNS answers on the server's Tailscale address only. Finish in the [Tailscale admin console](https://login.tailscale.com/admin/dns): add that address as a custom nameserver and turn on *Override local DNS*. All your Tailscale devices then block ads, at home and away. The installer also stops the server itself from using that DNS, so the server doesn't depend on its own container (`tailscale set --accept-dns=false`).
- **Tailscale names then don't resolve on the server itself,** so `ping my-phone` or `ssh my-mac` fails there, while your other devices are fine. `phone` and `mac-build` ask Tailscale for the address, so they keep working. For anything else, use the address `tailscale ip -4 NAME` prints. The same goes for any other DNS server you run here, such as Pi-hole. After removing it, `sudo tailscale set --accept-dns=true` brings the names back.
- **Without Tailscale,** DNS answers on the server's local network address. Set your router to hand out that address as the DNS server, and reserve the server's address in the router (guide, step 8) so it doesn't change.
- In AdGuard's setup wizard, set the web interface port to **3000** (not the suggested 80), and leave DNS on 53.
- Before removing it, point your devices back at another DNS server, or they lose name lookups.

### imgproxy

It serves only signed URLs, using a key and salt generated at install. Put local images in `services/imgproxy/images/`, then:

```bash
./imgurl.sh photo.jpg 400                    # 400 px wide, as WebP
./imgurl.sh https://example.com/a.png 0 300 avif
```

`imgurl.sh` starts the link with the address imgproxy is shared at. If it prints `http://localhost:8080` though
Tailscale is running, imgproxy was installed before Tailscale: `./install.sh --update imgproxy` corrects it.

Its counters (requests, errors, images in progress) are on port 8081 for other containers on the `homelab`
network only; Dragonfly shows them on its card.

It can't fetch from addresses on your home network, and it has no cache, so every request is processed again.

### Beszel

After install, open its page, create your account, click **Add System**, choose Docker, and set *Host / IP* to `/beszel_socket/beszel.sock`. Paste the key and token it shows into the installer's prompt (or run `./install.sh beszel` later), which starts the agent.

**Its figures on Dragonfly's card** need an API key (Beszel 0.22 or newer): add a user with the *readonly* role
and give it your system, sign in as that user, create a key under *Settings → API keys*, and put it in
Dragonfly's `.env` as `BESZEL_API_KEY`.

**Sign in with Google** instead of a password:

1. In the [Google Cloud console](https://console.cloud.google.com/apis/credentials), create an OAuth client of type *Web application*. You can also add the redirect URL to an OAuth client you already use. Add `https://SERVER.TAILNET.ts.net:8090/api/oauth2-redirect` as an authorised redirect URI, using Beszel's own address.
2. Open Beszel's admin page at `/_/` and log in. In *Settings*, turn off *Hide collection create and edit controls*. Edit the `users` collection: on its *Options* tab, turn on OAuth2, add Google with the client ID and secret, and save. Turn the setting you changed back on.
3. Log out of Beszel and sign in with Google, using the Google account with the same email as your Beszel user. New users aren't created automatically, so only existing users can sign in.
4. Once that works, turn password login off:
   ```bash
   echo "DISABLE_PASSWORD_AUTH=true" >> beszel/.env && ./install.sh --update beszel
   ```
   To turn it back on, set it to `false` and run the same update.

### Dozzle, Diun, Beszel's agent

Diun asks a registry about every container's image once a day. Give images you **build yourself** the label
`diun.enable: "false"`: no registry has them, so Diun would be refused every day.

These read the Docker socket, which gives broad control of Docker. That's fine on a private network, but never expose them to the internet.

Dozzle has no login or port of its own. Open it from Dragonfly, at `<your Dragonfly address>/logs/` or the Logs links on Dragonfly's Apps page, behind Dragonfly's Google login. Dragonfly tells Dozzle who you are with `Remote-User` and `Remote-Email` headers (Dozzle's forward-proxy login). Dozzle believes those headers, so it is only on `dragonfly-logs`, an internal Docker network it shares with Dragonfly alone. The installer creates the network. After installing Dozzle, run `~/apps/dragonfly/install.sh` once so Dragonfly finds it. The installer reminds you of that path; if Dragonfly is checked out somewhere else, set `DRAGONFLY_DIR`, for example `DRAGONFLY_DIR=/opt/dragonfly ./install.sh dozzle`. Dozzle's settings are kept in `dozzle/data`.

### Backrest

It sees the whole `services` folder as `/userdata`. Back it up to *another* machine or a cloud storage provider. Exclude `backrest/cache` and `backrest/tmp`. Databases copied while running may not restore cleanly, so stop an app before taking a backup you'll rely on.

### EspoCRM

It keeps track of leads and customers until they're won or lost. It runs as three containers: the web app, a
scheduler for reminders and email, and a MariaDB database that no other app can reach.

1. Show the first password: `grep ADMIN_PASSWORD espocrm/.env`. Log in as `admin` and change it: the menu at the top
   right, then your name, then the arrow next to *Edit*, then *Change Password*. The one in `.env` then no longer works.
2. **People and businesses:** add people under *Administration → Users*. To keep businesses apart, make a team for each
   (*Administration → Teams*) and a role that lets its members read only their team's records (*Roles*).
3. **Email:** *Administration → Outbound Emails*, with the SMTP details of your mail provider. Each person's own mailbox goes
   under *Personal Email Accounts*.
4. **For other apps** (its [API](https://docs.espocrm.com/development/api/)): *Administration → API Users*, one for each app,
   with a role that allows only what it needs. The address is EspoCRM's own, followed by `/api/v1/`.

Change it from its own screens: *Administration → Entity Manager* for fields and *Layout Manager* for pages. Those
changes are saved in `espocrm/custom/` and survive updates, so nothing needs editing in the image.

- **Updates** within version 10 come with `./install.sh --update espocrm`, which also updates its database. That can't be
  undone, so back up first.
- **Backing up:** stop it, copy `espocrm/`, start it again: `docker stop $(docker ps -q --filter label=com.docker.compose.project=espocrm)`,
  then `./install.sh espocrm`. Its files belong to the containers' own users, so copying them needs `sudo`; Backrest can read them.

## Telegram alerts (optional)

The installer offers to connect a Telegram bot the first time you install an app that can send alerts. Create one by messaging [@BotFather](https://t.me/BotFather) with `/newbot`, then paste the token. The installer finds your chat ID by itself, sends a test message, and keeps both in `services/telegram.env` (mode 600). Diun is configured automatically. Uptime alerts come from your monitoring tool, which can use the same bot. Beszel and Backrest keep their settings in their own databases, so they need one manual step each. The installer prints the steps with your bot token, chat ID and a `telegram://…` link:

- **Beszel:** *Settings → Notifications → Add URL*, paste the link, then click the bell next to your system to pick which alerts you want. Beszel only accepts links in this format; it is how Beszel sends to Telegram.
- **Backrest:** add a hook to your plan or repository and tick the error conditions. If your version lists a **Telegram** hook type, use it with the token and chat ID. Otherwise choose **Shoutrrr** and paste the link.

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
- set `mem_limit`, `cpus` and `security_opt: ["no-new-privileges:true"]`;
- if it is safe to stop when the server needs memory, add the labels `svc.control: "true"` and `svc.url: ${WEB_URL:-}`, as imgproxy does ([Labels for monitoring tools](#labels-for-monitoring-tools)).

To add an app that is only yours (a Docker image, a GitHub release, a download), use [`homelab-app`](apps.md) instead: it needs no edits to this repository, and the app still shows up in `homelab-app list`, `homelab-status` and Dragonfly.

To contribute an app to this project, create `services/APP/compose.yaml` the same way. `homelab-status` reports on it automatically. Start it with `docker compose up -d` in its folder. To give it a menu entry and a [service manifest](#service-manifests-what-monitoring-tools-watch), add a line to the `APPS` list in `install.sh`, ending with its health check address on the `homelab` network (or `-` if it has none).
