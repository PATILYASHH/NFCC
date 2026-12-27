# Android permissions rationale

Every permission in `nfcc_mobile/android/app/src/main/AndroidManifest.xml` is listed here with **why** the app requests it. F-Droid reviewers, users, and auditors — please read this to confirm ORBTR does not quietly collect or exfiltrate anything.

## NFC

| Permission | Why |
| --- | --- |
| `NFC` | Read and write NFC tags — the entire purpose of the app. |
| *feature* `android.hardware.nfc` (required) | App is unusable on devices without NFC. |

## Network (LAN only)

| Permission | Why |
| --- | --- |
| `INTERNET` | Open a WebSocket to the user's own paired PC on the same Wi-Fi. The app does **not** contact any third-party server except OpenStreetMap tiles when the user actively opens the location map picker. |
| `ACCESS_WIFI_STATE` | Read current Wi-Fi SSID to evaluate the "connected to Wi-Fi X" condition in automations. |
| `CHANGE_WIFI_STATE` | Phone action: toggle Wi-Fi on/off. |
| `ACCESS_NETWORK_STATE` | Detect loss of LAN connectivity to the PC companion. |
| `CHANGE_NETWORK_STATE` | Phone action: toggle mobile data. |

## Location

| Permission | Why |
| --- | --- |
| `ACCESS_COARSE_LOCATION` | **Android 10+ requirement**: reading the current Wi-Fi SSID now requires location permission. Used only to evaluate Wi-Fi-based automation conditions. |
| `ACCESS_FINE_LOCATION` | Same rationale, needed on some OEM ROMs. |

The app never queries GPS coordinates, never stores location data, and never sends location off-device.

## Bluetooth

| Permission | Why |
| --- | --- |
| `BLUETOOTH` | Legacy Bluetooth permission for Android ≤ 11. |
| `BLUETOOTH_ADMIN` | Phone action: toggle Bluetooth. |
| `BLUETOOTH_CONNECT` | Android 12+ — detect paired Bluetooth devices for automation conditions. |
| `BLUETOOTH_SCAN` | Android 12+ — enumerate paired devices for the condition picker. |

## System actions

| Permission | Why |
| --- | --- |
| `MODIFY_AUDIO_SETTINGS` | Phone action: change ringer mode / volume. |
| `ACCESS_NOTIFICATION_POLICY` | Phone action: toggle Do Not Disturb. |
| `WRITE_SETTINGS` | Phone action: change screen brightness. User is prompted by the system to grant this in Settings — the app cannot set it silently. |
| `VIBRATE` | Haptic feedback on every tag tap (success = 2 short, failure = 1 long). |
| `CAMERA` | Scan pairing QR code for the optional PC companion. |
| *feature* `android.hardware.camera.flash` (optional) | Phone action: toggle flashlight. |
| `QUERY_ALL_PACKAGES` | "Launch App" tag action — show the user a picker of their installed apps so they can pick one to launch on tap. The app only reads app labels + package names; it never uploads the list anywhere. |

## Smart Switch (phone → PC handoff, off until the user turns it on)

