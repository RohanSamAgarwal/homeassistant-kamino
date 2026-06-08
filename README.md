# homeassistant-kamino

Home Assistant + Matter, running in Docker on the **Kamino** homeserver.

This is the local "smart-home brain" for the house. It unifies devices from
**any** brand (Nest thermostat, smart plugs, future gear) behind one local API,
so other projects — like the **R4-P17 Discord bot** — can read sensor values and
control devices through a single, stable interface.

The first thing it's being used for: an **evening "open the windows or not?"**
note that compares the indoor temperature/humidity (from the Nest thermostat)
against the outdoor weather, delivered via R4-P17 on Discord.

---

## Table of contents

1. [How it all fits together](#1-how-it-all-fits-together)
2. [What's in this repo](#2-whats-in-this-repo)
3. [Deployment on Kamino](#3-deployment-on-kamino)
4. [First-time setup (do this once)](#4-first-time-setup-do-this-once)
5. [Pairing the Nest thermostat over Matter](#5-pairing-the-nest-thermostat-over-matter)
6. [Adding smart plugs & other devices](#6-adding-smart-plugs--other-devices)
7. [How the R4 bot reads from Home Assistant](#7-how-the-r4-bot-reads-from-home-assistant)
8. [Everyday operations cheat sheet](#8-everyday-operations-cheat-sheet)
9. [Remote access & security](#9-remote-access--security)
10. [Backups](#10-backups)
11. [Troubleshooting](#11-troubleshooting)
12. [Glossary](#12-glossary)

---

## 1. How it all fits together

```
  Nest Thermostat ──(Matter, local)──┐
  Smart plugs ──────(brand integr.)──┤
  Future devices ───────────────────┤──►  Home Assistant  ──►  REST API  ──►  R4-P17 bot  ──►  Discord
                                     │      (the "brain")        (:8123)
  Outdoor weather (OpenWeatherMap) ──┘  ◄── the bot fetches this itself
```

- **Home Assistant (HA)** is the hub. Every device becomes an *entity* with a
  *state* (e.g. `sensor.thermostat_temperature` = `71.2`). HA runs entirely on
  Kamino — no cloud dependency for core function.
- **Matter Server** is a helper container that lets HA act as a *Matter
  controller*, which is how it pairs and reads the Nest thermostat locally.
- **R4-P17** (separate repo) talks to HA's REST API over `localhost` to read
  values and (later) flip plugs, then posts to Discord.

Two containers, both on **host networking** (required — see below).

---

## 2. What's in this repo

| File | Purpose |
|------|---------|
| `docker-compose.yml` | Defines the two containers (HA + Matter Server). |
| `deploy.sh` | What the Kamino cron job runs: `git pull` + `docker compose up -d`. Idempotent. |
| `.env.example` | Template for `.env` (timezone, etc.). Copy to `.env` on the server. |
| `.gitignore` | Keeps runtime state and secrets **out** of git. |
| `README.md` | This file. |

**What is _not_ in git (and why):** Home Assistant generates its own config at
`./homeassistant/config/` the first time it runs — and that folder holds
**secrets, access tokens, and your paired-device credentials**. It is gitignored
on purpose. The repo holds the *recipe*; the *live state* stays on Kamino (and is
backed up separately — see [Backups](#10-backups)).

> Because of this, **rebuilding/recreating the containers never wipes your
> setup** — the config folder is a bind mount that persists across rebuilds.

---

## 3. Deployment on Kamino

This follows the same pull-from-GitHub pattern as the other Kamino services,
with one difference: **HA is a prebuilt image, so there's no build step** — new
versions come from `docker compose pull`, not `docker build`.

**Kamino specifics (baked into the commands below):**

| | |
|---|---|
| Server LAN IP | `192.168.0.51` |
| Linux user | `rohan` |
| Repo location | `/home/rohan/homeassistant-kamino` (top-level, standalone) |
| Docker Compose | v2 (`docker compose`, space — not `docker-compose`) |
| Cron cadence | `*/5 * * * *` (matches your other services) |
| Web UI | `http://192.168.0.51:8123` |

> HA lives **outside** the shared `homeserver/` stack (where C3P0, Prism, etc.
> run as subpath-routed services on one compose network). Host networking is
> incompatible with that shared bridge network, so HA is its own top-level repo
> with its own `ha.rohansagarwal.com` subdomain if/when you expose it.

### One-time install

```bash
# 1. Clone into your home dir as a top-level repo, alongside Plunder / R4-P17.
#    (HA uses host networking, so it stays standalone — NOT inside the shared
#     homeserver/ Docker stack.)
cd /home/rohan
git clone https://github.com/RohanSamAgarwal/homeassistant-kamino.git
cd homeassistant-kamino

# 2. Create your local env file
cp .env.example .env
nano .env                         # set TZ if not Central

# 3. First launch
chmod +x deploy.sh
docker compose up -d

# 4. Watch it come up
docker compose logs -f homeassistant
```

Then open **`http://192.168.0.51:8123`** in a browser and do the
[first-time setup](#4-first-time-setup-do-this-once).

### Auto-update via cron

Add a line to the crontab (matching the cadence of your other services):

```cron
*/5 * * * * /home/rohan/homeassistant-kamino/deploy.sh >> /home/rohan/homeassistant-kamino/deploy.log 2>&1
```

`deploy.sh` pulls the repo, pulls newer HA/Matter images, and runs
`docker compose up -d` — which only recreates a container if something actually
changed. Safe to run every 5 minutes.

> **Tip:** if you'd rather not check the image registry every 5 minutes, delete
> the `docker compose pull` line from `deploy.sh` and instead update HA manually
> (see the cheat sheet) or on a separate daily cron.

---

## 4. First-time setup (do this once)

1. Browse to `http://192.168.0.51:8123`.
2. HA walks you through creating the **owner account** — this is your
   username + password. **HA always requires this login; it is never open.**
3. Set your home **location**, **timezone**, and **unit system** (°F).
4. You'll land on the **Overview** dashboard. That's it — HA is running.

> Turn on multi-factor auth later under **Profile → Security** for extra safety.

---

## 5. Pairing the Nest thermostat over Matter

The goal of this first pairing is also a **test**: confirm whether the Nest
exposes **humidity** over Matter (temperature is guaranteed; humidity is not).

### Step A — add the Matter integration in HA
1. **Settings → Devices & Services → Add Integration → "Matter".**
2. When asked for the server, it should auto-detect the local Matter Server
   container. If not, use `ws://192.168.0.51:5580/ws`.

### Step B — get a pairing code from the Google Home app
1. In the **Google Home app** (Android), open the Nest thermostat.
2. **Settings (gear) → "Linked Matter apps & services" → "Link apps & services".**
3. Choose to link a new service — it shows a **pairing code / QR**.

### Step C — commission it into HA
1. Back in HA's Matter flow, enter that pairing code.
2. HA adds the thermostat. Thanks to Matter *multi-admin*, it **stays** in
   Google Home too — you're not removing it from Google.

### Step D — THE KEY TEST: does humidity appear?
- Go to **Settings → Devices & Services → Matter → the thermostat device.**
- Look at its entities. You'll definitely see a **temperature** entity. Check
  whether there's also a **humidity** entity.
  - ✅ **Humidity present** → we're done; the whole automation is free & local.
  - ❌ **No humidity** → we fall back to the **$5 SDM** route *for humidity only*
    (added as the "Google Nest" integration in HA — see note below). Temperature
    can still come from Matter.

> **SDM fallback (only if needed):** Settings → Devices & Services → Add
> Integration → "Google Nest". It uses Google's Smart Device Management API,
> which requires the one-time $5 Device Access registration and an OAuth client.
> HA handles the token refresh for you. Ask future-you (or Claude) to walk
> through it if humidity is missing.

---

## 6. Adding smart plugs & other devices

This is HA's whole point — it's brand-agnostic. For most plugs:

1. **Settings → Devices & Services → Add Integration.**
2. Search your plug's brand (e.g. *TP-Link Kasa*, *Shelly*, *Tasmota*,
   *Tuya/Smart Life*, *Meross*, *Wemo*).
3. Follow the prompts. Many integrations are **local** (fast, no vendor cloud);
   some are cloud-based — HA tells you which.

Each plug then appears as a `switch.<name>` entity you can toggle from the UI,
from automations, or from the R4 bot via the REST API.

> Don't see your brand? Search the integration list — HA supports 2000+. If a
> plug speaks Matter, pair it exactly like the Nest in section 5.

---

## 7. How the R4 bot reads from Home Assistant

R4-P17 talks to HA over its **local REST API** with a long-lived token. Because
both run on Kamino, the bot uses `http://localhost:8123` — nothing leaves the box.

### Create a token for the bot
1. In HA: **Profile (bottom-left) → Security → Long-Lived Access Tokens →
   Create Token.**
2. Copy it (you only see it once) and add it to R4's `r4p17-config.env`:
   ```
   HA_BASE_URL=http://localhost:8123
   HA_TOKEN=<the-long-lived-token>
   ```

### Read a sensor value
```bash
curl -s http://localhost:8123/api/states/sensor.thermostat_temperature \
  -H "Authorization: Bearer $HA_TOKEN" | jq .state
```

Returns JSON like:
```json
{ "entity_id": "sensor.thermostat_temperature", "state": "71.2",
  "attributes": { "unit_of_measurement": "°F" }, ... }
```

### Control a device (e.g. toggle a plug)
```bash
curl -s -X POST http://localhost:8123/api/services/switch/turn_on \
  -H "Authorization: Bearer $HA_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"entity_id": "switch.living_room_plug"}'
```

> **Finding entity names:** Settings → Devices & Services → Entities, or use the
> **Developer Tools → States** tab to browse every entity and its current value.
> That States tab is also the fastest way to confirm the exact `entity_id` to put
> in the bot.

The bot's planned `nest.js` module is just a thin wrapper around the GET call
above — so it doesn't care whether the reading came from Matter or SDM.

---

## 8. Everyday operations cheat sheet

Run these from `~/homeassistant-kamino` on Kamino.

| Task | Command |
|------|---------|
| Start everything | `docker compose up -d` |
| Stop everything | `docker compose down` |
| Restart just HA | `docker compose restart homeassistant` |
| Live HA logs | `docker compose logs -f homeassistant` |
| Live Matter logs | `docker compose logs -f matter-server` |
| Update HA/Matter to latest | `docker compose pull && docker compose up -d` |
| See what's running | `docker compose ps` |
| Pull latest repo + apply | `./deploy.sh` |

**Editing config:** Most settings are changed in the **web UI**. For advanced
YAML edits, the files live in `./homeassistant/config/` on Kamino (e.g.
`configuration.yaml`). After editing YAML, restart HA or use
**Developer Tools → YAML → Restart**.

---

## 9. Remote access & security

**Default (this setup): LAN-only.** HA is reachable only on your home network at
`http://192.168.0.51:8123`. Nothing is exposed to the internet. The window
automation doesn't need remote access — the bot talks to HA over `localhost`.

If you later want to reach HA from your phone *away from home*, pick one:

### Option A — Tailscale (recommended)
A free private VPN mesh. HA stays completely unexposed to the public internet;
your phone joins the same private network and reaches `http://192.168.0.51:8123`
as if you were home. No public login page to attack.
- Install Tailscale on Kamino and on your phone, log into both with the same
  account. Done. (Optional: run it as a third container.)

### Option B — Public subdomain via Caddy + Basic Auth
A real URL (`ha.rohansagarwal.com`) protected by a second username/password gate
*in front of* HA. Add to your Caddyfile:

```caddy
ha.rohansagarwal.com {
    # Second gate before requests reach HA. Generate the hash with:
    #   caddy hash-password --plaintext 'your-password'
    basic_auth {
        rohan <bcrypt-hash-here>
    }
    reverse_proxy localhost:8123
}
```
> Note: Basic Auth interferes with the HA **mobile app**. For app use, prefer
> Tailscale (Option A) or turn on HA's built-in MFA instead of Basic Auth.

**Either way**, Home Assistant's own account login is always in effect. Turn on
MFA under **Profile → Security**.

---

## 10. Backups

The thing worth backing up is `./homeassistant/config/` (everything you've
configured + paired). Two easy options:

- **HA's built-in backups:** Settings → System → Backups → Create Backup. Pulls
  a single restorable `.tar`. Download it somewhere safe periodically.
- **Folder snapshot:** `tar czf ha-backup-$(date +%F).tar.gz homeassistant/config`
  and copy it off the box.

To restore: drop the config back in place and `docker compose up -d`.

> Reminder: this folder is gitignored — backups are how you protect it, **not**
> git.

---

## 11. Troubleshooting

**Matter won't pair / devices not discovered**
- Almost always a **networking** issue. Confirm both services have
  `network_mode: host` in `docker-compose.yml` (Matter needs mDNS/multicast,
  which the default Docker bridge blocks).
- Confirm **Kamino and the Nest are on the same subnet/VLAN** (same WiFi
  network). Matter is local — they must see each other.
- Check the Matter logs: `docker compose logs -f matter-server`.

**Can't reach `http://192.168.0.51:8123`**
- Is the container up? `docker compose ps`
- Check HA logs for startup errors: `docker compose logs homeassistant`
- Firewall on Kamino blocking 8123 on the LAN?

**HA started but a device is "unavailable"**
- For cloud integrations, check the vendor service / credentials.
- For Matter, the device may have dropped off WiFi — power-cycle it.

**Time is wrong / automations fire at the wrong hour**
- Set `TZ` in `.env` and `docker compose up -d` to recreate.

**Matter Server won't start on Ubuntu**
- The `security_opt: apparmor=unconfined` line in the compose handles the common
  AppArmor/mDNS conflict. If it persists, check `docker compose logs matter-server`.

---

## 12. Glossary

- **Home Assistant (HA):** local home-automation hub. The "brain."
- **Matter:** open, local smart-home standard. How we read the Nest for free.
- **Matter Server:** helper container that makes HA a Matter controller.
- **Entity:** one data point or controllable thing in HA (`sensor.*`, `switch.*`).
- **Integration:** the code that teaches HA to talk to a device/brand.
- **Commissioning:** pairing a Matter device into a controller via a code/QR.
- **Multi-admin:** a Matter device belonging to several controllers at once
  (so the Nest stays in Google Home *and* HA).
- **SDM (Smart Device Management):** Google's $5 cloud API for Nest gear — our
  fallback if Matter doesn't expose humidity.
- **Long-lived token:** the bearer token the R4 bot uses to call HA's API.

---

*Maintained for the Kamino homeserver. Pairs with the `R4-P17` bot repo.*
