<p align="center"><img src="docs/icon.png" width="128" alt="Lifinly Fan Control icon"></p>

<h1 align="center">Lifinly Fan Control</h1>

<p align="center">Take control of your Mac's fans from the menu bar.<br>Native SwiftUI, built for Apple Silicon.</p>

<p align="center">
  <a href="../../releases/latest/download/Fan-Control.zip"><b>Download</b></a> ·
  <a href="#for-developers-build-from-source">For developers</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-black" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-only-blue" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license">
</p>

<p align="center"><img src="docs/status.png" width="800" alt="Status page"></p>

## Features

- **Presets**: Apple default, Balanced, Cool, Full power and Cool hands, or draw your own fan curves
- **Menu bar**: live temperature, load and fan power, fully configurable
- **Sensors**: a map of your Mac showing where the heat is
- **History**: temperature and fan charts, plus the apps using the most CPU and GPU
- **Themes**: the 14 themes shared with Lifinly Calendar
- **Languages**: English and Turkish
- **Updates**: automatic in the background (optional), or check by hand in Settings

## Menu bar

Two live bars and two lines of text, right in the menu bar. You choose what each one shows.

<p align="center"><img src="docs/menubar.png" width="240" alt="Menu bar icon"></p>

Click it for the compact panel:

<p align="center"><img src="docs/panel.png" width="360" alt="Menu bar panel"></p>

## Sensors and presets

| Sensors | Presets |
| --- | --- |
| ![Sensors page](docs/sensors.png) | ![Presets page](docs/presets.png) |

## Settings

<p align="center"><img src="docs/settings.png" width="700" alt="Settings page"></p>

## Install

Just want to use the app? This is all you need. Requires an Apple Silicon Mac with fans, running macOS 15 or later.

1. [Download Fan-Control.zip](../../releases/latest/download/Fan-Control.zip) and unzip it.
2. Move `Lifinly Fan Control.app` to your Applications folder.
3. Open the app. It is signed with a Developer ID and notarized by Apple.

## Why does it ask for an admin password?

Changing fan speed requires root access. The app installs a small helper ([Sources/Helper.swift](Sources/Helper.swift)) that only sets fan speed, and hands the fans back to macOS if the app stops responding for 10 seconds.

## Uninstall

1. In the app, open **Settings**, find **Fan helper** and click the trash icon next to it.
2. Quit the app and move `Lifinly Fan Control.app` from Applications to the Trash.

Already deleted the app? Remove the leftover helper by pasting this into Terminal (any folder):

```bash
sudo sh -c 'launchctl bootout system/local.fanim.helper; rm -f /Library/LaunchDaemons/local.fanim.helper.plist /Library/PrivilegedHelperTools/local.fanim.helper /var/run/fanim.sock'
```

## For developers: build from source

> [!NOTE]
> You do **not** need this to use the app. [Download it](#install) instead. These steps are only for working on the code.

With the Xcode command line tools installed:

```bash
sh build.sh
```

The app is written to `build/Lifinly Fan Control.app`.

## Disclaimer

Manual fan control is at your own risk. The software comes with no warranty.

## License

[MIT](LICENSE)
