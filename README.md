# KeyLight (`kb-light`)

A tiny native macOS tool to control the MacBook keyboard backlight: a command-line interface, a day/night schedule, and global shortcuts, in a single Objective-C file.

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform: macOS](https://img.shields.io/badge/platform-macOS-lightgrey.svg)
![Language: Objective-C](https://img.shields.io/badge/language-Objective--C-438eff.svg)

## خلاصه (فارسی)

ابزار بومی مک‌بوک برای کنترل نور پس‌زمینهٔ کیبورد. از ساعت ۱۹:۰۰ تا ۰۷:۰۰ نور روی ۵٪ روشن می‌شود و از ۰۷:۰۰ تا ۱۹:۰۰ خاموش است (سنسور خودکار غیرفعال). با `fn + F1` و `fn + F2` نور ۵٪ کم یا زیاد می‌شود و `fn + Shift + F1/F2` آن را خاموش/روشن می‌کند. از ترمینال هم با دستور `kb-light` قابل کنترل است. برای کامپایل و نصب: `make install`.

## Overview

macOS lets the ambient light sensor drive the keyboard backlight, but offers no schedule and no fine control. KeyLight is a small background agent that:

- turns the backlight **on at 5% from 19:00 to 07:00** and **off from 07:00 to 19:00**, with the automatic light sensor disabled,
- adds **global hotkeys** to change brightness in 5% steps or toggle it,
- provides a **`kb-light` command** for scripting and quick changes from the terminal.

## Features

- **Automatic schedule**
  - **19:00 – 06:59**: on at **5%**
  - **07:00 – 18:59**: off (**0%**)
  - Applied when the agent starts, when the Mac wakes from sleep, and at exactly 07:00 and 19:00.
- **Global keyboard shortcuts** (handled by the background agent)
  - `fn + F1`: decrease brightness by 5% (down to 0%)
  - `fn + F2`: increase brightness by 5% (up to 100%)
  - `fn + Shift + F1` or `fn + Shift + F2`: toggle off / back on (restores the last non-zero level, or 5%)
- **Command-line control** of brightness and the ambient light sensor.
- **Runs at login** as a user LaunchAgent and is restarted automatically if it exits.
- One source file, no dependencies beyond the system frameworks.

## How it works

```
launchd (user LaunchAgent, RunAtLoad + KeepAlive)
   └── ~/.local/bin/kb-light daemon
          ├── applies the schedule on start
          ├── 30 s timer  → re-applies at 07:00 and 19:00
          ├── wake notification → re-applies after sleep
          └── Carbon hotkeys F1 / F2 / ⇧F1 / ⇧F2 → step or toggle

kb-light <command>   (one-shot CLI, same binary)

        both talk to KeyboardBrightnessClient
        (CoreBrightness.framework, loaded at runtime)
```

- Brightness is controlled through `KeyboardBrightnessClient` from Apple's **private** `CoreBrightness` framework, loaded with `dlopen` at runtime. All backlit keyboards it reports are updated.
- Every brightness change made by KeyLight also turns the automatic light sensor **off** for that keyboard, so macOS does not override the level you set. Use `kb-light sensor-on` to hand control back to macOS.
- The daemon runs as a background app with no Dock icon or menu bar item (`NSApplicationActivationPolicyProhibited`).

## Requirements

- A Mac with a backlit keyboard (MacBook). If none is found, `kb-light` prints `Error: No keyboard backlight found.` and exits with status 1.
- macOS with the Xcode Command Line Tools installed (`clang`, `make`): `xcode-select --install`.

## Installation

```bash
git clone https://github.com/helloalihaji/KeyLight.git
cd KeyLight
make install
```

`make install`:

1. Compiles `kb-light.m` with `clang -O2 -framework Cocoa -framework Carbon`.
2. Copies the binary to `~/.local/bin/kb-light`.
3. Copies the source to `~/.local/share/kb-light/kb-light.m`.
4. Writes the LaunchAgent to `~/Library/LaunchAgents/com.alirezahaji.kb-light.plist` (replacing `__HOME__` with your home directory).
5. Unloads any previous instance and loads the agent with `launchctl bootstrap`, which starts `kb-light daemon` right away.

To use the `kb-light` command from your shell, make sure `~/.local/bin` is on your `PATH`, for example in `~/.zshrc`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Run `make install` again after any change to the source to rebuild and restart the agent.

### Uninstall

```bash
make uninstall
```

This unloads the agent and removes the LaunchAgent plist and `~/.local/bin/kb-light`. The `~/.local/share/kb-light/` folder (source copy and logs) is left in place; delete it manually if you want.

### Other Make targets

| Target | What it does |
| --- | --- |
| `make` | Build `./kb-light` only |
| `make install` | Build, install and (re)start the LaunchAgent |
| `make uninstall` | Stop the agent and remove the installed files |
| `make clean` | Delete the local `./kb-light` binary |

## Usage

```bash
kb-light status      # show current brightness and light-sensor state (default)
kb-light on          # set to 5%
kb-light off         # turn off (0%)
kb-light toggle      # off if lit, otherwise 5%
kb-light up          # +5%
kb-light down        # -5%
kb-light 25          # set to an exact percentage (here 25%)
kb-light auto        # apply the schedule for the current time
kb-light sensor-on   # enable the macOS automatic light sensor
kb-light sensor-off  # disable the macOS automatic light sensor
kb-light daemon      # run the background agent (used by launchd)
```

Every command except `daemon` prints the resulting state, one line per backlit keyboard:

```
Keyboard <id> -> Brightness: 25% | Auto-sensor: OFF
```

### Notes on numeric values

- Values greater than 1 are treated as percentages: `kb-light 40` → 40%.
- `kb-light 1` is treated as 1%.
- Values between 0 and 1 are treated as a fraction: `kb-light 0.5` → 50%.
- Results are clamped to 0–100%.

## Configuration

The schedule (19:00 / 07:00), the night level (5%) and the step size (5%) are constants in `kb-light.m` (`applySchedule`, `hotKeyHandler` and `main`). Edit them and run `make install` to apply.

## Files

```
KeyLight/
├── kb-light.m                       # the whole tool: CLI, daemon, hotkeys, schedule
├── com.alirezahaji.kb-light.plist   # LaunchAgent template (__HOME__ is filled in by make)
└── Makefile                         # build / install / uninstall / clean
```

Installed locations:

| Path | Purpose |
| --- | --- |
| `~/.local/bin/kb-light` | Binary |
| `~/Library/LaunchAgents/com.alirezahaji.kb-light.plist` | LaunchAgent |
| `~/.local/share/kb-light/kb-light.log` | Agent stdout |
| `~/.local/share/kb-light/kb-light.err` | Agent stderr |
| `~/.local/share/kb-light/kb-light.m` | Copy of the installed source |

## Troubleshooting

- **The shortcuts react to plain F1 / F2.** The agent registers the F1 and F2 key codes. With the default macOS setting, F1/F2 act as brightness keys and you need `fn` to send F1/F2, so the shortcut is `fn + F1`. If you enabled *Use F1, F2, etc. keys as standard function keys* in System Settings → Keyboard, the shortcut becomes plain `F1` / `F2`, and other apps that use F1/F2 will no longer receive those keys while the agent runs.
- **Check that the agent is running:** `launchctl print gui/$(id -u)/com.alirezahaji.kb-light`
- **Brightness keeps changing on its own:** the macOS light sensor may have been re-enabled. Run `kb-light sensor-off` or any brightness command.
- **It stopped working after a macOS update:** KeyLight relies on a private Apple framework (`CoreBrightness`), which Apple can change without notice.

## License

MIT — see [LICENSE](LICENSE).
