<div align="center">

# ORBTR

**An app by [ExoSynk Labs](https://github.com/ExoSynkLabs)**

[![Release](https://img.shields.io/github/v/release/PATILYASHH/ORBTR?label=release&color=white&labelColor=black)](https://github.com/PATILYASHH/ORBTR/releases/latest)
[![Android](https://github.com/PATILYASHH/ORBTR/actions/workflows/android.yml/badge.svg)](https://github.com/PATILYASHH/ORBTR/actions/workflows/android.yml)
[![Desktop](https://github.com/PATILYASHH/ORBTR/actions/workflows/desktop.yml/badge.svg)](https://github.com/PATILYASHH/ORBTR/actions/workflows/desktop.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-white?labelColor=black)](LICENSE)
[![No tracking](https://img.shields.io/badge/tracking-none-white?labelColor=black)](docs/PERMISSIONS.md)
[![Powered by ExoSynk Labs](https://img.shields.io/badge/powered%20by-ExoSynk%20Labs-white?labelColor=black)](https://github.com/ExoSynkLabs)

### Your phone, your computers, one tap.
Pair your devices on your own Wi-Fi, then let an NFC tag or PLANR
run things on any of them. Free, open source, and no cloud.

[**⬇️ Download**](https://github.com/PATILYASHH/ORBTR/releases/latest) · [📖 User guide](docs/USER_GUIDE.md) · [🔐 How pairing works](docs/ORBTR_PROTOCOL.md) · [🐛 Report a bug](../../issues/new)

</div>

> **ORBTR connects your devices.** Pair your phone with your Windows, Mac or
> Linux computer by checking the same six digits on both screens. After that,
> a tap on an NFC sticker, or a routine in PLANR, can open an app, a link or
> what's on your phone on the computer. The link is encrypted and stays on your
> network: no account, no server in between.

ORBTR was called **NFCC** until 1.8. Updating from NFCC installs over it,
with your tags and history kept.

## What it does

- 🔗 **Pair your devices** — phone and computer find each other on the same Wi-Fi, or connect by address. Both screens show a six-digit code; accept when they match. Paired devices reconnect by themselves, and a device that pretends to be one of yours is refused.
- 🖥️ **One desktop app for Windows, macOS and Linux** — runs actions the phone sends: open apps and links, media keys, volume, lock the screen, shortcuts, and **Smart Switch** (open what's on your phone, at the same spot in a YouTube video, on the computer). You can switch actions from phones off with one switch.
- 📋 **Shared clipboard** — copy on your Windows PC, paste on your Mac or phone. From the phone, send with the quick settings tile or Share → ORBTR. Off until you turn it on, on each device.
- 📞 **Calls and notifications on your computer** — when your phone rings, the computer shows who's calling with Answer, Decline and Mute. Pick apps (WhatsApp, Gmail…) to show their notifications too. Both are off until you turn them on.
- 🏷️ **Tags that do things** — a tag can do up to three jobs on one tap:
  - **Tell PLANR**, so the routine you made in [PLANR](https://github.com/PATILYASHH/PLANR) runs
  - **Log to XPENC or FITNS** through CONECTR, like ₹15 and 100 kcal for a chai
  - **Run one action**, on the phone or on a paired computer
- 🧰 **NFC toolkit** — read everything on a tag (chip, memory, lock state, every record), copy a tag, erase it, lock it read-only, and keep saved tags to write again. Writes links, Wi-Fi, contacts, UPI payment links and more.
- 🔒 **Local-first** — everything happens on your devices and your network. No ads, no analytics, no account.

Routines, schedules and reminders live in **PLANR**. ORBTR is for the tap and the connection.

## How the pieces fit

```
   NFC tag ──tap──▶  ORBTR on your phone  ──encrypted link──▶  ORBTR on your computer
                          │        │                              (Windows · macOS · Linux)
              tells PLANR │        │ sends a log
                          ▼        ▼
                       PLANR    CONECTR ──▶ XPENC · FITNS
```

- **PLANR** gets a broadcast when a tag you've linked is tapped, and can read the list of those tags (only after you allow it). PLANR has no internet permission, so ORBTR does the talking to other devices for it.
- **CONECTR** brings a tag's log to XPENC or FITNS as a suggestion. It's added when you tap **Accept** there.

## Download

| Device | File | Where |
| --- | --- | --- |
| 📱 Android | `app-release.apk` | [Latest release](https://github.com/PATILYASHH/ORBTR/releases/latest) |
| 🪟 Windows | `ORBTR-windows.zip` | [Latest release](https://github.com/PATILYASHH/ORBTR/releases/latest) (from the next release) |
| 🍎 macOS | `ORBTR-macos.zip` | [Latest release](https://github.com/PATILYASHH/ORBTR/releases/latest) (from the next release) |
| 🐧 Linux | `ORBTR-linux.tar.gz` | [Latest release](https://github.com/PATILYASHH/ORBTR/releases/latest) (from the next release) |
| 🍏 iOS | `NFCC-Runner.app.zip` | Actions artifacts, unsigned, for developer sideload |

The desktop builds are unsigned for now, so Windows SmartScreen and macOS Gatekeeper ask before the first run. On Linux, actions use `xdg-open`, `xdotool`, `pactl` and `playerctl` where they're installed.

The older Windows companion (`NFCC-Companion.exe`) still works and is still built, but new features go to the ORBTR desktop app.

## Get started

1. Install the APK on your phone and allow NFC.
2. Run ORBTR on your computer, on the same Wi-Fi.
3. On the phone, open **Devices** and tap **Pair** next to your computer. Check that both screens show the same six digits, then accept on the computer.
4. Open **My tags**, tap a tag, and choose what it does: tell PLANR, log to XPENC or FITNS, or run an action.

If the devices don't see each other, use **Connect by address** with the address the desktop app shows, and let ORBTR through your firewall (UDP 1816, TCP 1816–1864).

## Part of the ExoSynk family

ORBTR is made by **[ExoSynk Labs](https://exosynk.com/exosynk-labs)**, together with a family of offline-first apps that work on their own and help each other when you want them to:

| App | What it does | With ORBTR |
|---|---|---|
| **[PLANR](https://github.com/PATILYASHH/PLANR)** | Your day: reminders, alarms, routines, notes | A tag tap starts a PLANR routine |
| **[XPENC](https://github.com/PATILYASHH/XPENC)** | Your money: accounts, budgets, dues | A tag logs an expense or income |
| **[FITNS](https://github.com/PATILYASHH/FITNS)** | Your fitness: food, water, workouts | A tag logs food or a glass of water |
| **[CONECTR](https://github.com/PATILYASHH/CONECTR)** | Goes online so that the others don't have to | Carries a tag's logs to XPENC and FITNS |

Nothing is shared unless you turn it on.

## Repository

```
ORBTR/
├─ nfcc_mobile/          Phone app (Flutter, Android)
├─ orbtr_desktop/        Desktop app (Flutter, Windows · macOS · Linux)
├─ packages/orbtr_link/  Discovery, pairing and the encrypted link (Dart)
├─ nfcc_pc/              Older Python companion
├─ nfcc-web/             Landing page
└─ docs/                 Guides, protocol, permissions
```

### Build from source

```bash
# Phone
cd nfcc_mobile && flutter pub get && flutter build apk --release --no-tree-shake-icons

# Desktop (on the OS you're building for)
cd orbtr_desktop && flutter pub get && flutter build linux --release   # or windows, macos

# Link tests (real pairing over loopback)
cd packages/orbtr_link && dart pub get && dart test
```

## Docs

- [User guide](docs/USER_GUIDE.md) — tags, the toolkit, PLANR, CONECTR logs
- [ORBTR protocol](docs/ORBTR_PROTOCOL.md) — discovery, pairing, packets
- [Architecture](docs/ARCHITECTURE.md) · [NFC data format](docs/NFC_DATA_FORMAT.md)
- [Android permissions](docs/PERMISSIONS.md) · [Dependencies](docs/DEPENDENCIES.md) · [F-Droid](docs/FDROID.md)
- [Contributing](CONTRIBUTING.md)

## Sponsor

ORBTR is free, open source, and has no ads, trackers or paid tier. Sponsoring helps ExoSynk Labs keep it that way.

[![Sponsor](https://img.shields.io/badge/♥%20Sponsor-PATILYASHH-ea4aaa?style=for-the-badge&logo=githubsponsors&logoColor=white&labelColor=black)](https://github.com/sponsors/PATILYASHH)

Can't sponsor? A ⭐, a bug report, or an idea helps just as much.

---

<div align="center">

**[MIT](LICENSE) © 2026 Yash Patil · ExoSynk Labs** — built by Yash Patil · GitHub [@PATILYASHH](https://github.com/PATILYASHH) · LinkedIn [in/patilyasshh](https://www.linkedin.com/in/patilyasshh/)

Powered by **[ExoSynk Labs](https://github.com/ExoSynkLabs)** · [exosynk.com](https://exosynk.com) · [More from us](https://exosynk.com/exosynk-labs)

</div>
