#!/bin/bash
# Hermes bootstrap for the NobleHost generic Node egg.
# The egg runs `node index.js`; index.js spawns this script.
# First start: installs Hermes (official installer) inside the container.
# Later starts: just runs the gateway. Restarts the gateway if it exits.
set -u

export HERMES_HOME="$HOME/.hermes"
export UV_NO_CONFIG=1
LOG="$HOME/hermes-bootstrap.log"
HERMES_BIN="$HERMES_HOME/hermes-agent/.hermes/bin/hermes"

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

# Make the pre-seeded secrets visible to the gateway process itself as well.
# The .env file is hand-edited on a phone, so parse it tolerantly (CRLF, BOM,
# spaces around '=', quotes) instead of sourcing it: sourcing fails on any of
# those and leaves the token unset. Also rewrite the file itself as clean
# KEY=VALUE lines (LF, no BOM): the gateway reads the token from this file
# through its own secret scope, which ignores the process environment, so the
# file itself must be parseable.
if [ -f "$HERMES_HOME/.env" ]; then
  _clean="$HERMES_HOME/.env.clean"
  : > "$_clean"
  _keys=""
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line=${_line#$'\xef\xbb\xbf'}
    _line=${_line%$'\r'}
    case "$_line" in ''|'#'*) continue;; esac
    case "$_line" in
      *=*) _key=${_line%%=*}; _val=${_line#*=} ;;
      *:*) _key=${_line%%:*}; _val=${_line#*:} ;;
      *) continue ;;
    esac
    _key=${_key#export }
    _key=$(printf '%s' "$_key" | tr -d '[:space:]')
    _val=$(printf '%s' "$_val" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/")
    case "$_key" in ''|*[!A-Za-z0-9_]*) continue;; *) export "$_key=$_val"; printf '%s=%s\n' "$_key" "$_val" >> "$_clean"; _keys="$_keys $_key";; esac
  done < "$HERMES_HOME/.env"
  if [ -s "$_clean" ]; then
    cp "$HERMES_HOME/.env" "$HERMES_HOME/.env.bak"
    mv "$_clean" "$HERMES_HOME/.env"
    chmod 600 "$HERMES_HOME/.env"
    log "Normalized .env (clean KEY=VALUE lines)."
  else
    rm -f "$_clean"
    log "WARNING: could not parse any keys from .env."
  fi
  _tok="${TELEGRAM_BOT_TOKEN:-}"
  log "Parsed .env keys:${_keys:- (none)}"
  log "Env check: TELEGRAM_BOT_TOKEN length ${#_tok} chars."
fi

# Ensure Telegram is enabled in config.yaml. The installer writes a big
# default config.yaml (its platforms section is commented out), so "create
# only if missing" is not enough: merge the telegram block into the file
# that is already there (the token itself still comes from .env, never
# from config.yaml).
CFG="$HERMES_HOME/config.yaml"
if [ -f "$CFG" ]; then
  if awk '/^platforms:/{p=1; next} p && /^  telegram:/{print "yes"; exit} p && /^[^ #]/{p=0}' "$CFG" | grep -q yes; then
    _tmp="$CFG.tmp"
    awk '
      /^platforms:/ { in_plat=1; print; next }
      in_plat && /^[^ #]/ { in_plat=0; in_tg=0 }
      in_plat && /^  telegram:/ { print; print "    enabled: true"; in_tg=1; next }
      in_tg && /^  [a-zA-Z]/ { in_tg=0 }
      in_tg && /^    enabled:/ { next }
      { print }
    ' "$CFG" > "$_tmp" && mv "$_tmp" "$CFG"
    log "Enabled telegram in existing config.yaml."
  elif grep -q '^platforms:' "$CFG"; then
    sed -i '/^platforms:/a\  telegram:\n    enabled: true' "$CFG"
    log "Added telegram block to existing config.yaml."
  else
    printf '\nplatforms:\n  telegram:\n    enabled: true\n' >> "$CFG"
    log "Appended telegram block to config.yaml."
  fi
else
  printf 'platforms:\n  telegram:\n    enabled: true\n' > "$CFG"
  log "Created config.yaml with telegram enabled."
fi

# Auth mode: if a file named hermes-auth.flag exists in $HOME, run the Nous
# device-code login once instead of the gateway. The console will print a
# verification URL + code; open the URL on your phone, enter the code, and
# authorize in the Nous Portal. On success the CLI saves auth.json and this
# script exits — then delete the flag file and START the server again.
if [ -f "$HOME/hermes-auth.flag" ]; then
  log "Auth mode: running Nous device-code login (hermes auth add nous)..."
  "$HERMES_BIN" auth add nous --type oauth --no-browser
  rc=$?
  if [ $rc -eq 0 ]; then
    log "Nous login OK. Delete hermes-auth.flag and START the server again."
  else
    log "Nous login FAILED (exit $rc). Fix and restart to retry."
  fi
  sleep 5
  exit $rc
fi

log "Starting gateway (full log in $LOG)..."
while true; do
  "$HERMES_BIN" gateway run
  rc=$?
  log "Gateway exited (code $rc); restarting in 60s..."
  sleep 60
done
