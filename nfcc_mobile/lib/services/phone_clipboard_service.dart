import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/action_item.dart';
import '../models/automation.dart';

/// Dart-side wrapper around the `nfcc/clipboard` method channel. Backs the
/// `pastePhoneClipboard` PC action: whatever was copied on the phone gets
/// pasted at the PC's cursor. Android only lets the focused app read the
/// clipboard, so the clip is grabbed natively at tap time — see
/// ClipboardBridge.kt.
class PhoneClipboardService {
  const PhoneClipboardService();

  static const _channel = MethodChannel('nfcc/clipboard');
  static const actionType = 'pastePhoneClipboard';

  /// Stays well under the PC WebSocket's 1 MiB frame limit even when
  /// every char JSON-escapes to \uXXXX.
  static const maxChars = 100000;

  /// Text that was on the phone clipboard when the tag was tapped, or null
  /// if it was empty / unreadable. Falls back to a live read, which only
  /// succeeds while NFCC itself is foreground.
  Future<String?> captureForTap() async {
    try {
      final pinned = await _channel.invokeMethod<String>('consumeTapClip');
      if (pinned != null && pinned.isNotEmpty) return pinned;
      final live = await _channel.invokeMethod<String>('readLive');
      return live != null && live.isNotEmpty ? live : null;
    } on PlatformException catch (e) {
      debugPrint('NFCC: Clipboard read failed: $e');
      return null;
    } on MissingPluginException {
      return null; // web preview
    }
  }

  /// Tells native which tags must wait for window focus and grab the
  /// clipboard at tap time. Call after every automation write.
  Future<void> syncTriggers(List<Automation> automations) async {
    final tagUids = <String>{};
    final automationIds = <int>{};
    for (final a in automations) {
      if (!a.isEnabled || !_usesPhoneClipboard(a)) continue;
      if (a.tagUid != null) tagUids.add(a.tagUid!);
      if (a.id != null) automationIds.add(a.id!);
    }
    try {
      await _channel.invokeMethod<void>('setTriggers', {
        'tagUids': tagUids.toList(),
        'automationIds': automationIds.toList(),
      });
    } on PlatformException catch (e) {
      debugPrint('NFCC: Clipboard trigger sync failed: $e');
    } on MissingPluginException {
      /* web preview */
    }
  }

  static bool _usesPhoneClipboard(Automation a) => a.branches.any((b) =>
      b.actions.any((x) => _isPaste(x) || x.elseActions.any(_isPaste)));

  static bool _isPaste(ActionItem a) =>
      a.target == ActionTarget.pc && a.actionType == actionType;
}
