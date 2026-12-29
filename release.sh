#!/bin/sh
# Build, notarize, staple and zip: build/Fan-Control.zip
# Needs a Developer ID certificate and, once:
#   xcrun notarytool store-credentials lifinly --apple-id <apple-id> --team-id <team-id>
set -e
cd "$(dirname "$0")"
app="build/Lifinly Fan Control.app"
zip=build/Fan-Control.zip
sh build.sh
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile lifinly --wait
xcrun stapler staple "$app" # fails if Apple rejected the build
rm "$zip"
ditto -c -k --keepParent "$app" "$zip"
spctl -a -vv "$app"
echo "Ready: $zip"
