#!/bin/sh
# Usage: sudo sh uninstall.sh
launchctl bootout system/local.fanim.helper
rm -f /Library/LaunchDaemons/local.fanim.helper.plist /Library/PrivilegedHelperTools/local.fanim.helper /var/run/fanim.sock
