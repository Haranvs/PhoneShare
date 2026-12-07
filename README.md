<p align="center"><img src="icon.png" width="160" alt="PhoneShare icon"></p>

# PhoneShare

A tiny macOS menu-bar app that shares your **Mac's internet connection (e.g. Wi-Fi) with an Android phone over a USB cable** — reverse tethering, no root needed.

macOS Internet Sharing can't do this: Android's USB tethering only works the other way (phone → computer), and the Mac can't share Wi-Fi out over Wi-Fi. PhoneShare wraps [gnirehtet](https://github.com/Genymobile/gnirehtet), which tunnels the phone's traffic through `adb` and a local VPN to the Mac.

## Features

- Menu-bar icon showing whether sharing is on and whether the phone is plugged in
- One-click **Start / Stop Sharing**
- **Password / Touch ID check** before a phone gets internet, and a list of trusted phones (see [Security](#security))
- Optionally starts sharing as soon as the app opens
- Keeps the Mac from sleeping while a phone is connected and sharing (sleep would turn Wi-Fi off); the screen can still turn off
- Reconnects automatically when you unplug and replug the phone
- Turns the phone's VPN off when you stop or quit, so the phone goes back to its own connection

## Download & install

1. Install the two tools PhoneShare uses (needs [Homebrew](https://brew.sh)):

   ```bash
   brew install gnirehtet
   brew install --cask android-platform-tools
   ```

2. Download **PhoneShare-1.0.dmg** from the [latest release](https://github.com/Haranvs/PhoneShare/releases/latest), open it, and drag **PhoneShare** into **Applications**.
3. Open PhoneShare. Because the app isn't notarized by Apple (that needs a paid Apple Developer account), macOS will block it the first time:
   - Click **Done** on the warning.
   - Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the PhoneShare message, then confirm with your password.
   - You only need to do this once.

Works on macOS 13 or later, on Apple silicon and Intel Macs. If you'd rather not trust a downloaded app, build it yourself from source (below) — it's only a few hundred lines of Swift.

## Build from source

### Requirements

- macOS 13 or later (Apple silicon or Intel)
- Xcode or the Xcode Command Line Tools (for `swiftc`)
- An Android phone with **USB debugging** enabled
- gnirehtet and adb:

```bash
brew install gnirehtet
brew install --cask android-platform-tools
```

### Build & install

```bash
git clone https://github.com/Haranvs/PhoneShare.git
cd PhoneShare
./build.sh
open ~/Applications/PhoneShare.app
```

`build.sh` compiles `main.swift` (universal: Apple silicon + Intel) and installs the app to `~/Applications/PhoneShare.app`. `./make-dmg.sh` builds the same app into `dist/PhoneShare-<version>.dmg`.

## Phone setup (first time)

1. Settings → About phone → tap **Build number** 7 times to unlock Developer options.
2. Settings → Developer options → turn on **USB debugging** (on Xiaomi phones also **Install via USB** and **USB debugging (Security settings)**).
3. Plug the phone in and tap **Allow** on the "Allow USB debugging?" prompt.
4. Open PhoneShare. Confirm the new phone and enter your Mac password or use Touch ID. The first time, gnirehtet installs its client app on the phone and asks to set up a VPN connection — tap **OK**.

A key icon in the phone's status bar means it's using the Mac's internet.

## Security

PhoneShare is meant for sharing your Mac's internet with **your own phone**. It tries hard to make sure no one else can use it:

**What PhoneShare does**

- **Approval for every phone.** A phone PhoneShare has never seen gets a warning asking whether to allow it, followed by your Mac password or Touch ID. Allowed phones are remembered as *trusted*.
- **Password every time (on by default).** Each time a trusted phone is plugged in, PhoneShare asks for your Mac password or Touch ID again before sharing. Turning this off also needs your password.
- **No sharing before approval.** Until a phone is approved, PhoneShare removes its tunnel to the relay, so a VPN left running on the phone from an earlier session can't get through.
- **Forget phones** any time from the **Security** menu; stopping sharing or quitting turns the VPN off on the phone.
- **Local only.** The gnirehtet relay listens on `127.0.0.1` only, so other devices on your network can't use your Mac as a proxy. PhoneShare has no networking code of its own and collects nothing.
- **Mac stays awake while sharing**, but only while an approved phone is plugged in.

**What you should do**

- **USB debugging is the real risk.** Any computer you approve over USB debugging gets deep access to your phone (installing apps, reading data). Turn USB debugging **off** when you're not sharing, and never tap *Allow USB debugging* on a computer or charger you don't own — so-called [choicejacking](https://www.kaspersky.com/blog/choicejacking-attack/53497/) attacks use malicious chargers to abuse it.
- In Developer options, use **Revoke USB debugging authorisations** to forget old computers, and leave **Disable adb authorisation timeout** off so approvals expire after 7 days of disuse.
- On Xiaomi phones, **USB debugging (Security settings)** lets the computer tap and type on the phone. PhoneShare doesn't need it after the first setup — turn it off.
- On your Mac, keep **System Settings → Privacy & Security → Allow accessories to connect** set to **Ask for new accessories** (Apple-silicon laptops) so unknown USB devices need your approval.
- On Android 16+ phones that support it, Google's [Advanced Protection](https://support.google.com/android/answer/16778864) blocks new USB data connections while the phone is locked — unlock the phone before plugging in.

**Things to know**

- The phone's DNS goes to Google (`8.8.8.8`), gnirehtet's default.
- Inside the tunnel, the phone can reach services on your Mac via `10.0.2.2` (gnirehtet maps it to the Mac's `localhost`). Don't run sensitive local servers while sharing with a phone you don't fully trust.
- The USB link itself isn't encrypted (it's a cable between your own devices); websites and apps still use their normal HTTPS encryption.
- This software comes with no warranty (see [LICENSE](LICENSE)).

## Limitations (from gnirehtet)

- IPv4 TCP and UDP only — `ping` (ICMP) and IPv6 don't work on the phone.
- Uses the phone's VPN slot, so another VPN can't run at the same time.

## Files

| File | Purpose |
| --- | --- |
| `main.swift` | The menu-bar app |
| `Info.plist` | App bundle metadata (menu-bar only, no Dock icon) |
| `build.sh` | Build and install script |
| `make-dmg.sh` | Builds the `.dmg` installer |
| `icon.swift` | Draws the app icon (`swift icon.swift icon.png`) |
| `icon.png`, `AppIcon.icns` | The app icon |

## Credits

Reverse tethering is done by [gnirehtet](https://github.com/Genymobile/gnirehtet) by Genymobile (Apache 2.0), which PhoneShare runs but does not bundle.

## License

MIT — see [LICENSE](LICENSE).
