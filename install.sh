#!/bin/sh
# Runs as root. Usage: install.sh <user-uid>
set -e
uid="$1"
case "$uid" in ''|*[!0-9]*) exit 64;; esac
dir="$(cd "$(dirname "$0")" && pwd)"
bin=/Library/PrivilegedHelperTools/local.fanim.helper
plist=/Library/LaunchDaemons/local.fanim.helper.plist
launchctl bootout system/local.fanim.helper 2>/dev/null || true
mkdir -p /Library/PrivilegedHelperTools
install -o root -g wheel -m 755 "$dir/fanim-helper" "$bin"
cat > "$plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>local.fanim.helper</string>
  <key>ProgramArguments</key><array><string>$bin</string><string>/var/run/fanim.sock</string><string>$uid</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
</dict></plist>
P
chown root:wheel "$plist"; chmod 644 "$plist"
sleep 1
launchctl bootstrap system "$plist"
