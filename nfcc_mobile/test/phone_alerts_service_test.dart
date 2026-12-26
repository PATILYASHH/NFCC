import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfcc_mobile/services/orbtr_service.dart';
import 'package:nfcc_mobile/services/phone_alerts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/phone_alerts');
  late List<MethodCall> calls;
  late Map<String, Object?> settings;

  setUp(() {
    calls = [];
    settings = {'calls': false, 'notifications': true, 'apps': ['com.whatsapp'], 'access': false};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      switch (c.method) {
        case 'settings':
          return settings;
        case 'apps':
          return [
            {'package': 'com.whatsapp', 'name': 'WhatsApp'},
            {'package': 'org.telegram.messenger', 'name': 'Telegram'},
            {'name': 'no package'},
          ];
      }
      return true;
    });
  });

  test('reads the switches; everything starts from what Android saved', () async {
    final s = PhoneAlertsService.forTest(OrbtrService(), channel: channel);
    await s.refresh();
    expect(s.calls, isFalse);
    expect(s.notifications, isTrue);
    expect(s.access, isFalse);
    expect(s.apps, {'com.whatsapp'});
  });

  test('picking and unpicking an app saves the whole list', () async {
    final s = PhoneAlertsService.forTest(OrbtrService(), channel: channel);
    await s.refresh();
    await s.setApp('org.telegram.messenger', true);
    expect(calls.last.method, 'setApps');
    expect((calls.last.arguments as Map)['apps'], unorderedEquals(['com.whatsapp', 'org.telegram.messenger']));
    await s.setApp('com.whatsapp', false);
    expect((calls.last.arguments as Map)['apps'], ['org.telegram.messenger']);
  });

  test('turning calls on saves it', () async {
    final s = PhoneAlertsService.forTest(OrbtrService(), channel: channel);
    await s.setCalls(true);
    expect(s.calls, isTrue);
    expect(calls.last.method, 'setCalls');
    expect((calls.last.arguments as Map)['on'], isTrue);
  });

  test('the app list skips entries without a package', () async {
    final s = PhoneAlertsService.forTest(OrbtrService(), channel: channel);
    final apps = await s.installedApps();
    expect(apps.map((a) => a.name), ['WhatsApp', 'Telegram']);
  });
}
