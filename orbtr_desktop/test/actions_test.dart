import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbtr_desktop/actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<List<String>> ran;
  late DesktopActions actions;

  setUp(() {
    ran = [];
    actions = DesktopActions(runner: (exe, args) async {
      ran.add([exe, ...args]);
      return ProcessResult(0, 0, '', '');
    });
  });

  test('launchApp passes the app and target, and refuses shell tricks', () async {
    expect((await actions.run('launchApp', {'name': 'code', 'target': '/tmp/repo'})).ok, isTrue);
    expect(ran.single, contains('code'));
    expect(ran.single.last, '/tmp/repo');
    final bad = await actions.run('launchApp', {'name': 'calc & rm -rf ~'});
    expect(bad.ok, isFalse);
    expect(ran.length, 1);
  });

  test('openUrl only opens web and app links', () async {
    expect((await actions.run('openUrl', {'url': 'exosynk.com'})).ok, isTrue);
    expect(ran.single.last, 'https://exosynk.com');
    expect((await actions.run('openUrl', {'url': 'file:///etc/passwd'})).ok, isFalse);
  });

  test('smartSwitch resumes a YouTube video where it was', () async {
    await actions.run('smartSwitch',
        {'kind': 'youtube', 'url': 'https://youtu.be/abc', 'positionMs': 142000});
    expect(ran.single.last, 'https://youtu.be/abc?t=142');
  });

  test('unknown actions say so instead of failing silently', () async {
    final r = await actions.run('emptyRecycleBin', {});
    expect(r.ok, isFalse);
    expect(r.error, contains('Not on this computer'));
    expect(ran, isEmpty);
  });

  test('a missing tool reports what is missing', () async {
    final a = DesktopActions(runner: (exe, args) async => throw ProcessException(exe, args, 'not found'));
    final r = await a.run('lockPc', {});
    expect(r.ok, isFalse);
    expect(r.error, contains("isn't installed"));
  });
}
