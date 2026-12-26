# Talking on the computer during a phone call (research, not built)

ORBTR shows a ringing call on the computer and can Answer, Decline or Mute it on the phone. The call's **audio** still goes through the phone (or its earphones). Hearing and speaking through the computer is a different job: the call's voice has to travel over **Bluetooth hands-free (HFP)**, the same way a car stereo does it. Wi-Fi can't carry it, because Android doesn't let ordinary apps read or inject call audio.

So the plan is: the phone pairs with the computer over Bluetooth as a "car kit", and ORBTR on the computer plays the hands-free side (HFP "HF" role). ORBTR's Wi-Fi link keeps doing the rest (who's calling, buttons, notifications).

## Windows

- Phone Link already does this: Windows 10 2004 and later can act as the hands-free side for a paired phone ([Make and receive phone calls from your PC](https://support.microsoft.com/windows/apps/make-and-receive-phone-calls-from-your-pc)).
- Windows exposes the HFP hands-free role to apps through the phone-line APIs (`Windows.ApplicationModel.Calls`). The open-source [MyPhone](https://github.com/BestOwl/MyPhone) app uses them to make and take calls through a paired phone, so a third-party app can do it.
- For ORBTR: a small C++/WinRT or C# helper next to the Flutter app, started only when the person turns on "Talk on this computer".
- Catch: one hands-free app at a time. If Phone Link is set up, the two will fight over the phone.

## macOS

- macOS has `IOBluetoothHandsFreeDevice` in the IOBluetooth framework, which makes the Mac the hands-free side for a paired phone ([Apple docs](https://developer.apple.com/documentation/iobluetooth/iobluetoothhandsfreedevice.md)).
- It's old and thinly documented; developers report it working unevenly ([developer forum thread](https://developer.apple.com/forums/thread/786421)). Expect to test on several Macs and phones.
- For ORBTR: a Swift plugin in the macOS runner. Needs the Bluetooth usage description in Info.plist.

## Linux

- BlueZ plus PipeWire (or PulseAudio) can take the hands-free role; PipeWire's native backend or oFono handles call control ([PulseAudio Bluetooth notes](https://www.freedesktop.org/projects/pulseaudio/Documentation/User/Bluetooth/), [BlueALSA HFP guide](https://github.com/arkq/bluez-alsa/wiki/Using-BlueALSA-with-HFP-and-HSP-Devices)).
- Whether it works depends on the distro's setup, and audio quality issues are common ([example](https://gitlab.freedesktop.org/pipewire/pipewire/-/issues/1841)).
- For ORBTR: talk to BlueZ and PipeWire over D-Bus from Dart; show a clear "not available on this setup" when the HF role isn't offered.

## What it would take

1. A Bluetooth pairing step in ORBTR (once per phone), separate from the Wi-Fi pairing.
2. One native helper per OS (Windows first, since Phone Link proves the path).
3. When the computer has the call's audio, Answer on the computer routes the call there; the phone's Answer keeps it on the phone.
4. Testing on real hardware: several phones (Android audio routing varies by maker) and each OS.

Rough size: Windows alone is a solid week of work plus testing; macOS and Linux each about as much again.
