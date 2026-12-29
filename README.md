<p align="center">
  <img src="docs/icon.png" width="128" alt="Nearlock icon">
</p>

<h1 align="center">Nearlock</h1>

<p align="center">
  Your Mac locks when you walk away and unlocks when you come back.<br>
  Your iPhone, Apple Watch or Bluetooth tag is the key. No app needed on it.
</p>

<p align="center">
  <img src="docs/home.png" width="760" alt="Home screen showing that you are nearby, with a live distance graph">
</p>

## Install

```sh
brew install --cask aakarsh-goyal/tap/nearlock
```

Or download the zip from [Releases](https://github.com/aakarsh-goyal/nearlock/releases/latest) and drag **Nearlock** to Applications.

**Needs:** a Mac with Apple silicon and macOS 26 (Tahoe) or newer.

### First launch

Nearlock is not notarised by Apple (that needs a paid developer account), so macOS blocks it the first time:

1. Open Nearlock once and close the warning.
2. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

If Homebrew asks you to trust the tap first, run `brew trust aakarsh-goyal/tap` and install again.

## Set up in four steps

The **Setup & Help** page walks you through them:

1. **Allow Bluetooth**, to sense how close your device is.
2. **Choose your device.**
3. **Save your Mac password**, only used to unlock for you.
4. **Allow Accessibility** (newer macOS calls it *System & App Protection Override*), so Nearlock can type at the lock screen.

Turn on **Practice mode** under Behaviour to try it without your Mac really locking.

## Tour

### In the menu bar

<p align="center"><img src="docs/menu.png" width="360" alt="Menu bar panel with status, Lock Now and Pause"></p>

### Pick your device

<img src="docs/device.png" alt="List of nearby devices">

### Set the distance

Walk to two spots and Nearlock picks the distances for you, or move the sliders yourself.

<img src="docs/distance.png" alt="Distance and timing settings">

### Decide what happens

<img src="docs/behaviour.png" alt="Behaviour settings">

### See what happened

<img src="docs/activity.png" alt="Activity history">

### Setup and help

<img src="docs/setup.png" alt="Setup checklist and common questions">

*Screenshots use sample data.*

## Features

- Locks when you walk away, unlocks when you return
- Menu bar panel plus a full window, built with SwiftUI and Liquid Glass
- Pauses music and video when you leave, and resumes after
- Stays unlocked while your microphone is in use (optional)
- Pause for 15 minutes, 1 hour or 4 hours
- Screen saver or screen off instead of a plain lock
- Open at login, notifications, activity history

## Security and privacy

- Unlocking by distance is **less safe than typing a password**. Anyone at your Mac while your device is close can use it.
- Your password is checked, stored in your Mac's Keychain and never sent anywhere.
- Nearlock makes no network connections.
- It tries to unlock only once per lock.
- Locking uses a private macOS function, so a future macOS update could break it.

## Build it yourself

```sh
./build.sh                  # runs the tests, builds build/Nearlock.app
./Screenshots/capture.sh    # regenerates the screenshots with sample data
```

Xcode command line tools for macOS 26 or newer are required. Locally built apps are ad-hoc signed, so macOS asks for Accessibility again after each rebuild.

### Power users

An executable at `~/Library/Application Scripts/local.nearlock/event` is run with `away`, `lost` or `unlocked`.

## Credits

Built on the ideas and Bluetooth approach of [BLEUnlock](https://github.com/ts1/BLEUnlock) by Takeshi Sone. Released under the [MIT License](LICENSE).
