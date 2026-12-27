import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:orbtr_link/orbtr_link.dart';

/// The computer's side of the shared clipboard: notices when text is copied
/// here and sends it to paired devices, and puts clips from them on this
/// clipboard. Off until switched on; the choice is saved.
class DesktopClipboard {
  DesktopClipboard({this.settings, Future<String?> Function()? read, Future<void> Function(String)? write})
      : _read = read ?? _readSystem,
        _writeTo = write ?? _writeSystem {
    sync = ClipboardSync(write: _write);
  }

  /// Where the switch is saved; null keeps it in memory only.
  final File? settings;
  final Future<String?> Function() _read;
  final Future<void> Function(String) _writeTo;
  late final ClipboardSync sync;
  Timer? _timer;
  String? _last;

  bool get on => sync.enabled;

  static Future<String?> _readSystem() async => (await Clipboard.getData(Clipboard.kTextPlain))?.text;
  static Future<void> _writeSystem(String t) => Clipboard.setData(ClipboardData(text: t));

  Future<void> _write(String text) async {
    _last = text; // so the watcher doesn't send it straight back
    await _writeTo(text);
  }

  Future<void> attach(OrbtrNode node) async {
    sync.attach(node);
    await setOn(await _load(), save: false);
  }

  Future<void> setOn(bool on, {bool save = true}) async {
    sync.enabled = on;
    _timer?.cancel();
    _timer = null;
    if (on) {
      _last = await _safeRead(); // what's already copied stays here
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => check());
    }
    if (save) await _save(on);
  }

  /// Looks at the clipboard once; sends it on if it changed. Returns how many
  /// devices got it.
  Future<int> check() async {
    final now = await _safeRead();
    if (now == null || now.isEmpty || now == _last) return 0;
    _last = now;
    return sync.share(now);
  }

  Future<String?> _safeRead() async {
    try {
      return await _read();
    } catch (_) {
      return null;
    }
  }

  Future<bool> _load() async {
    try {
      final f = settings;
      if (f == null || !await f.exists()) return false;
      return (jsonDecode(await f.readAsString()) as Map)['shareClipboard'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _save(bool on) async {
    final f = settings;
    if (f == null) return;
    try {
      Map<String, Object?> all = {};
      if (await f.exists()) all = Map<String, Object?>.from(jsonDecode(await f.readAsString()) as Map);
      all['shareClipboard'] = on;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(all));
    } catch (_) {}
  }

  void dispose() => _timer?.cancel();
}
