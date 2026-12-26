import 'dart:convert';

/// One message between devices: a type, a JSON body and an optional id
/// that a reply echoes in `re`. Sent as one line of JSON.
class Packet {
  Packet(this.type, [Map<String, dynamic>? body, this.id, this.re])
      : body = body ?? const {};

  final String type;
  final Map<String, dynamic> body;
  final String? id;

  /// The id of the packet this one answers.
  final String? re;

  /// Biggest line a peer may send (1 MiB); longer ones drop the link.
  static const maxLineBytes = 1 << 20;

  String encode() => jsonEncode({
        'type': type,
        if (id != null) 'id': id,
        if (re != null) 're': re,
        'body': body,
      });

  static Packet decode(String line) {
    final j = jsonDecode(line);
    if (j is! Map<String, dynamic> || j['type'] is! String) {
      throw const FormatException('Not a packet');
    }
    final body = j['body'];
    return Packet(
      j['type'] as String,
      body is Map<String, dynamic> ? body : const {},
      j['id'] as String?,
      j['re'] as String?,
    );
  }

  @override
  String toString() => 'Packet($type${id == null ? '' : ' #$id'})';
}

/// Packet types every ORBTR device knows.
abstract final class PacketType {
  static const challenge = 'orbtr.challenge';
  static const hello = 'orbtr.hello';
  static const pair = 'orbtr.pair';
  static const unpair = 'orbtr.unpair';
  static const ping = 'orbtr.ping';
  static const capabilities = 'orbtr.capabilities';
  static const actionRun = 'orbtr.action.run';
  static const actionResult = 'orbtr.action.result';
  static const shareUrl = 'orbtr.share.url';
  static const shareText = 'orbtr.share.text';
  static const clipboard = 'orbtr.clipboard';

  /// A notification on the phone, a call included: see docs/ORBTR_PROTOCOL.md.
  static const notification = 'orbtr.notification';
  static const notificationRemoved = 'orbtr.notification.removed';
  /// Press one of a notification's buttons on the phone (answer, decline, reply…).
  static const notificationAction = 'orbtr.notification.action';
  /// Silence the phone's ringing.
  static const callMute = 'orbtr.call.mute';
}
