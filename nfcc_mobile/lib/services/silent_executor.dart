import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/action_item.dart';
import '../models/automation.dart';
import '../models/nfc_tag.dart';
import '../models/tag_scan_log.dart';
import 'conectr_service.dart';
import 'database_service.dart';
import 'nfc_intent_service.dart';
import 'pc_connection_service.dart';
import 'orbtr_service.dart';
import 'planr_service.dart';
import 'phone_clipboard_service.dart';
import 'smart_switch_capture_service.dart';

/// Executes automations silently. No UI, no notifications.
/// Vibrates: 2x short = success, 1x long = failure.
class SilentExecutor {
  static final SilentExecutor _instance = SilentExecutor._();
  factory SilentExecutor() => _instance;
  SilentExecutor._();

  static const _channel = MethodChannel('com.nfccontrol/nfc_intent');
  static const _phoneChannel = MethodChannel('com.nfccontrol/phone_actions');
  final DatabaseService _db = DatabaseService();

  Future<void> init() async {}

  /// Called when an NFC tag is detected.
  Future<void> onTagDetected(String uid, String? ndefText) async {
    debugPrint('NFCC: Tag detected - UID: $uid, NDEF: $ndefText');

    // Save/update tag
    var tag = await _db.getTagByUid(uid);
    if (tag == null) {
      tag = NfcTag(uid: uid, firstScanned: DateTime.now(), lastScanned: DateTime.now());
      await _db.insertTag(tag);
    } else {
      await _db.incrementTagScan(uid);
    }

    // ── Resolve CONECTR log bindings written as NDEF (cross-install) ──
    // A tag written as NFCC_L:<id> binds its UID to that log on first tap,
    // so a fresh install picks it up. Old NFCC_T / NFCC_D tags (trackers
    // and TODOs, now in PLANR) are ignored.
    if (ndefText != null) {
      if (ndefText.startsWith('NFCC_L:')) {
        final id = int.tryParse(ndefText.substring(7));
        if (id != null) await _ensureConectrLogTag(id, uid);
      }
    }

    // A tag can do three things, all optional and all in one tap:
    //  • tell PLANR it was tapped (PLANR runs the routine set for it),
    //  • send its CONECTR logs,
    //  • run one action on this phone or a paired device.
    final summaries = <String>[];
    var fails = 0;
    String? firstError;

    if (await _db.tagSendsToPlanr(uid)) {
      final sent = await const PlanrService().tagTapped(uid, name: tag.nickname);
      if (sent) {
        summaries.add('Sent to PLANR');
      } else {
        fails++;
        firstError ??= 'PLANR isn\'t installed';
      }
    }

    final conectr = await dispatchConectrLogs(uid);
    summaries.addAll(conectr.summaries);
    fails += conectr.failures;
    firstError ??= conectr.firstError;

    // The tag's one action: by NDEF handle (NFCC:<id>, written by older
    // versions) or by UID. Old multi-step routines run their first action
    // only; schedules and conditions live in PLANR now.
    Automation? automation;
    if (ndefText != null && ndefText.startsWith('NFCC:')) {
      final autoId = int.tryParse(ndefText.substring(5));
      if (autoId != null) automation = await _db.getAutomationById(autoId);
    }
    automation ??= await _db.getAutomationByTagUid(uid);
    final action = (automation != null && automation.isEnabled)
        ? automation.tapActions.firstOrNull
        : null;
    if (action != null) {
      final ok = await _exec(action);
      if (ok) {
        summaries.add(action.displayName);
      } else {
        fails++;
        firstError ??= '${action.displayName} failed';
      }
    }

    if (summaries.isEmpty && fails == 0) {
      debugPrint('NFCC: Nothing set up on this tag');
      await _vibrate(success: false);
      await _logScan(uid, tag.nickname, null, null, false, 'No automation');
    } else {
      await _vibrate(success: fails == 0);
      await _logScan(uid, tag.nickname, automation?.name,
          summaries.isEmpty ? null : summaries.join(' · '), fails == 0, firstError);
    }
    debugPrint('NFCC: Done. $fails failures.');

    // If MainActivity was launched purely to flush this tap (cold start),
    // tell native to step back so the user stays in whatever app they
    // were using when they tapped the tag. No-op when NFCC was already
    // foreground.
    await NfcIntentService().retreatIfColdStartDispatch();
  }

