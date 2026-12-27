import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbtr_desktop/clipboard_share.dart';
import 'package:orbtr_link/orbtr_link.dart';

void main() {
  late OrbtrNode phone, desk;
  late Directory tmp;
  late List<String> phoneGot;
  late String system;
  late DesktopClipboard clip;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orbtr_clip');
    phone = OrbtrNode(
        identity: DeviceIdentity.generate(name: 'Pixel', type: DeviceType.phone),
        trust: MemoryTrustStore(),
        firstTcpPort: 24816,
        lastTcpPort: 24900);
    desk = OrbtrNode(
        identity: DeviceIdentity.generate(name: 'Desk', type: DeviceType.desktop),
        trust: MemoryTrustStore(),
        firstTcpPort: 24816,
        lastTcpPort: 24900);
    await phone.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    await desk.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    desk.onPairRequest.listen((r) => r.accept());
    phoneGot = [];
    ClipboardSync(write: phoneGot.add, enabled: true).attach(phone);
    system = 'already copied';
    clip = DesktopClipboard(
      settings: File('${tmp.path}/settings.json'),
      read: () async => system,
      write: (t) async => system = t,
    );
    await clip.attach(desk);
    final link = await phone.connect(InternetAddress.loopbackIPv4, desk.tcpPort!);
    expect(await phone.pair(link), isTrue);
  });

  tearDown(() async {
    clip.dispose();
    await phone.stop();
    await desk.stop();
    await tmp.delete(recursive: true);
  });

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 200));

  test('off by default: copies stay on the computer', () async {
    expect(clip.on, isFalse);
    system = 'password123';
    expect(await clip.check(), 0);
    await settle();
    expect(phoneGot, isEmpty);
  });

  test('when on, a new copy goes to the phone, but what was already copied does not', () async {
    await clip.setOn(true);
    expect(await clip.check(), 0);
    system = 'https://exosynk.com';
    expect(await clip.check(), 1);
    await settle();
    expect(phoneGot, ['https://exosynk.com']);
    expect(await clip.check(), 0);
  });

  test('a clip from the phone lands on the computer and is not sent back', () async {
    await clip.setOn(true);
    final phoneSync = ClipboardSync(write: (_) {}, enabled: true)..attach(phone);
    phoneSync.share('OTP 4821');
    await settle();
    expect(system, 'OTP 4821');
    expect(await clip.check(), 0);
  });

  test('the switch is remembered', () async {
    await clip.setOn(true);
    final again = DesktopClipboard(settings: File('${tmp.path}/settings.json'), read: () async => '', write: (_) async {});
    final other = OrbtrNode(
        identity: DeviceIdentity.generate(name: 'Other', type: DeviceType.desktop),
        trust: MemoryTrustStore(),
        firstTcpPort: 24816,
        lastTcpPort: 24900);
    await again.attach(other);
    expect(again.on, isTrue);
    again.dispose();
  });
}
