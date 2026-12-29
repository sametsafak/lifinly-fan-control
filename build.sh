#!/bin/sh
set -e
cd "$(dirname "$0")"
# The theme list shared by the Lifinly apps; without the folder next door the committed copy is built.
[ -f ../LifinlyThemes/LifinlyThemes.swift ] && cp ../LifinlyThemes/LifinlyThemes.swift Sources/
# Raise this for every release and tag it v<version>; the updater compares the two.
version=${VERSION:-1.2.1}
app="build/Lifinly Fan Control.app"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
flags="-O -swift-version 5 -target arm64-apple-macos15.0 -parse-as-library"
helper="$app/Contents/Resources/fanim-helper"
swiftc $flags Sources/SMC.swift Sources/Socket.swift Sources/Helper.swift -o "$helper"
# Developer ID if there is one (needed for notarization), ad-hoc otherwise.
id=$(security find-identity -v -p codesigning | awk '/Developer ID Application/{print $2; exit}')
sign() { if [ -n "$id" ]; then codesign --force --options runtime --timestamp -s "$id" "$1"; else codesign --force -s - "$1"; fi; }
sign "$helper"
# Everything that runs as root is compiled into the app.
cat > build/Embedded.swift <<S
let helperHash = "$(shasum -a 256 "$helper" | cut -d' ' -f1)"
let installScript = "$(base64 -i install.sh)"
let uninstallScript = "$(base64 -i uninstall.sh)"
S
swiftc $flags build/Embedded.swift Sources/SMC.swift Sources/Socket.swift Sources/L10n.swift Sources/Usage.swift Sources/Model.swift Sources/Updater.swift Sources/LifinlyThemes.swift Sources/Theme.swift Sources/App.swift Sources/Views.swift -o "$app/Contents/MacOS/Fanim"
cp uninstall.sh "$app/Contents/Resources/"

set_dir=build/Fanim.iconset
mkdir -p "$set_dir"
swift Tools/icon.swift build/icon.png
swift Tools/icon.swift "$app/Contents/Resources/Round.png" round
mkdir -p "$app/Contents/Resources/en.lproj" "$app/Contents/Resources/tr.lproj"
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon.png --out "$set_dir/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon.png --out "$set_dir/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$set_dir" -o "$app/Contents/Resources/Fanim.icns"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.fanim</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>tr</string></array>
  <key>CFBundleName</key><string>Lifinly Fan Control</string>
  <key>CFBundleIconFile</key><string>Fanim</string>
  <key>CFBundleExecutable</key><string>Fanim</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
P
sign "$app"
