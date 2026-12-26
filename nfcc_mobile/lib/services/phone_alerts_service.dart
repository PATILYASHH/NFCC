import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:orbtr_link/orbtr_link.dart';

import 'orbtr_service.dart';

/// An app on this phone that can share its notifications.
class PhoneApp {
  const PhoneApp(this.package, this.name);
  final String package;
  final String name;
}

/// Shows this phone's calls, and notifications from apps the person picks,
/// on paired computers. Both are off until turned on. Android side:
/// android/.../PhoneAlerts.kt.
class PhoneAlertsService extends ChangeNotifier {
  static final PhoneAlertsService _instance = PhoneAlertsService._(OrbtrService());
  factory PhoneAlertsService() => _instance;

  @visibleForTesting
  PhoneAlertsService.forTest(this._orbtr, {MethodChannel? channel}) : _channel = channel ?? _defaultChannel;
  PhoneAlertsService._(this._orbtr) : _channel = _defaultChannel;

  static const _defaultChannel = MethodChannel('com.nfccontrol/phone_alerts');
  final MethodChannel _channel;
  final OrbtrService _orbtr;

  bool _calls = false, _notifications = false, _access = false, _started = false;
  Set<String> _apps = {};
  StreamSubscription<DeviceLink>? _linked;

  bool get calls => _calls;
  bool get notifications => _notifications;

  /// Android's notification access for ORBTR; neither works without it.
  bool get access => _access;
  Set<String> get apps => Set.unmodifiable(_apps);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler(_fromAndroid);
    _orbtr.handle(PacketType.notificationAction, (link, p) async {
      final key = p.body['key'], id = p.body['id'];
      if (key is! String || id is! int) return _answer(p.type, 'Bad request');
      return _answer(p.type, await _call<String>('press', {'key': key, 'id': id}));
    });
    _orbtr.handle(PacketType.callMute, (link, p) async {
      final key = p.body['key'];
      return _answer(p.type, await _call<String>('mute', {'key': key is String ? key : null}));
    });
    // A computer that comes online gets what's showing now.
    _linked = _orbtr.computerLinked.listen((link) async {
      if (!_calls && !_notifications) return;
      final active = await _call<List<Object?>>('active');
      for (final n in active ?? const []) {
        if (n is Map) link.send(Packet(PacketType.notification, n.cast<String, Object?>()));
      }
    });
    await refresh();
  }

  static Packet _answer(String type, String? error) =>
      Packet(type, error == null ? {'ok': true} : {'ok': false, 'error': error});

  Future<Object?> _fromAndroid(MethodCall call) async {
    final args = call.arguments;
    switch (call.method) {
      case 'posted':
        if (args is Map) _orbtr.sendToComputers(Packet(PacketType.notification, args.cast<String, Object?>()));
      case 'removed':
        if (args is Map) _orbtr.sendToComputers(Packet(PacketType.notificationRemoved, {'key': args['key']}));
    }
    return null;
  }

  /// Reads the switches again, for example after the person comes back from
  /// Android's notification access screen.
  Future<void> refresh() async {
    final s = await _call<Map<Object?, Object?>>('settings');
    if (s == null) return;
    _calls = s['calls'] == true;
    _notifications = s['notifications'] == true;
    _access = s['access'] == true;
    _apps = {for (final a in (s['apps'] as List? ?? const [])) if (a is String) a};
    notifyListeners();
  }

  Future<void> setCalls(bool on) async {
    _calls = on;
    notifyListeners();
    await _call('setCalls', {'on': on});
  }

  Future<void> setNotifications(bool on) async {
    _notifications = on;
    notifyListeners();
    await _call('setNotifications', {'on': on});
  }

  Future<void> setApp(String package, bool on) async {
    _apps = on ? ({..._apps, package}) : ({..._apps}..remove(package));
    notifyListeners();
    await _call('setApps', {'apps': _apps.toList()});
  }

  Future<List<PhoneApp>> installedApps() async {
    final list = await _call<List<Object?>>('apps');
    return [
      for (final a in list ?? const [])
        if (a is Map && a['package'] is String) PhoneApp(a['package'] as String, (a['name'] ?? a['package']) as String),
    ];
  }

  Future<void> openAccess() => _call('openAccess');

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } catch (e) {
      debugPrint('ORBTR: phone alerts $method failed: $e');
      return null;
    }
  }

  @override
  void dispose() {
    _linked?.cancel();
    super.dispose();
  }
}
