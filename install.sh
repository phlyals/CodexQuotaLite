#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
AGENTS_DIR="$HOME/Library/LaunchAgents"
LABEL_PREFIX="${CODEX_QUOTA_LABEL_PREFIX:-com.codexquotalite}"
FETCH_LABEL="${LABEL_PREFIX}.fetch"
MENUBAR_LABEL="${LABEL_PREFIX}.menubar"
UID_NUM="$(id -u)"

mkdir -p "$BIN_DIR" "$AGENTS_DIR"

echo "==> Installing collector script to $BIN_DIR/codex-quota-fetch"
cp "$SCRIPT_DIR/codex_quota_fetch.py" "$BIN_DIR/codex-quota-fetch"
chmod +x "$BIN_DIR/codex-quota-fetch"

echo "==> Compiling native AppKit menu bar binary ($BIN_DIR/codex-quota-menubar)"
swiftc -O -framework AppKit -framework Foundation \
  "$SCRIPT_DIR/CodexQuotaMenuBar.swift" \
  -o "$BIN_DIR/codex-quota-menubar.new"
mv -f "$BIN_DIR/codex-quota-menubar.new" "$BIN_DIR/codex-quota-menubar"
chmod +x "$BIN_DIR/codex-quota-menubar"

echo "==> Writing LaunchAgents ($FETCH_LABEL, $MENUBAR_LABEL)"
cat > "$AGENTS_DIR/${FETCH_LABEL}.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${FETCH_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/python3</string>
    <string>${BIN_DIR}/codex-quota-fetch</string>
    <string>--once</string>
  </array>
  <key>StartInterval</key>
  <integer>300</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>ProcessType</key>
  <string>Background</string>
  <key>LowPriorityIO</key>
  <true/>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HOME</key>
    <string>${HOME}</string>
    <key>PATH</key>
    <string>${BIN_DIR}:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
    <key>AGY_CLI_DISABLE_AUTO_UPDATE</key>
    <string>1</string>
  </dict>
  <key>StandardOutPath</key>
  <string>/tmp/${FETCH_LABEL}.log</string>
  <key>StandardErrorPath</key>
  <string>/tmp/${FETCH_LABEL}.log</string>
</dict>
</plist>
PLIST

cat > "$AGENTS_DIR/${MENUBAR_LABEL}.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${MENUBAR_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${BIN_DIR}/codex-quota-menubar</string>
  </array>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HOME</key>
    <string>${HOME}</string>
    <key>PATH</key>
    <string>${BIN_DIR}:/usr/bin:/bin</string>
  </dict>
  <key>StandardOutPath</key>
  <string>/tmp/${MENUBAR_LABEL}.out.log</string>
  <key>StandardErrorPath</key>
  <string>/tmp/${MENUBAR_LABEL}.err.log</string>
</dict>
</plist>
PLIST

echo "==> Loading LaunchAgents"
launchctl bootout "gui/${UID_NUM}/${FETCH_LABEL}" 2>/dev/null || true
launchctl bootout "gui/${UID_NUM}/${MENUBAR_LABEL}" 2>/dev/null || true
launchctl bootstrap "gui/${UID_NUM}" "$AGENTS_DIR/${FETCH_LABEL}.plist"
launchctl bootstrap "gui/${UID_NUM}" "$AGENTS_DIR/${MENUBAR_LABEL}.plist"
launchctl kickstart -k "gui/${UID_NUM}/${FETCH_LABEL}" || true
launchctl kickstart -k "gui/${UID_NUM}/${MENUBAR_LABEL}" || true

echo "Done! CodexQuotaLite is installed and running."
