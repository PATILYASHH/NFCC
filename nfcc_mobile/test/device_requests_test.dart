import 'package:flutter_test/flutter_test.dart';
import 'package:nfcc_mobile/models/action_item.dart';
import 'package:nfcc_mobile/services/device_requests.dart';

void main() {
  test('a request becomes the PC action ORBTR sends', () {
    final a = DeviceRequests.actionOf({'action': 'openUrl', 'params': '{"url":"https://exosynk.com"}', 'label': 'Open a link'})!;
    expect(a.target, ActionTarget.pc);
    expect(a.actionType, 'openUrl');
    expect(a.params, {'url': 'https://exosynk.com'});

    expect(DeviceRequests.actionOf({'action': 'lockPc', 'params': '{}'})!.params, isEmpty);
    expect(DeviceRequests.actionOf({'action': 'lockPc'})!.actionType, 'lockPc');
    expect(DeviceRequests.actionOf({'action': 'openUrl', 'params': 'not json'}), isNull);
    expect(DeviceRequests.actionOf({'params': '{}'}), isNull);
  });

  test('run sends it and passes the outcome back', () async {
    final sent = <ActionItem>[];
    final r = DeviceRequests.instance;
    final before = r.send;
    r.send = (a) async {
      sent.add(a);
      return (ok: true, error: null);
    };
    addTearDown(() => r.send = before);

    final out = await r.run({'action': 'mediaPlayPause', 'params': '{}'});
    expect(out?.ok, isTrue);
    expect(sent.single.actionType, 'mediaPlayPause');

    final bad = await r.run({'action': 'openUrl', 'params': '{'});
    expect(bad?.ok, isFalse);
    expect(sent, hasLength(1));
  });
}
