import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/action_item.dart';
import 'nfc_intent_service.dart';
import 'orbtr_service.dart';

/// Runs on the paired computer what another app asked for, like a PLANR
/// routine step "On your computer: lock the screen".
///
/// Android's side (DeviceActionActivity.kt) checks the request and keeps it;
/// this takes it, sends it over the ORBTR link, and puts ORBTR back in the
/// background if it was started only for this.
class DeviceRequests {
  DeviceRequests._();
  static final DeviceRequests instance = DeviceRequests._();

  static const _channel = MethodChannel('com.nfccontrol/device_requests');

  /// Sends one action; replaced in tests.
  @visibleForTesting
  Future<({bool ok, String? error})?> Function(ActionItem) send =
      (a) => OrbtrService().runAction(a);

  bool _busy = false;

  /// Listens for new requests and takes one that started ORBTR.
  void init() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'check') unawaited(_drain());
      return null;
    });
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_busy) return;
    _busy = true;
    var took = false;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('take');
      if (raw != null) {
        took = true;
        await run(raw);
      }
    } catch (e) {
      debugPrint('ORBTR: device request failed: $e');
    } finally {
      _busy = false;
      if (took) await NfcIntentService().retreatIfColdStartDispatch();
    }
  }

  /// Turns a request into the action ORBTR sends, or null if it isn't one.
  static ActionItem? actionOf(Map<Object?, Object?> raw) {
    final type = raw['action'];
    if (type is! String || type.isEmpty) return null;
    Map<String, dynamic> params = const {};
    final p = raw['params'];
    if (p is String && p.isNotEmpty) {
      try {
        final decoded = jsonDecode(p);
        if (decoded is Map) params = decoded.map((k, v) => MapEntry('$k', v));
      } catch (_) {
        return null;
      }
    }
    return ActionItem(orderIndex: 0, target: ActionTarget.pc, actionType: type, params: params);
  }

  /// Sends [raw]; the outcome, or null when no computer is paired.
  Future<({bool ok, String? error})?> run(Map<Object?, Object?> raw) async {
    final action = actionOf(raw);
    if (action == null) return (ok: false, error: 'Not an action ORBTR runs');
    final r = await send(action);
    debugPrint('ORBTR: ${raw['label'] ?? action.actionType} for another app: '
        '${r == null ? 'no paired computer' : r.ok ? 'done' : r.error}');
    return r;
  }
}
