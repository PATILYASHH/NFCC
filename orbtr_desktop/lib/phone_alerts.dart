import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:orbtr_link/orbtr_link.dart';

/// One of a notification's buttons on the phone. [kind] is `answer`,
/// `decline` or `other`.
class AlertAction {
  const AlertAction(this.id, this.title, this.kind);
  final int id;
  final String title;
  final String kind;
}

/// A notification from a paired phone, or a call ringing there.
class PhoneAlert {
  PhoneAlert({
    required this.deviceId,
    required this.deviceName,
    required this.key,
    required this.app,
    required this.appName,
    required this.title,
    required this.text,
    required this.at,
    required this.call,
    required this.actions,
  });

  final String deviceId;
  final String deviceName;
  final String key;
  final String app;
  final String appName;
  final String title;
  final String text;
  final DateTime at;
  final bool call;
  final List<AlertAction> actions;

  /// The same notification on the same phone.
  String get id => '$deviceId/$key';

  AlertAction? get answer => actions.where((a) => a.kind == 'answer').firstOrNull;
  AlertAction? get decline => actions.where((a) => a.kind == 'decline').firstOrNull;

  static PhoneAlert? fromPacket(DeviceLink link, Packet p) {
    final b = p.body;
    final key = b['key'];
    if (key is! String || key.isEmpty) return null;
    String text(String k, int most) {
      final v = b[k];
      final s = v is String ? v.trim() : '';
      return s.length > most ? '${s.substring(0, most)}…' : s;
    }

    final actions = <AlertAction>[];
    final raw = b['actions'];
    if (raw is List) {
      for (final a in raw.take(5)) {
        if (a is Map && a['id'] is int && a['title'] is String) {
          final kind = a['kind'] is String ? a['kind'] as String : 'other';
          actions.add(AlertAction(a['id'] as int, (a['title'] as String).trim(), kind));
        }
      }
    }
    final at = b['at'] is int ? DateTime.fromMillisecondsSinceEpoch(b['at'] as int) : DateTime.now();
    return PhoneAlert(
      deviceId: link.peer.id,
      deviceName: link.peer.name,
      key: key,
      app: text('app', 200),
      appName: text('appName', 60).isEmpty ? text('app', 60) : text('appName', 60),
      title: text('title', 120),
      text: text('text', 600),
      at: at,
      call: b['call'] == true,
      actions: actions,
    );
  }
}

/// Shows an alert outside ORBTR's window, as the computer's own notification.
abstract class SystemNotifier {
  Future<void> show(PhoneAlert a);
  Future<void> cancel(PhoneAlert a);
}

class _Silent implements SystemNotifier {
  @override
  Future<void> show(PhoneAlert a) async {}
  @override
  Future<void> cancel(PhoneAlert a) async {}
}

/// Calls and notifications from paired phones, newest first, calls on top.
class PhoneAlerts extends ChangeNotifier {
  PhoneAlerts({SystemNotifier? notifier}) : notifier = notifier ?? _Silent();

  SystemNotifier notifier;
  OrbtrNode? _node;
  final _items = <String, PhoneAlert>{};

  /// Most a phone can have here at once; older ones go.
  static const most = 30;

  List<PhoneAlert> get items {
    final all = _items.values.toList()
      ..sort((a, b) {
        if (a.call != b.call) return a.call ? -1 : 1;
        return b.at.compareTo(a.at);
      });
    return all;
  }

  PhoneAlert? byId(String id) => _items[id];

  void attach(OrbtrNode node) {
    _node = node;
    node.on(PacketType.notification, (link, p) {
      final a = PhoneAlert.fromPacket(link, p);
      if (a == null) return null;
      final isNew = !_items.containsKey(a.id);
      _items[a.id] = a;
      _trim();
      notifyListeners();
      if (isNew || a.call) unawaited(_quietly(() => notifier.show(a)));
      return null;
    });
    node.on(PacketType.notificationRemoved, (link, p) {
      final key = p.body['key'];
      if (key is String) remove('${link.peer.id}/$key');
      return null;
    });
    // A phone that is unpaired or goes away takes its alerts along.
    node.onLinksChanged.listen((_) {
      final open = {for (final l in node.links) if (l.trusted && l.isOpen) l.peer.id};
      final gone = _items.values.where((a) => !open.contains(a.deviceId)).map((a) => a.id).toList();
      for (final id in gone) {
        remove(id);
      }
    });
  }

  void remove(String id) {
    final a = _items.remove(id);
    if (a == null) return;
    notifyListeners();
    unawaited(_quietly(() => notifier.cancel(a)));
  }

  void _trim() {
    while (_items.length > most) {
      final oldest = _items.values.where((a) => !a.call).fold<PhoneAlert?>(
          null, (o, a) => o == null || a.at.isBefore(o.at) ? a : o);
      if (oldest == null) break;
      _items.remove(oldest.id);
    }
  }

  /// Presses [action] on the phone. Null when it worked, otherwise why not.
  Future<String?> press(PhoneAlert a, AlertAction action) =>
      _ask(a, Packet(PacketType.notificationAction, {'key': a.key, 'id': action.id}));

  /// Silences the phone's ringing. Null when it worked.
  Future<String?> mute(PhoneAlert a) => _ask(a, Packet(PacketType.callMute, {'key': a.key}));

  Future<String?> _ask(PhoneAlert a, Packet p) async {
    final link = _node?.linkTo(a.deviceId);
    if (link == null || !link.isOpen) return '${a.deviceName} is offline';
    try {
      final r = await link.request(p, timeout: const Duration(seconds: 8));
      if (r.body['ok'] == true) return null;
      return (r.body['error'] ?? 'It didn\'t work').toString();
    } catch (e) {
      return 'No answer from ${a.deviceName}';
    }
  }

  static Future<void> _quietly(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      debugPrint('ORBTR: system notification failed: $e');
    }
  }
}
