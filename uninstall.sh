#!/usr/bin/env bash
set -euo pipefail

BIN_DIR="$HOME/.local/bin"
AGENTS_DIR="$HOME/Library/LaunchAgents"
DATA_DIR="$HOME/Library/Application Support/CodexQuotaLite"
LABEL_PREFIX="${CODEX_QUOTA_LABEL_PREFIX:-com.codexquotalite}"
FETCH_LABEL="${LABEL_PREFIX}.fetch"
MENUBAR_LABEL="${LABEL_PREFIX}.menubar"
UID_NUM="$(id -u)"

echo "==> Unloading LaunchAgents ($FETCH_LABEL, $MENUBAR_LABEL)"
launchctl bootout "gui/${UID_NUM}/${MENUBAR_LABEL}" 2>/dev/null || true
launchctl bootout "gui/${UID_NUM}/${FETCH_LABEL}" 2>/dev/null || true

rm -f "$AGENTS_DIR/${MENUBAR_LABEL}.plist" "$AGENTS_DIR/${FETCH_LABEL}.plist"
rm -f "$BIN_DIR/codex-quota-menubar" "$BIN_DIR/codex-quota-fetch"

if [[ "${1:-}" == "--purge" ]]; then
  echo "==> Removing data directory ($DATA_DIR)"
  rm -rf "$DATA_DIR"
else
  echo "Kept local cache/prefs in $DATA_DIR (pass --purge to delete)."
fi

echo "Done! CodexQuotaLite has been uninstalled."
