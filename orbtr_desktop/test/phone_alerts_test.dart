import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbtr_desktop/phone_alerts.dart';
import 'package:orbtr_link/orbtr_link.dart';

class _Recorder implements SystemNotifier {
  final shown = <String>[];
  final cancelled = <String>[];
  @override
  Future<void> show(PhoneAlert a) async => shown.add(a.title);
  @override
  Future<void> cancel(PhoneAlert a) async => cancelled.add(a.title);
}

void main() {
  late OrbtrNode phone, desk;
  late DeviceLink link;
  late PhoneAlerts alerts;
  late _Recorder system;

  setUp(() async {
    phone = OrbtrNode(
        identity: DeviceIdentity.generate(name: 'Pixel', type: DeviceType.phone),
        trust: MemoryTrustStore(),
        firstTcpPort: 22816,
        lastTcpPort: 22900);
    desk = OrbtrNode(
        identity: DeviceIdentity.generate(name: 'Desk', type: DeviceType.laptop),
        trust: MemoryTrustStore(),
        firstTcpPort: 22816,
        lastTcpPort: 22900);
    await phone.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    await desk.start(bindTcp: InternetAddress.loopbackIPv4, listenUdp: false);
    desk.onPairRequest.listen((r) => r.accept());
    system = _Recorder();
    alerts = PhoneAlerts(notifier: system)..attach(desk);
    link = await phone.connect(InternetAddress.loopbackIPv4, desk.tcpPort!);
    expect(await phone.pair(link), isTrue);
  });

  tearDown(() async {
    await phone.stop();
    await desk.stop();
  });

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 150));

  Map<String, Object?> call() => {
        'key': 'call1',
        'app': 'com.google.android.dialer',
        'appName': 'Phone',
        'title': 'Mom',
        'text': 'Incoming call',
        'at': DateTime(2026, 12, 26, 9).millisecondsSinceEpoch,
        'call': true,
        'actions': [
          {'id': 0, 'title': 'Decline', 'kind': 'decline'},
          {'id': 1, 'title': 'Answer', 'kind': 'answer'},
        ],
      };

  test('a call shows on top with Answer and Decline, and goes when the phone ends it', () async {
    link.send(Packet(PacketType.notification,
        {'key': 'm1', 'appName': 'WhatsApp', 'title': 'Parth', 'text': 'Party at 8?', 'at': 1}));
    link.send(Packet(PacketType.notification, call()));
    await settle();
    expect(alerts.items.map((a) => a.title), ['Mom', 'Parth']);
    final c = alerts.items.first;
    expect(c.call, isTrue);
    expect(c.answer!.id, 1);
    expect(c.decline!.id, 0);
    expect(c.deviceName, 'Pixel');
    expect(system.shown, containsAll(['Mom', 'Parth']));

    link.send(Packet(PacketType.notificationRemoved, {'key': 'call1'}));
    await settle();
    expect(alerts.items.map((a) => a.title), ['Parth']);
    expect(system.cancelled, ['Mom']);
  });

  test('Answer presses the button on the phone; Mute asks the phone to silence it', () async {
    final pressed = <Map<String, Object?>>[];
    phone.on(PacketType.notificationAction, (l, p) {
      pressed.add(p.body);
      return Packet(PacketType.notificationAction, {'ok': true});
    });
    phone.on(PacketType.callMute, (l, p) => Packet(PacketType.callMute, {'ok': false, 'error': 'Not ringing'}));
    link.send(Packet(PacketType.notification, call()));
    await settle();
    final c = alerts.items.single;
    expect(await alerts.press(c, c.answer!), isNull);
    expect(pressed.single, {'key': 'call1', 'id': 1});
    expect(await alerts.mute(c), 'Not ringing');
  });

  test('long text is cut and a notification without a key is ignored', () async {
    link.send(Packet(PacketType.notification, {'title': 'no key'}));
    link.send(Packet(PacketType.notification, {'key': 'k', 'app': 'x', 'text': 'a' * 2000}));
    await settle();
    expect(alerts.items.single.text.length, lessThanOrEqualTo(601));
    expect(alerts.items.single.appName, 'x');
  });

  test('alerts from a phone that goes away are cleared', () async {
    link.send(Packet(PacketType.notification, call()));
    await settle();
    expect(alerts.items, hasLength(1));
    await phone.stop();
    await Future.delayed(const Duration(milliseconds: 400));
    expect(alerts.items, isEmpty);
  });
}
