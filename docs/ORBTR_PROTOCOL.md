# ORBTR link protocol (v1)

How ORBTR devices find each other, prove who they are, pair and talk. The design follows [KDE Connect](https://invent.kde.org/network/kdeconnect-kde) (UDP announce, TLS, six-digit pairing, typed packets) with its own code and ports, so both can run on the same computer. The code is in [`packages/orbtr_link`](../packages/orbtr_link), shared by the phone app and the desktop app.

## Identity

Each device makes, once, a random 16-byte id and an EC P-256 key with a self-signed certificate (10 years). The certificate's SHA-256 fingerprint is what a paired device pins. Reinstalling makes a new key, so the devices have to pair again.

## Discovery (UDP 1816)

Every 30 s, and when the app opens, a device broadcasts one line of JSON to `255.255.255.255:1816`:

```json
{"type":"orbtr.identity","body":{"id":"…","name":"Yash's laptop","type":"desktop","protocol":1,"tcpPort":1816}}
```

When two devices hear each other, the one with the smaller id dials. The other answers the announce with its own identity, unicast, so the dialer hears about it even on phones that don't receive broadcasts. If a network blocks discovery, the phone can dial the address the desktop app shows ("Connect by address").

## Connecting (TCP 1816–1864, TLS)

1. The dialer opens TLS to the listener. The listener's certificate is self-signed, so the dialer accepts it and keeps its fingerprint.
2. The listener sends `orbtr.challenge` with a random nonce.
3. The dialer sends `orbtr.hello` with its identity, its certificate, and an ECDSA (SHA-256) signature over `orbtr-v1|<listener fingerprint>|<nonce>`. The listener checks the signature against that certificate, which proves the dialer holds the key and binds it to this session.
4. The listener answers with its own `orbtr.hello`.

If a paired device shows up with the same id but another certificate, the link is refused.

## Pairing

`orbtr.pair {"request":true}` asks; `{"accept":true|false}` answers. Both screens show the same six digits, derived from both certificate fingerprints (`sha256(sorted(fpA, fpB))`, first 31 bits mod 10⁶). A match means nobody sits in the middle. Accepting stores the peer's id and fingerprint. `orbtr.unpair` forgets it on both sides.

Until two devices are paired, only `hello`, `pair` and `unpair` are handled; everything else is dropped.

## Packets

One JSON object per line, at most 1 MiB: `{"type", "id"?, "re"?, "body"}`. A request carries an `id`; its answer carries the same value in `re`.

| Type | Body | Answer |
| --- | --- | --- |
| `orbtr.ping` | — | `{"pong":true}` |
| `orbtr.capabilities` | — | `{"actions":[…]}` the device can run |
| `orbtr.action.run` | `{"action":"lockPc","params":{…}}` | `orbtr.action.result {"ok":bool,"error"?,"data"?}` |
| `orbtr.share.url` | `{"url":"https://…"}` | `orbtr.action.result` |
| `orbtr.clipboard` | `{"id","text","from"}`: put this text on the clipboard. Each device applies an id once and passes it to its other paired devices, so a phone paired with two computers carries a copy between them. Text only, up to 100,000 characters; ignored while the receiver has sharing off. | — |
| `orbtr.notification` | phone → computer: `{"key","app","appName","title","text","at","call":bool,"actions":[{"id":int,"title","kind":"answer"\|"decline"\|"other"}]}`. Sent again when it changes. | — |
| `orbtr.notification.removed` | phone → computer: `{"key"}` (dismissed, answered, or sharing turned off) | — |
| `orbtr.notification.action` | computer → phone: `{"key","id"}` presses that button on the phone | `{"ok":bool,"error"?}` |
| `orbtr.call.mute` | computer → phone: `{"key"}` silences the ringer until that call ends | `{"ok":bool,"error"?}` |

Calls and notifications are off until the person turns them on in the phone's Devices screen; notifications only come from the apps they pick. Answer and Decline press the call notification's own buttons, so the phone needs no call permissions. The call's audio stays on the phone; see [CALL_AUDIO.md](CALL_AUDIO.md) for what hearing it on the computer would take.

Action names are the phone's existing PC action types (`launchApp`, `smartSwitch`, `mediaPlayPause`, …). A device that can't run one answers `{"ok":false,"error":"Not on this computer yet"}`.
