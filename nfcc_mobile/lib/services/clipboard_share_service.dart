import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:orbtr_link/orbtr_link.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'orbtr_service.dart';

/// The phone's side of the shared clipboard: clips from paired computers land
/// on this clipboard, and the phone sends its own clip with a tap (Android
/// only lets an app read the clipboard while it's on screen). Off until the
/// person turns it on. Android side: android/.../ClipboardShare.kt.
class ClipboardShareService extends ChangeNotifier {
  static final ClipboardShareService _instance = ClipboardShareService._(OrbtrService());
  factory ClipboardShareService() => _instance;

  @visibleForTesting
  ClipboardShareService.forTest(this._orbtr, {MethodChannel? channel}) : _channel = channel ?? _defaultChannel {
    sync = ClipboardSync(write: _write);
  }
  ClipboardShareService._(this._orbtr) : _channel = _defaultChannel {
    sync = ClipboardSync(write: _write);
  }

  static const _defaultChannel = MethodChannel('com.nfccontrol/clipboard_share');
  static const _prefKey = 'orbtr_shared_clipboard';
  final MethodChannel _channel;
  final OrbtrService _orbtr;
  late final ClipboardSync sync;
  bool _started = false;

  bool get on => sync.enabled;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      sync.enabled = (await SharedPreferences.getInstance()).getBool(_prefKey) ?? false;
    } catch (_) {}
    _orbtr.onNode(sync.attach);
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'send') return null;
      final text = (call.arguments as Map?)?['text'];
      return text is String ? await sendText(text) : 0;
    });
    // A tap that came before Dart was up.
    final waiting = await _call<String>('pending');
    if (waiting != null && waiting.isNotEmpty) await sendText(waiting);
  }

  Future<void> setOn(bool on) async {
    sync.enabled = on;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool(_prefKey, on);
    } catch (_) {}
  }

  /// Sends [text] to paired devices. Devices reached, or -1 when sharing is off.
  Future<int> sendText(String text) async {
    if (!on) return -1;
    if (_orbtr.openComputers.isEmpty) await _orbtr.ensureLinked();
    final sent = sync.share(text);
    // 0 with devices online means this clip just came from them.
    return sent == 0 ? _orbtr.openComputers.length : sent;
  }

  /// From the button in ORBTR, which is on screen, so it can read the clipboard.
  Future<int> sendClipboard() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || text.isEmpty) return 0;
    return sendText(text);
  }

  Future<void> _write(String text) async {
    await _call<bool>('write', {'text': text});
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } catch (e) {
      debugPrint('ORBTR: clipboard $method failed: $e');
      return null;
    }
  }
}