| Permission | Why |
| --- | --- |
| `PACKAGE_USAGE_STATS` | Find which app is in the foreground at the moment of the tap, so Smart Switch hands that app's page to the PC. Granted by the user in Settings → Usage access; read on the tap only, never stored or sent anywhere but the user's own paired PC. |
| `MEDIA_CONTENT_CONTROL` | Read the playing position of the foreground app's media session (a video's timestamp), so the PC opens it at the same point. |
| `FOREGROUND_SERVICE` | Keep the Smart Switch capture alive for the moment of the handoff. |
| `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | The foreground-service type Android 14+ requires for the media-session read above. |
| `FOREGROUND_SERVICE_CONNECTED_DEVICE` | "Stay connected in the background": a quiet, always-visible notification while ORBTR keeps its encrypted link to your paired computers with the app closed. On by default once a computer is paired; off in Devices. |
| `CHANGE_WIFI_MULTICAST_STATE` | Many phones drop Wi-Fi broadcasts unless an app asks for them; ORBTR finds computers on your network by broadcast (UDP 1816). Held only while ORBTR is linked or looking. |
| `RECEIVE_BOOT_COMPLETED` | Starts the background link again after the phone restarts or ORBTR updates, if it was on. Nothing else runs at boot. |

## Calls and notifications on your computer (off until the user turns them on)

No new permission. These use **notification access** (the `BIND_NOTIFICATION_LISTENER_SERVICE` service Smart Switch already declares), which the user grants in Android's settings. With it on, ORBTR sends a paired computer only:

- a ringing call (who is calling, and the call screen's Answer and Decline buttons), when "Show calls on my computer" is on;
- notifications from the apps the user picks, when "Show notifications on my computer" is on.

Nothing is stored or sent anywhere else. Answer and Decline press the notification's own buttons, so ORBTR doesn't ask for `READ_PHONE_STATE`, `READ_CALL_LOG` or `ANSWER_PHONE_CALLS`. Mute uses `MODIFY_AUDIO_SETTINGS` (already declared) to turn the ringer down until the call ends.

## Shared clipboard (off until the user turns it on)

No new permission. Android lets an app read the clipboard only while it's on screen, so the phone sends what you copied only when you tap: the "Send clipboard" quick settings tile (a `BIND_QUICK_SETTINGS_TILE` service, which only the system can bind), the button on ORBTR's "connected" notification, the button in Devices, or Share → ORBTR. Text copied on a paired computer is written to the phone's clipboard when it arrives. Nothing is stored or sent anywhere but your paired devices.

## CONECTR logs (no permission)

Tags that log into XPENC and FITNS talk to the CONECTR app on the same phone through its content provider (`com.yash.xpenc.conectr.nfcc`). ORBTR makes no network request for this; CONECTR does the syncing. The `<queries>` entries for `com.yash.xpenc.conectr`, `com.yash.xpenc` and `com.trakvrs.fitns` only let ORBTR see whether those apps are installed and open them.

## Tags shared with PLANR

ORBTR declares one permission of its own, `com.nfccontrol.permission.READ_TAGS` (a runtime permission, protection level *dangerous*). An app holding it, in practice PLANR after you allow it, can read the names and UIDs of the tags you switched to **Tell PLANR**, through `TagsProvider` (`content://com.nfccontrol.nfcc_mobile.tags/tags`). Nothing else is shared, and nothing can be written. When such a tag is tapped, ORBTR sends an explicit broadcast to PLANR's package only (`com.exosynk.planr`), with the tag's UID and name. The `<queries>` entry for `com.exosynk.planr` only lets ORBTR see whether PLANR is installed.

## Steps PLANR runs on your computer

ORBTR declares a second permission of its own, `com.nfccontrol.permission.RUN_ON_DEVICE` (runtime, *dangerous*). An app holding it, in practice PLANR after you allow it, may start `DeviceActionActivity` to ask ORBTR to run one action on the computer paired with this phone, like a routine step "On your computer: lock the screen". Only eight actions are accepted (open a link, open an app, play or pause, next track, mute, lock, sleep, screenshot), a link must start with `http://` or `https://`, and the action goes over ORBTR's own encrypted link to a computer you paired. Nothing comes back to the asking app.

# Anti-features declaration

Answers to the categories in https://f-droid.org/en/docs/Anti-Features/.

| Anti-feature | Applies? | Notes |
| --- | --- | --- |
| **Ads** | ❌ No | No advertising SDK, no in-app ads. |
| **Tracking** | ❌ No | No analytics, no crash reporter, no telemetry. |
| **NonFreeNet** | ❌ No | The only networking is (1) optional LAN WebSocket to the user's own PC companion, and (2) OpenStreetMap tiles (free/libre) when the user opens the map picker. |
| **NonFreeAdd** | ❌ No | No optional non-free add-on features. |
| **NonFreeDep** | ❌ No | No dependency on any proprietary library. See [DEPENDENCIES.md](DEPENDENCIES.md). |
| **NonFreeAssets** | ❌ No | All icons are Material Icons (Apache-2.0) or Cupertino Icons (MIT). No proprietary art. |
| **UpstreamNonFree** | ❌ No | Entire source tree is MIT. |
| **DisabledAlgorithm** | ❌ No | No crypto-downgrade. |
| **KnownVuln** | ❌ No | All dependencies on current maintained versions. |
| **NSFW** | ❌ No | |

If any of these change in a future release, update this file in the same commit and add the correct `AntiFeatures:` key to `.fdroid/com.nfccontrol.nfcc_mobile.yml` *before* submitting the release to F-Droid.
