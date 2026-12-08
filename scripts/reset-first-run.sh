#!/bin/bash
# Puts PerKey back to a clean first-run state:
# - quits the app
# - archives the current configuration and log
# - writes an empty configuration (no keyboards, onboarding not completed)
# - revokes every TCC permission, so the next launch asks again
set -euo pipefail

SUP="$HOME/Library/Application Support/PerKey"
STAMP="$(date +%Y%m%d-%H%M%S)"

echo "==> Quitting PerKey"
osascript -e 'quit app "PerKey"' >/dev/null 2>&1 || true
sleep 2
pkill -f "PerKey.app/Contents/MacOS/PerKey" 2>/dev/null || true
sleep 1

echo "==> Archiving current state"
mkdir -p "$SUP"
if [ -f "$SUP/config.json" ]; then
    cp "$SUP/config.json" "$SUP/config.before-reset-$STAMP.json"
fi
rm -f "$SUP/status.json"
if [ -s "$SUP/perkey.log" ]; then
    mv "$SUP/perkey.log" "$SUP/perkey.log.bak-$STAMP"
fi

echo "==> Writing first-run configuration"
cat > "$SUP/config.json" <<'JSON'
{
  "version" : 2,
  "sound" : "Pop",
  "sound_enabled" : true,
  "volume" : 0.8,
  "devices" : [],
  "onboarding_completed" : false
}
JSON

echo "==> Revoking permissions"
tccutil reset All com.perkey.app >/dev/null 2>&1 || true

echo "==> Done. PerKey is ready for a first launch."
