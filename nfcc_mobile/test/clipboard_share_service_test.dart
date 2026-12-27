import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfcc_mobile/services/clipboard_share_service.dart';
import 'package:nfcc_mobile/services/orbtr_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/clipboard_share');
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return null;
    });
  });

  test('off by default: nothing is sent', () async {
    final s = ClipboardShareService.forTest(OrbtrService(), channel: channel);
    await s.start();
    expect(s.on, isFalse);
    expect(await s.sendText('hello'), -1);
  });

  test('the switch is saved', () async {
    final s = ClipboardShareService.forTest(OrbtrService(), channel: channel);
    await s.setOn(true);
    expect((await SharedPreferences.getInstance()).getBool('orbtr_shared_clipboard'), isTrue);
  });

  test('a clip from a computer is written to the phone clipboard through Android', () async {
    final s = ClipboardShareService.forTest(OrbtrService(), channel: channel);
    await s.sync.write('from the PC');
    expect(calls.last.method, 'write');
    expect((calls.last.arguments as Map)['text'], 'from the PC');
  });
}
