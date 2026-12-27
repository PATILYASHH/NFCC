import 'dart:io';

import 'package:orbtr_link/orbtr_link.dart';
import 'package:test/test.dart';

void main() {
  late OrbtrNode phone, windows, mac;
  late ClipboardSync onPhone, onWindows, onMac;
  late List<String> phoneClip, windowsClip, macClip;

  Future<OrbtrNode> node(String name, DeviceType type) async {
    final n = OrbtrNode(
        identity: DeviceIdentity.generate(name: name, type: type),
        trust: MemoryTrustStore(),
        firstTcpPort: 23816,
        lastTcpPort: 23950);
    await n.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    n.onPairRequest.listen((r) => r.accept());
    addTearDown(n.stop);
    return n;
  }

  Future<void> pair(OrbtrNode a, OrbtrNode b) async {
    final link = await a.connect(InternetAddress.loopbackIPv4, b.tcpPort!);
    expect(await a.pair(link), isTrue);
  }

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 200));

  setUp(() async {
    phone = await node('Pixel', DeviceType.phone);
    windows = await node('Windows PC', DeviceType.desktop);
    mac = await node('MacBook', DeviceType.laptop);
    // The phone is paired with both computers; they aren't paired with each other.
    await pair(phone, windows);
    await pair(phone, mac);
    phoneClip = [];
    windowsClip = [];
    macClip = [];
    onPhone = ClipboardSync(write: phoneClip.add, enabled: true)..attach(phone);
    onWindows = ClipboardSync(write: windowsClip.add, enabled: true)..attach(windows);
    onMac = ClipboardSync(write: macClip.add, enabled: true)..attach(mac);
  });

  test('a copy on the phone reaches both computers', () async {
    expect(onPhone.share('chai ₹15'), 2);
    await settle();
    expect(windowsClip, ['chai ₹15']);
    expect(macClip, ['chai ₹15']);
    expect(phoneClip, isEmpty);
  });

  test('a copy on Windows reaches the Mac through the phone, once, with no echo', () async {
    final got = <({String text, String from})>[];
    onMac.received.listen(got.add);
    expect(onWindows.share('git pull'), 1);
    await settle();
    expect(phoneClip, ['git pull']);
    expect(macClip, ['git pull']);
    expect(windowsClip, isEmpty);
    expect(got.single.from, 'Windows PC');
    // The Mac's clipboard watcher sees the new text; sharing it again goes nowhere.
    expect(onMac.share('git pull'), 0);
    await settle();
    expect(windowsClip, isEmpty);
  });

  test('a device with sharing off neither applies nor passes clips on', () async {
    onPhone.enabled = false;
    expect(onPhone.share('secret'), 0);
    onWindows.share('from windows');
    await settle();
    expect(phoneClip, isEmpty);
    expect(macClip, isEmpty);
  });

  test('empty and oversized text is not sent', () async {
    expect(onPhone.share(''), 0);
    expect(onPhone.share('x' * (ClipboardSync.maxLength + 1)), 0);
  });
}
