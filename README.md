# LidSleep

[简体中文](README.zh-CN.md)

LidSleep is a macOS menu bar utility that controls what happens when you close your MacBook lid. It requires macOS 13 or later.

![LidSleep menu bar panel showing separate prevent-sleep switches for charger and battery power, plus a lock-on-close switch](docs/screenshots/menu-bar.png)

Click the moon icon in the menu bar to open the panel. In the screenshot, the Mac is plugged in and both power modes are set to keep it awake with the lid closed.

## Lid-close options beyond System Settings

The macOS option to prevent automatic sleep applies when your Mac is idle. LidSleep adds two ways to control what happens when you close the lid.

- **Keep working with the lid closed on charger power.** Set different rules for charger and battery power, and LidSleep will switch between them automatically. For example, keep AI workloads, builds, or downloads running while plugged in and let macOS handle lid-close sleep normally on battery.
- **Lock your session while background tasks keep running.** Enable **Prevent lid-close sleep** for the current power source and turn on **Lock on lid close**. Closing the lid locks your session, and you'll need to unlock it when you open the lid again. Computation and downloads can continue while the session is locked.

## How to use

- Open the panel from the moon icon and choose whether to prevent lid-close sleep on charger and battery power. Turning a switch on prevents sleep. The row for your current power source shows the active system state. The other row shows the setting LidSleep will apply when you switch power sources.
- To put your Mac to sleep, turn off **Prevent lid-close sleep** for the current power source, then close the lid or choose **Sleep** from the Apple menu.
- **Lock on lid close** works independently of the sleep switches. Keep LidSleep running to lock your session when you close the lid. With the lock switch off, macOS applies its own lock screen rules.
- Right-click the menu bar icon to quit. macOS retains the last applied sleep setting after you quit. Keep LidSleep running with administrator authorization to switch sleep settings automatically when the power source changes.

LidSleep uses `pmset -a disablesleep 1` to prevent system sleep, including on battery power. Turning the switch off restores normal macOS sleep behavior, including closed-display mode with an external display. Idle sleep timers stay as configured. Keep the Mac ventilated when running workloads with the lid closed.

## Build and run

Install Xcode or the Xcode Command Line Tools, then run these commands from the project directory. LidSleep requests administrator authorization on launch. If you cancel or a change fails, the switch for the current power source shows the actual system state. You can authorize again at the bottom of the panel. macOS may prompt again when authorization expires. LidSleep releases authorization when it quits.

```sh
./build.sh
open build/LidSleep.app
```

## Package a DMG

```sh
python3 -m venv build/dmg-venv
source build/dmg-venv/bin/activate
python3 -m pip install -r Resources/dmg-requirements.txt
./package.sh
```

The script creates `build/LidSleep-<version>-universal.dmg` for Apple silicon and Intel Macs. Open the DMG and drag LidSleep into Applications. The version comes from `CFBundleShortVersionString` in `Info.plist`.

For public distribution, sign the app with a Developer ID Application certificate and submit the DMG to Apple using a configured `notarytool` keychain profile. The script waits for approval and staples the ticket to the DMG.

```sh
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="LidSleep" ./package.sh
```

Without a signing identity, the script creates an ad hoc signed test package. Gatekeeper may block it on other Macs after downloading.
