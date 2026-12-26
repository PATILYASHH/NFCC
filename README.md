# NFCC — NFC Control

**by [ExoSynk Labs](https://github.com/ExoSynkLabs)**

> Tap an NFC tag → run automations, log habits, complete to-dos, and log expenses and meals into XPENC and FITNS, on your phone **and** PC.

<p align="left">
  <a href="https://github.com/PATILYASHH/nfcc/actions/workflows/android.yml"><img alt="Android APK" src="https://github.com/PATILYASHH/nfcc/actions/workflows/android.yml/badge.svg"></a>
  <a href="https://github.com/PATILYASHH/nfcc/actions/workflows/pc-windows.yml"><img alt="Windows EXE" src="https://github.com/PATILYASHH/nfcc/actions/workflows/pc-windows.yml/badge.svg"></a>
  <a href="https://github.com/PATILYASHH/nfcc/actions/workflows/ios.yml"><img alt="iOS (unsigned)" src="https://github.com/PATILYASHH/nfcc/actions/workflows/ios.yml/badge.svg"></a>
  <a href="https://github.com/PATILYASHH/nfcc/actions/workflows/web.yml"><img alt="Web Preview" src="https://github.com/PATILYASHH/nfcc/actions/workflows/web.yml/badge.svg"></a>
  <a href="https://github.com/PATILYASHH/nfcc/actions/workflows/fdroid-check.yml"><img alt="F-Droid check" src="https://github.com/PATILYASHH/nfcc/actions/workflows/fdroid-check.yml/badge.svg"></a>
  <img alt="License" src="https://img.shields.io/badge/license-MIT-blue.svg">
  <img alt="No tracking" src="https://img.shields.io/badge/tracking-none-success">
  <img alt="No ads" src="https://img.shields.io/badge/ads-none-success">
  <a href="https://github.com/ExoSynkLabs"><img alt="Powered by ExoSynk Labs" src="https://img.shields.io/badge/powered%20by-ExoSynk%20Labs-white?labelColor=black"></a>
  <a href="https://github.com/sponsors/PATILYASHH"><img alt="Sponsor" src="https://img.shields.io/badge/sponsor-%E2%9D%A4-EC4899?logo=githubsponsors&logoColor=white"></a>
</p>

> NFCC is **100% free and open source (MIT)** — no ads, no tracking, no paid tier, forever.
> If it saves you time, [sponsor the project ❤](https://github.com/sponsors/PATILYASHH) to keep releases, builds, and F-Droid submissions coming.

NFCC turns a cheap NFC sticker into a universal remote, and a pocket NFC toolkit. One tap can launch apps on your PC, toggle phone state, or log a chai in XPENC and FITNS. NFCC also reads, copies, writes and locks tags like a dedicated NFC tool app.

---

## ✨ Features

- **CONECTR logs** *(new in 1.6)* — tap a sticker to log an expense in [XPENC](https://github.com/PATILYASHH/XPENC), and food or water in [FITNS](https://github.com/Parthmagdum/FITNS), through [CONECTR](https://github.com/PATILYASHH/CONECTR). One "Chai" tag can log ₹15 and 100 kcal in a single tap; each entry waits in the app for your Accept. Templates, a double-tap guard, and write-and-pair in one tap.
- **NFC toolkit** *(new in 1.7)* — read everything on a tag (chip, memory, lock state, every record), copy one tag onto another, erase, lock read-only, and keep **saved tags** with several records to write again any time.
- **Tags that tell PLANR** *(new in 1.8)* — switch a tag to "Tell PLANR" and [PLANR](https://github.com/PATILYASHH/PLANR) runs the routine you set for it. Routines, schedules and conditions live in PLANR; NFCC handles the tap.
- **One action per tag** — a tag can also run one action on this phone or your PC, from 28 phone and 32 PC actions, including **Smart Switch** (open what's on your phone on the PC).
- **One tag, many jobs** — the same tap can tell PLANR, send CONECTR logs and run its action.
- **ORBTR desktop** *(new, Windows · macOS · Linux)* — pair your computer with your phone over an encrypted link (check the same six digits on both screens, no cloud), and tags run actions on it: open apps and links, media keys, volume, lock, shortcuts, Smart Switch. See [the protocol](docs/ORBTR_PROTOCOL.md).
- **Schedules, reminders and to-dos** live in [PLANR](https://github.com/PATILYASHH/PLANR) now. NFCC is for the tap.
- **Local-first** — everything runs on your LAN. No cloud account, no subscription.
- **NFC Writer** — write URLs, Wi-Fi credentials, phone numbers, SMS, email, location, UPI payment links and more.

## 🔗 Part of the ExoSynk ecosystem

NFCC is one of [ExoSynk Labs](https://github.com/ExoSynkLabs)' offline-first apps. With **CONECTR logs**, a tag becomes the fastest way to put something into the others:

| App | What a tag logs there |
| --- | --- |
| [XPENC](https://github.com/PATILYASHH/XPENC) — offline money manager | An expense or income, in the account and category you pick |
| [FITNS](https://github.com/Parthmagdum/FITNS) — offline fitness | Food (calories and macros) or a glass of water |

NFCC never writes into those apps. A tap goes to [CONECTR](https://github.com/PATILYASHH/CONECTR) (Android; needs the first CONECTR release after 1.8.0, which adds NFCC support), which brings it to XPENC or FITNS as a suggestion; it's added when you tap **Accept** there or on CONECTR's notification. Offline, CONECTR keeps the tap and sends it when you're back online.

**Set up:** install CONECTR and sign in → in XPENC and/or FITNS turn on *Settings → CONECTR → Share with AI apps* → in NFCC open **CONECTR logs**, pick a template, **Write tag**.

## 📦 Downloads

| Platform        | Artifact                  | Where                                                                 |
| --------------- | ------------------------- | --------------------------------------------------------------------- |
| 📱 Android       | `app-release.apk`         | [Latest release](https://github.com/PATILYASHH/nfcc/releases/latest) |
| 🪟 Windows       | `NFCC-Companion.exe`      | [Latest release](https://github.com/PATILYASHH/nfcc/releases/latest) |
| 🍎 iOS (preview) | `NFCC-Runner.app.zip`     | Actions artifacts · unsigned, for developer sideload                 |
| 🍏 macOS         | *planned*                 | Needs cross-platform audio refactor                                   |
| 🐧 Linux         | *planned*                 | Needs cross-platform audio refactor                                   |
| 🌐 Web preview   | live demo                 | https://nfcc-patilyashh.netlify.app                                   |

Every push to `main` uploads build artifacts to the corresponding Actions run. Creating a GitHub Release attaches the Android APK and Windows EXE automatically.

## 🏗 Repository layout

```
nfcc/
├─ nfcc_mobile/   Flutter Android app (phone, web preview)
├─ nfcc_pc/       Python system-tray companion (Windows/macOS/Linux)
├─ nfcc-web/      Next.js landing page + business-card host
├─ docs/          Architecture, user guide, NFC data format
└─ .github/       CI/CD build pipelines
```

## 🚀 Quick start

### Phone
1. Download the latest APK from [Releases](https://github.com/PATILYASHH/nfcc/releases/latest).
2. Install, allow NFC + Location + Bluetooth permissions.
3. Open **NFC Writer**, pick an action, tap a tag to write.

### PC companion
Windows:
```
NFCC-Companion.exe
```
macOS / Linux:
```
python3 nfcc_pc/main.py
```
Pair with the phone via the QR code in **Settings → Pair PC**.

### Build from source
```bash
# Mobile
cd nfcc_mobile
flutter pub get
flutter build apk --release --no-tree-shake-icons

# PC companion
cd nfcc_pc
pip install -r requirements.txt
python main.py

# Landing page
cd nfcc-web
npm install && npm run dev
```

## 📚 Documentation

- [Architecture overview](docs/ARCHITECTURE.md) — how phone, PC, and tag talk to each other
- [User guide](docs/USER_GUIDE.md) — NFC toolkit, tags, PLANR, CONECTR logs
- [PC companion networking](docs/PC_COMPANION.md) — ports, reconnect, firewall, VPN
- [NFC data format](docs/NFC_DATA_FORMAT.md) — what's written to a tag
- [Android permissions rationale](docs/PERMISSIONS.md) — every permission justified + anti-features declaration
- [Dependency audit (FOSS SBOM)](docs/DEPENDENCIES.md) — every package + license
- [Publishing to F-Droid](docs/FDROID.md) — submission steps for `fdroiddata`
- [Contributing](CONTRIBUTING.md)

## 🤝 Contributing

Pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). Every PR must pass the Android, PC, and Web workflows before merge.

## 📜 License

MIT © [Yash Patil](https://github.com/PATILYASHH) · [ExoSynk Labs](https://github.com/ExoSynkLabs). See [LICENSE](LICENSE).
