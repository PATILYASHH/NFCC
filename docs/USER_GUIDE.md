# ORBTR — User guide

## Installing

### Phone (Android)
Grab the APK from [Releases](https://github.com/PATILYASHH/nfcc/releases/latest) and install. Allow:
- NFC
- Location (coarse — needed to read the Wi-Fi name for "only if" actions)
- Bluetooth (scan + connect)
- Notifications

### PC companion
- Windows: run `NFCC-Companion.exe`. It lives in the system tray.
- macOS: open `NFCC-Companion.dmg`, drag to Applications.
- Linux: extract `NFCC-Companion.tar.gz` and run `./nfcc-companion`.

## Pairing phone ↔ PC

1. Launch the PC companion. Right-click its tray icon → **Open Dashboard…** (or type `NFCC-PC` in any terminal).
2. On phone: **Settings → Pair PC → Scan QR** using the QR on the dashboard.
3. Or: on the same Wi-Fi, **Settings → Pair PC → Auto-discover**.

Pairing stores a token locally; no cloud account.

Since v1.2.0 the phone **auto-reconnects to the last paired PC** every time the app launches. Pair once, then just use the app — the tray icon goes green within a couple of seconds of opening NFCC. If the PC moves to a new IP (DHCP renewal, different Wi-Fi), the phone's background rediscovery picks it up automatically.

On the PC side, run `NFCC-PC health` any time to verify the service is actually alive:

```
[OK  ] service    answering on :8877 — 1 device(s) connected
[OK  ] websocket  listening on :9876
[OK  ] autostart  registered in HKCU\…\Run
```

## Smart NFC tab

The home screen shows today's taps at a glance, then the entry points.

### CONECTR logs (XPENC and FITNS)
Tags that log into ExoSynk's offline apps through [CONECTR](https://github.com/PATILYASHH/CONECTR):
- **Money in XPENC** — an expense or income: amount, account, category, payee, note.
- **Food in FITNS** — name, calories, protein / carbs / fat, serving, meal (or by the time of the tap).
- **Water in FITNS** — ml per tap.

Any mix of the three, so a "Chai" tag can log ₹15 *and* 100 kcal. Start from a template (Chai, Coffee, Water, Bottle, Lunch thali, Protein shake, Banana, Bus ticket, Fuel), adjust, **Save**, then **Write tag**: one tap writes and pairs it.

Each tap sends one suggestion per part to CONECTR; XPENC or FITNS adds it when you tap **Accept** there (or on CONECTR's notification). The **double-tap guard** (default 30 s) makes a tag brushed twice log once. **Send now** fires a log without a tag, to test the setup.

Needs: CONECTR with ORBTR support, signed in; *Share with AI apps* on in XPENC (and *Suggest entries*) and/or FITNS. The status card at the top of the screen says what's missing.

### NFC toolkit
Everything an NFC tool app does:
- **Read a tag** — UID, chip (NTAG213/215/216, MIFARE, Type 4/5…), NFC Forum type, memory used, whether it's writable or lockable, and every record decoded: links, text, phone, email, location, Wi-Fi network name, app records and ORBTR's own handles. Long-press a value to copy it.
- **Copy a tag** — read one tag, then hold a blank one to write the same records. ORBTR refuses to write back onto the tag it just read.
- **Saved tags** — save what you read, or build a tag record by record (link, text, phone, email, location, open app), reorder, check the size against the chip, and write it to as many tags as you like.
- **Erase** — wipes a tag's contents.
- **Lock** — makes a tag read-only **for good**. Nothing can write, erase or unlock it after that, so ORBTR asks first.

### My tags
Every tag you tap is listed under **My tags**. Open one to choose what it does, in any mix:
- **Tell PLANR** — PLANR runs the routine you set for this tag. In PLANR, add a routine that starts *When you tap an NFC tag*, tap **Allow**, and pick the tag. A PLANR routine can also run a step on your paired computer (*On your computer*: open a link or an app, play or pause, mute, lock, sleep, screenshot); ORBTR sends it over its encrypted link. Routines, schedules, timers and conditions all live in PLANR now.
- **Run an action** — one action on this phone or your paired PC, like Do Not Disturb, launching VS Code, pasting your phone clipboard on the PC, or **Smart Switch** (open the page you're on, on the PC).
- **Log to XPENC or FITNS** — through CONECTR, as above.

**Test it without the tag** runs all three as a real tap would. Reading a tag in the NFC toolkit also offers **What this tag does**, which adds it to My tags.

Tags set up as tag actions in 1.7 keep working and run their first action. Their other actions and any "only if" are no longer used; put them in a PLANR routine instead.

## NFC Writer tab

Write common payloads to a tag:
- URL, plain text, phone, SMS, email
- Wi-Fi (SSID + password + auth type)
- Location (coordinates — pick on map or enter manually)
- Launch App (pick from installed apps)
- UPI payment (PhonePe / GPay / Paytm / BHIM / Amazon Pay)
- Business card (coming soon)

Writing from within the app stores an NDEF handle:
- `NFCC:<id>` — a tag's action (written by 1.7 and earlier)
- `NFCC_L:<id>` — CONECTR log

A fresh install that imports the same action or log by id will auto-pair the physical tag on its first tap. Tags written by older versions as `NFCC_T:` (tracker) or `NFCC_D:` (TODO) are ignored now; the toolkit shows them as retired.

## Launch PC App (action editor)

Picking **Launch app** in the PC action picker opens a rich picker sheet:
- **Presets** — VS Code, Cursor, Sublime, Notepad, Chrome / Edge / Firefox, Windows Terminal / PowerShell / cmd, File Explorer, Calculator, Paint, Settings, Discord, Telegram, WhatsApp, Spotify, Word, Excel, Outlook, Teams, Tally.
- **Target (optional)** — for apps that accept one (IDEs, browsers, file manager, Office), a second field lets you paste a folder path, file path, or URL. That's passed as argv[1], so `VS Code` + `C:\code\myrepo` is the exact equivalent of running `code C:\code\myrepo` on the PC.
- **Custom** — if your app isn't in the presets, drop in an alias (e.g. `obsidian`) or a full `.exe` path and optionally a target.

On the PC side this calls the companion's `launch_app` action, which resolves the alias through `APP_ALIASES` (extend in [nfcc_pc/actions/apps.py](../nfcc_pc/actions/apps.py)) and runs the app with the target as its first argument.

## Paste phone clipboard on PC

Copy something on the phone, click into any text box on the PC, tap the tag — the text is pasted at the PC cursor (and left on the PC clipboard).

Setup: open a tag in **My tags** (stick it near your keyboard), tap **Run an action** and pick the PC action **Keyboard & Editing → Paste phone clipboard**.

- Android 10+ only lets the focused app read the clipboard, so for these tags ORBTR's invisible tap handler waits for focus (~100–200 ms) before reading. Android 12+ shows an "ORBTR pasted from your clipboard" toast — that's expected. Other tags never touch the clipboard.
- Text only, up to 100,000 characters. The clip is held in memory for the tap and never saved on the phone; the PC log records only its length.
- Long buzz = nothing on the phone clipboard, or PC not connected.

## Troubleshooting

**Tag not reading**
- On Android 10+, keep the screen on and NFC enabled during tap.
- Some phone cases (metal/magnetic) block NFC.

**PC not responding**
- Phone and PC must be on the **same** Wi-Fi network.
- Check the PC tray icon is green (connected).
- Firewall: allow TCP 9876 inbound on the PC.

**Streak reset**
- Streak holds if you complete today OR if yesterday was done. Skip a day = reset.

**Web preview looks empty**
- Clear browser IndexedDB for the site (DevTools → Application → IndexedDB → delete). Schema migrations require a fresh store when upgrading across versions.
