import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfcc_mobile/services/planr_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.nfccontrol/planr');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'installed' ? true : true;
    });
  });

  test('a tap goes to PLANR with the tag uid and name', () async {
    final sent = await const PlanrService().tagTapped('04:A2:3B', name: 'Desk');
    expect(sent, isTrue);
    expect(calls.single.method, 'tagTapped');
    expect(calls.single.arguments, {'uid': '04:A2:3B', 'name': 'Desk'});
  });

  test('no PLANR plugin answers false instead of throwing', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    expect(await const PlanrService().installed(), isFalse);
    expect(await const PlanrService().tagTapped('x'), isFalse);
  });
}
