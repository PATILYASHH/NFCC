import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'phone_alerts.dart';

/// The computer's own notifications for calls and messages from the phone,
/// with Answer, Decline and Mute on a call where the computer allows buttons.
class LocalSystemNotifier implements SystemNotifier {
  LocalSystemNotifier(this.onPress);

  /// The person pressed a button ([action] is `answer`, `decline` or `mute`)
  /// or the notification itself ([action] null) for the alert with [alertId].
  final void Function(String alertId, String? action) onPress;

  final _plugin = FlutterLocalNotificationsPlugin();
  final _ids = <String, int>{};
  var _next = 1;
  bool _ready = false;

  static const _callCategory = 'orbtr_call';

  Future<void> init() async {
    try {
      _ready = await _plugin.initialize(
            settings: InitializationSettings(
              linux: const LinuxInitializationSettings(defaultActionName: 'Open ORBTR'),
              macOS: DarwinInitializationSettings(notificationCategories: [
                DarwinNotificationCategory(_callCategory, actions: [
                  DarwinNotificationAction.plain('answer', 'Answer'),
                  DarwinNotificationAction.plain('decline', 'Decline'),
                  DarwinNotificationAction.plain('mute', 'Mute'),
                ]),
              ]),
              windows: const WindowsInitializationSettings(
                appName: 'ORBTR',
                appUserModelId: 'com.exosynk.orbtr',
                guid: '6b1c2f5e-3d1a-4c7e-9f0a-0b2c8e4d7a19',
              ),
            ),
            onDidReceiveNotificationResponse: (r) {
              final id = r.payload;
              if (id == null) return;
              final a = r.actionId;
              onPress(id, a == null || a.isEmpty ? null : a);
            },
          ) ??
          false;
    } catch (e) {
      debugPrint('ORBTR: notifications unavailable: $e');
      _ready = false;
    }
  }

  int _idOf(PhoneAlert a) => _ids.putIfAbsent(a.id, () => _next++);

  @override
  Future<void> show(PhoneAlert a) async {
    if (!_ready) return;
    final title = a.call ? 'Call from ${a.title.isEmpty ? 'unknown' : a.title}' : a.title.isEmpty ? a.appName : a.title;
    final body = a.call ? '${a.deviceName} · ${a.appName}' : '${a.appName} · ${a.text}';
    final buttons = <(String, String)>[
      if (a.call && a.answer != null) ('answer', 'Answer'),
      if (a.call && a.decline != null) ('decline', 'Decline'),
      if (a.call) ('mute', 'Mute'),
    ];
    final details = NotificationDetails(
      linux: LinuxNotificationDetails(
        category: a.call ? LinuxNotificationCategory.imReceived : null,
        urgency: a.call ? LinuxNotificationUrgency.critical : LinuxNotificationUrgency.normal,
        resident: a.call,
        actions: [for (final b in buttons) LinuxNotificationAction(key: b.$1, label: b.$2)],
      ),
      macOS: DarwinNotificationDetails(categoryIdentifier: a.call ? _callCategory : null),
      windows: WindowsNotificationDetails(
        actions: [for (final b in buttons) WindowsAction(content: b.$2, arguments: b.$1)],
      ),
    );
    await _plugin.show(id: _idOf(a), title: title, body: body, notificationDetails: details, payload: a.id);
  }

  @override
  Future<void> cancel(PhoneAlert a) async {
    if (!_ready) return;
    final id = _ids.remove(a.id);
    if (id != null) await _plugin.cancel(id: id);
  }

  static bool get supported => Platform.isLinux || Platform.isMacOS || Platform.isWindows;
}