  Future<bool> _exec(ActionItem action) async {
    try {
      if (action.target == ActionTarget.pc) {

        // Smart Switch params are captured at tap time, not at save time —
        // we ship the page that's foreground RIGHT NOW. Native prefers the
        // accessibility snapshot pinned by NfcReceiverActivity at the
        // moment of the tap (see SmartSwitchCapture.kt).
        var resolved = action.actionType == 'smartSwitch'
            ? action.copyWith(params: await SmartSwitchCaptureService().capture())
            : action;

        // Phone clipboard → PC cursor. The clip is read at tap time and
        // shipped once; it is never stored in the automation.
        if (action.actionType == PhoneClipboardService.actionType) {
          final text = await const PhoneClipboardService().captureForTap();
          if (text == null) {
            debugPrint('NFCC: Phone clipboard empty or unreadable');
            return false;
          }
          if (text.length > PhoneClipboardService.maxChars) {
            debugPrint('NFCC: Phone clipboard too large (${text.length} chars)');
            return false;
          }
          resolved = action.copyWith(params: {'text': text});
        }
        // Paired over ORBTR's encrypted link first; the classic PC
        // companion (plain WebSocket) only when no ORBTR computer is paired.
        final viaOrbtr = await OrbtrService().runAction(resolved);
        if (viaOrbtr != null) {
          if (!viaOrbtr.ok) debugPrint('ORBTR: ${resolved.actionType}: ${viaOrbtr.error}');
          return viaOrbtr.ok;
        }
        final pc = PcConnectionService();
        if (!pc.isConnected) return false;
        final r = await pc.sendAction(resolved);
        return r?['success'] == true;
      } else {
        return await _execPhoneAction(action);
      }
    } catch (e) {
      debugPrint('NFCC: Action error: $e');
      return false;
    }
  }

  /// Execute a phone action via native Android platform channel
  Future<bool> _execPhoneAction(ActionItem action) async {
    try {
      final result = await _phoneChannel.invokeMethod<Map>('executeAction', {
        'actionType': action.actionType,
        'params': action.params,
      });
      final success = result?['success'] == true;
      debugPrint('NFCC: Phone action ${action.actionType} -> ${success ? "OK" : result?['message']}');
      return success;
    } catch (e) {
      debugPrint('NFCC: Phone action error: $e');
      return false;
    }
  }

  /// Vibrate via native Android
  /// Success: buzz-pause-buzz (2 short vibrations)
  /// Failure: one long buzz
  Future<void> _vibrate({required bool success}) async {
    try {
      final pattern = success
          ? [0, 120, 100, 120]  // delay, buzz, pause, buzz
          : [0, 300];            // delay, long buzz
      await _channel.invokeMethod('vibrate', {'pattern': pattern});
    } catch (e) {
      // Fallback to HapticFeedback
      if (success) {
        HapticFeedback.heavyImpact();
        await Future.delayed(const Duration(milliseconds: 150));
        HapticFeedback.heavyImpact();
      } else {
        HapticFeedback.vibrate();
      }
    }
  }

  Future<void> _logScan(String tagUid, String? nickname, String? autoName,
      String? branch, bool success, String? error) async {
    await _db.insertScanLog(TagScanLog(
      tagUid: tagUid,
      tagNickname: nickname,
      scannedAt: DateTime.now(),
      automationName: autoName,
      branchMatched: branch,
      success: success,
      errorMessage: error,
    ));
  }

  /// Sends every CONECTR log bound to this tag to CONECTR, which brings it
  /// to XPENC / FITNS to accept. A log tapped again within its cooldown is
  /// skipped, so a tag brushed twice logs once.
  Future<ConectrDispatch> dispatchConectrLogs(String uid,
      {ConectrService? service}) async {
    final out = ConectrDispatch();
    try {
      final logs = await _db.getConectrLogsForTagUid(uid);
      if (logs.isEmpty) return out;
      final conectr = service ?? ConectrService();
      for (final log in logs) {
        if (log.id == null || !log.enabled || !log.hasParts) continue;
        final now = DateTime.now();
        if (log.coolingDown(now)) {
          out.summaries.add('${log.name}: already logged just now');
          continue;
        }
        final results = await conectr.fire(log, now: now);
        final bad = results.where((r) => !r.ok).toList();
        if (results.any((r) => r.ok)) {
          await _db.markConectrLogFired(log.id!, now);
        }
        if (bad.isEmpty) {
          out.summaries.add('${log.name} → sent to accept in '
              '${results.map((r) => r.appName).toSet().join(' & ')}');
        } else {
          out.failures += bad.length;
          out.firstError ??= bad.first.error;
          out.summaries
              .add('${log.name}: ${bad.first.appName} — ${bad.first.error}');
        }
      }
    } catch (e) {
      debugPrint('NFCC: CONECTR log dispatch error: $e');
      out.failures++;
      out.firstError ??= '$e';
    }
    return out;
  }

  Future<void> _ensureConectrLogTag(int logId, String uid) async {
    try {
      final log = await _db.getConectrLogById(logId);
      if (log == null || log.tagUids.contains(uid)) return;
      await _db.addTagToConectrLog(logId, uid);
      debugPrint('NFCC: Auto-bound tag $uid to CONECTR log ${log.name}');
    } catch (e) {
      debugPrint('NFCC: _ensureConectrLogTag error: $e');
    }
  }
}

/// What a tap's CONECTR logs did.
class ConectrDispatch {
  final List<String> summaries = [];
  int failures = 0;
  String? firstError;
}
