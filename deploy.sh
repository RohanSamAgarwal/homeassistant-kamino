#!/usr/bin/env bash
# =============================================================================
#  deploy.sh — pull latest from GitHub and (re)start the containers
# =============================================================================
#  This is what the Kamino cron job runs. It is idempotent: if nothing has
#  changed, `docker compose up -d` does nothing, so it is safe to run every
#  few minutes.
#
#  Unlike the Plunder/R4 repos, Home Assistant is NOT built from source — it
#  is a prebuilt image. So there is no `docker build` step here. New HA/Matter
#  versions arrive via `docker compose pull`.
#
#  Cron example (every 5 min), matching the other Kamino services:
#    */5 * * * * /home/<user>/homeassistant-kamino/deploy.sh >> \
#                /home/<user>/homeassistant-kamino/deploy.log 2>&1
# =============================================================================
set -euo pipefail

# Always run from the repo directory (where docker-compose.yml lives)
cd "$(dirname "$0")"

echo "[deploy] $(date) — checking for updates"

# Grab latest committed changes (compose tweaks, etc.). Fast no-op if none.
git pull --ff-only

# Pull newer HA / Matter images if a new :stable was published.
# Comment this out and run it on a slower (e.g. daily) cron if you'd rather
# not hit the registry every 5 minutes.
docker compose pull --quiet

# Apply: recreates a container ONLY if its image or config actually changed.
docker compose up -d

# Tidy up any now-unused images left behind by an update.
docker image prune -f >/dev/null 2>&1 || true

echo "[deploy] $(date) — done"
