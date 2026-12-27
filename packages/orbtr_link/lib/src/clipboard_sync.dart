import 'dart:async';
import 'dart:math';

import 'node.dart';
import 'packet.dart';

/// A shared clipboard across paired devices.
///
/// Copy text on one device and every paired device that has sharing on gets
/// it on its clipboard. Each clip carries an id; a device applies an id once
/// and passes it on to its other paired devices, so a phone paired to both a
/// Windows PC and a Mac carries a copy from one computer to the other.
///
/// Packet `orbtr.clipboard`: `{"id", "text", "from"}`, text only, at most
/// [maxLength] characters.
class ClipboardSync {
  ClipboardSync({required this.write, this.enabled = false});

  /// Puts text on this device's clipboard.
  final FutureOr<void> Function(String text) write;

  /// Off until the person turns it on. While off, nothing is sent or applied
  /// (and nothing is passed on).
  bool enabled;

  static const maxLength = 100000;
  static const _remember = 64;

  OrbtrNode? _node;
  final _seen = <String>[];
  final _received = StreamController<({String text, String from})>.broadcast();
  String? _lastText;
  final _rand = Random.secure();

  /// Clips that arrived from another device and were put on this clipboard.
  Stream<({String text, String from})> get received => _received.stream;

  void attach(OrbtrNode node) {
    _node = node;
    node.on(PacketType.clipboard, (link, p) async {
      if (!enabled) return null;
      final id = p.body['id'], text = p.body['text'];
      if (id is! String || text is! String || text.isEmpty || text.length > maxLength) return null;
      if (!_firstTime(id)) return null;
      final from = p.body['from'] is String ? p.body['from'] as String : link.peer.name;
      _lastText = text;
      await write(text);
      _received.add((text: text, from: from));
      _sendAll(Packet(PacketType.clipboard, {'id': id, 'text': text, 'from': from}), except: link.peer.id);
      return null;
    });
  }

  /// Sends [text] from this device to every paired device that's online.
  /// Returns how many it went to; 0 when sharing is off, nothing is online,
  /// or [text] is what just arrived from another device (so a copy doesn't
  /// bounce back).
  int share(String text) {
    final node = _node;
    if (!enabled || node == null || text.isEmpty || text.length > maxLength) return 0;
    if (text == _lastText) return 0;
    _lastText = text;
    final id = List.generate(12, (_) => _rand.nextInt(16).toRadixString(16)).join();
    _firstTime(id);
    return _sendAll(Packet(PacketType.clipboard, {'id': id, 'text': text, 'from': node.identity.name}));
  }

  int _sendAll(Packet p, {String? except}) {
    var n = 0;
    for (final l in _node?.links ?? const <DeviceLink>[]) {
      if (!l.trusted || !l.isOpen || l.peer.id == except) continue;
      try {
        l.send(p);
        n++;
      } catch (_) {}
    }
    return n;
  }

  bool _firstTime(String id) {
    if (_seen.contains(id)) return false;
    _seen.add(id);
    if (_seen.length > _remember) _seen.removeAt(0);
    return true;
  }
}
