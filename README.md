<p align="center"><img src="icon.png" width="160" alt="PhoneShare icon"></p>

# PhoneShare

A tiny macOS menu-bar app that shares your **Mac's internet connection (e.g. Wi-Fi) with an Android phone over a USB cable** — reverse tethering, no root needed.

macOS Internet Sharing can't do this: Android's USB tethering only works the other way (phone → computer), and the Mac can't share Wi-Fi out over Wi-Fi. PhoneShare wraps [gnirehtet](https://github.com/Genymobile/gnirehtet), which tunnels the phone's traffic through `adb` and a local VPN to the Mac.

## Features

- Menu-bar icon showing whether sharing is on and whether the phone is plugged in
- One-click **Start / Stop Sharing**
- Optionally starts sharing as soon as the app opens
- Keeps the Mac from sleeping while a phone is connected and sharing (sleep would turn Wi-Fi off); the screen can still turn off
- Reconnects automatically when you unplug and replug the phone
- Turns the phone's VPN off when you stop or quit, so the phone goes back to its own connection

## Requirements

- macOS 13 or later on Apple silicon (Homebrew in `/opt/homebrew`)
- Xcode or the Xcode Command Line Tools (for `swiftc`)
- An Android phone with **USB debugging** enabled
- gnirehtet and adb:

```bash
brew install gnirehtet
brew install --cask android-platform-tools
```

## Build & install

```bash
git clone https://github.com/Haranvs/PhoneShare.git
cd PhoneShare
./build.sh
open ~/Applications/PhoneShare.app
```

`build.sh` compiles `main.swift` and installs the app to `~/Applications/PhoneShare.app`.

## Phone setup (first time)

1. Settings → About phone → tap **Build number** 7 times to unlock Developer options.
2. Settings → Developer options → turn on **USB debugging** (on Xiaomi phones also **Install via USB** and **USB debugging (Security settings)**).
3. Plug the phone in and tap **Allow** on the "Allow USB debugging?" prompt.
4. Open PhoneShare. The first time, gnirehtet installs its client app on the phone and asks to set up a VPN connection — tap **OK**.

A key icon in the phone's status bar means it's using the Mac's internet.

## Limitations (from gnirehtet)

- IPv4 TCP and UDP only — `ping` (ICMP) and IPv6 don't work on the phone.
- Uses the phone's VPN slot, so another VPN can't run at the same time.

## Files

| File | Purpose |
| --- | --- |
| `main.swift` | The menu-bar app |
| `Info.plist` | App bundle metadata (menu-bar only, no Dock icon) |
| `build.sh` | Build and install script |
| `icon.swift` | Draws the app icon (`swift icon.swift icon.png`) |
| `icon.png`, `AppIcon.icns` | The app icon |

## Credits

Reverse tethering is done by [gnirehtet](https://github.com/Genymobile/gnirehtet) by Genymobile (Apache 2.0), which PhoneShare runs but does not bundle.

## License

MIT — see [LICENSE](LICENSE).
