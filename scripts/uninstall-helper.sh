#!/bin/sh
# Removes mStat's fan control service (the same as Réglages › Ventilateurs › Désinstaller).
# Fans go back to macOS automatic control.
set -eu
label="io.github.sacharoussigne.mstat.helper"
sudo launchctl bootout "system/$label" 2>/dev/null || true
sudo rm -f "/Library/PrivilegedHelperTools/$label" "/Library/LaunchDaemons/$label.plist"
echo "mStat fan service removed."
