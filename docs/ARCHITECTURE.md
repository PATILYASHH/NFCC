# ORBTR — Architecture

```
┌─────────────┐      ┌──────────────────────┐      ┌────────────────────────┐
│  NFC Tag    │─tap─▶│  Phone (Flutter)     │─WS──▶│  PC Companion (Python) │
│  UID only   │      │  nfcc_mobile         │      │  nfcc_pc               │
└─────────────┘      └─────────┬────────────┘      └────────────┬───────────┘
                               │                                │
                               │ local SQLite                   │ Windows API
                               ▼                                │ pycaw / pyautogui
                        ┌────────────┐                          │
                        │  nfcc.db   │                          ▼
                        └────────────┘                  ┌──────────────┐
                                                        │   PC state   │
                                                        └──────────────┘
```

## Why the tag only stores a UID

The tag never holds automation data. The mobile app keeps what each tag does (PLANR link, one action, CONECTR logs) in `nfcc.db` and looks them up by the UID that the NFC chip emits. This means:

- Stickers stay cheap (NTAG213, 180 bytes is plenty).
- Re-assigning a tag doesn't require re-writing it.
- Privacy — a lost tag only reveals its UID.

Exception: tags written by 1.7 and earlier as tag actions, the app also stores `NFCC:<automation_id>` (or `NFCC_L:<id>` for a CONECTR log) in an NDEF record so a fresh install can resolve it.

## Components

### `nfcc_mobile/` (Flutter Android)
- Reads/writes NFC tags (`nfc_manager` package).
- Reads, copies, writes, erases and locks tags (NFC toolkit).
- Evaluates per-action "only if" conditions (Wi-Fi SSID / Bluetooth device).
- Dispatches actions to the phone via Android platform channels.
- Talks to the PC over WebSocket (`web_socket_channel`).
- Persists state in SQLite (`sqflite`).
- Web preview target uses `sqflite_common_ffi_web` (IndexedDB-backed).

### `nfcc_pc/` (Python system tray)
- Discovers itself over UDP (port 9877) so the phone can auto-find it.
- Accepts a WebSocket connection on port 9876 with a pairing token.
- Executes 32 actions: media keys, window management, launch app, screenshot, clipboard, etc.
- Volume control via `pycaw`, keypresses via platform channel.
- Runs as tray icon via `pystray`.

### `nfcc-web/` (Next.js)
- Landing page with OS-specific download buttons.
- Hosts published business cards (Vercel KV).

## Data model (mobile)

| Table              | Purpose                                            |
| ------------------ | -------------------------------------------------- |
| `nfc_tags`         | Discovered UIDs + scan count + nickname            |
| `automations`      | A tag's one action, stored as a one-step automation |
| `condition_branches` | One "always" branch per tag (older routines may hold more; only the first action runs) |
| `action_items`     | Phone and PC actions, with optional "only if"      |
| `tag_scan_logs`    | History of tag taps + outcome                      |
| `paired_pcs`       | Known PC endpoints                                 |
| `conectr_logs`, `conectr_log_tags` | CONECTR logs and their tags        |
| `saved_tags`       | Saved tag contents (records as JSON) to write again |
| `tag_links`        | Which tags tell PLANR when they're tapped          |

The tracker and TODO tables from 1.2–1.6 are still created so old databases open, but nothing reads them since 1.7; PLANR does reminders and to-dos.

See [`nfcc_mobile/lib/services/database_service.dart`](../nfcc_mobile/lib/services/database_service.dart) for the schema.

## Tap dispatch flow

1. Android NFC intent fires, `NfcIntentService` forwards UID + NDEF to `SilentExecutor`.
2. If the tag tells PLANR, an explicit broadcast `com.exosynk.planr.action.TAG_TAPPED` goes to PLANR's package with the UID and name; PLANR runs its routine. PLANR lists linkable tags through `TagsProvider` (`content://com.nfccontrol.nfcc_mobile.tags/tags`, permission `com.nfccontrol.permission.READ_TAGS`).
3. `dispatchConectrLogs(uid)` — each paired CONECTR log is sent to CONECTR, which brings it to XPENC / FITNS to accept.
4. The tag's one action (by `NFCC:<id>` NDEF or `tag_uid`) runs.
5. Haptic: 2x short = success, 1x long = failure.
6. Scan log written.

## Local-only networking

All phone↔PC traffic is LAN. No relay servers. Port 9876 (WebSocket) and 9877 (UDP discovery) are bound to `0.0.0.0`. Pairing token is an opaque UUID generated on first run and never leaves the devices.
