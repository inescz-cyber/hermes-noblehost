#!/bin/bash
# Hermes bootstrap for the NobleHost generic Node egg.
# The egg runs `node index.js`; index.js spawns this script.
# First start: installs Hermes (official installer) inside the container.
# Later starts: just runs the gateway. Restarts the gateway if it exits.
set -u

export HERMES_HOME="$HOME/.hermes"
export UV_NO_CONFIG=1
LOG="$HOME/hermes-bootstrap.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

for cmd in bash curl git; do
  command -v "$cmd" >/dev/null 2>&1 || { log "MISSING required tool: $cmd - cannot install Hermes"; sleep 60; exit 1; }
done

if [ ! -x "$HERMES_HOME/hermes-agent/.hermes/bin/hermes" ]; then
  log "Hermes not installed yet - running official installer (first install takes ~10-15 min)..."
  curl -fsSL https://hermes-agent.nousresearch.com/install.sh -o "$HOME/hermes-install.sh" || { log "Failed to download installer"; sleep 60; exit 1; }
  bash "$HOME/hermes-install.sh" --non-interactive --skip-browser --skip-computer-use >> "$LOG" 2>&1
  rc=$?
  if [ $rc -ne 0 ]; then
    log "Installer failed (exit $rc). Will retry on next start (sleeping 60s)."
    sleep 60
    exit 1
  fi
  log "Installer finished OK."
else
  log "Hermes already installed."
fi

# Optional pre-seeded credentials: if a file named hermes.env was uploaded
# next to this script (via SFTP or the panel file manager), copy it to the
# Hermes .env (Telegram token, Nous API key, ...). Never commit secrets to git.
if [ -f "$HOME/hermes.env" ]; then
  cp "$HOME/hermes.env" "$HERMES_HOME/.env"
  chmod 600 "$HERMES_HOME/.env"
  log "Pre-seeded .env installed from hermes.env."
fi

HERMES_BIN="$HERMES_HOME/hermes-agent/.hermes/bin/hermes"
log "Starting gateway (full log in $LOG)..."
while true; do
  "$HERMES_BIN" gateway run
  rc=$?
  log "Gateway exited (code $rc); restarting in 60s..."
  sleep 60
done
