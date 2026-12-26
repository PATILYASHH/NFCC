import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/conectr_log.dart';

/// NFCC ↔ CONECTR, ExoSynk's online companion for XPENC, FITNS and PLANR.
///
/// A CONECTR log ([ConectrLog]) becomes one suggestion per part (expense,
/// food, water). CONECTR checks it, queues it (offline too) and brings it to
/// XPENC or FITNS, which apply it only when the user taps Accept. NFCC never
/// touches their data. Native side: `ConectrBridge.kt`; CONECTR side:
/// `NfccProvider.kt` in PATILYASHH/CONECTR.
class ConectrService {
  ConectrService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.nfccontrol/conectr');

  final MethodChannel _channel;

  static const conectrPackage = 'com.yash.xpenc.conectr';
  static const xpencPackage = 'com.yash.xpenc';
  static const fitnsPackage = 'com.trakvrs.fitns';
  static const releasesUrl = 'https://github.com/PATILYASHH/CONECTR/releases/latest';

  /// What CONECTR says it can do right now.
  Future<ConectrStatus> status() async {
    try {
      final installed = await _channel.invokeMethod<bool>('installed') ?? false;
      final json = await _channel.invokeMethod<String>('status');
      if (json == null) return ConectrStatus.unavailable(installed: installed);
      return ConectrStatus.fromJson(
          jsonDecode(json) as Map<String, dynamic>);
    } on MissingPluginException {
      return ConectrStatus.unavailable(installed: false); // Web preview.
    } catch (e) {
      debugPrint('NFCC: CONECTR status failed: $e');
      return ConectrStatus.unavailable(installed: false);
    }
  }

  /// Sends each part of [log] to CONECTR. [now] sets the transaction's day.
  Future<List<ConectrResult>> fire(ConectrLog log, {DateTime? now}) async {
    final day = _day(now ?? DateTime.now());
    final out = <ConectrResult>[];
    if (log.expense != null) {
      out.add(await propose(
        part: ConectrPart.expense,
        app: 'xpenc',
        action: 'add_transaction',
        payload: log.expense!.payload(day),
        label: log.name,
      ));
    }
    if (log.food != null) {
      out.add(await propose(
        part: ConectrPart.food,
        app: 'fitns',
        action: 'add_food',
        payload: log.food!.payload(),
        label: log.name,
      ));
    }
    if (log.waterMl != null) {
      out.add(await propose(
        part: ConectrPart.water,
        app: 'fitns',
        action: 'add_water',
        payload: {'ml': log.waterMl},
        label: log.name,
      ));
    }
    return out;
  }

  Future<ConectrResult> propose({
    required ConectrPart part,
    required String app,
    required String action,
    required Map<String, dynamic> payload,
    String? label,
  }) async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('propose', {
        'json': jsonEncode({
          'app': app,
          'action': action,
          'payload': payload,
          'label': ?label,
        }),
      });
      return ConectrResult(
        part: part,
        ok: r?['ok'] == true,
        summary: r?['summary'] as String?,
        error: r?['error'] as String?,
      );
    } on MissingPluginException {
      return ConectrResult(
          part: part, ok: false, error: 'CONECTR works on Android only.');
    } catch (e) {
      return ConectrResult(part: part, ok: false, error: '$e');
    }
  }

  /// Asks CONECTR to sync now (bring queued taps out, fetch answers).
  Future<bool> sync() async {
    try {
      return await _channel.invokeMethod<bool>('sync') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens CONECTR, XPENC or FITNS. False when it isn't installed.
  Future<bool> open([String pkg = conectrPackage]) async {
    try {
      return await _channel.invokeMethod<bool>('open', {'pkg': pkg}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

enum ConectrPart { expense, food, water }

class ConectrResult {
  const ConectrResult({
    required this.part,
    required this.ok,
    this.summary,
    this.error,
  });
  final ConectrPart part;
  final bool ok;

  /// The line XPENC / FITNS will show, from CONECTR.
  final String? summary;
  final String? error;

  String get appName => part == ConectrPart.expense ? 'XPENC' : 'FITNS';
}

class XpencAccount {
  const XpencAccount(this.id, this.name, this.type, this.currency);
  final int id;
  final String name;
  final String type;
  final String currency;
}

class XpencCategory {
  const XpencCategory(this.id, this.name, this.kind, this.parent);
  final int id;
  final String name;

  /// `expense` or `income`.
  final String kind;
  final int? parent;
}

class ConectrStatus {
  const ConectrStatus({
    required this.available,
    required this.installed,
    this.signedIn,
    this.queued = 0,
    this.xpencInstalled = false,
    this.xpencSharing = false,
    this.xpencCanSuggest = false,
    this.currency = 'INR',
    this.accounts = const [],
    this.categories = const [],
    this.fitnsInstalled = false,
    this.fitnsSharing = false,
  });

  factory ConectrStatus.unavailable({required bool installed}) =>
      ConectrStatus(available: false, installed: installed);

  factory ConectrStatus.fromJson(Map<String, dynamic> j) {
    final x = (j['xpenc'] as Map?)?.cast<String, dynamic>() ?? const {};
    final f = (j['fitns'] as Map?)?.cast<String, dynamic>() ?? const {};
    final currency = (x['currency'] as String?) ?? 'INR';
    return ConectrStatus(
      available: true,
      installed: true,
      signedIn: j['signedIn'] as bool?,
      queued: (j['queued'] as num?)?.toInt() ?? 0,
      xpencInstalled: x['installed'] == true,
      xpencSharing: x['sharing'] == true,
      xpencCanSuggest: x['canSuggest'] == true,
      currency: currency,
      accounts: [
        for (final a in (x['accounts'] as List? ?? const []).whereType<Map>())
          XpencAccount(
            (a['id'] as num).toInt(),
            (a['name'] as String?) ?? 'Account',
            (a['type'] as String?) ?? '',
            (a['currency'] as String?)?.isNotEmpty == true
                ? a['currency'] as String
                : currency,
          ),
      ],
      categories: [
        for (final c
            in (x['categories'] as List? ?? const []).whereType<Map>())
          XpencCategory(
            (c['id'] as num).toInt(),
            (c['name'] as String?) ?? 'Category',
            (c['kind'] as String?) ?? 'expense',
            (c['parent'] as num?)?.toInt(),
          ),
      ],
      fitnsInstalled: f['installed'] == true,
      fitnsSharing: f['sharing'] == true,
    );
  }

  /// CONECTR answered NFCC (installed, new enough).
  final bool available;
  final bool installed;

  /// From CONECTR's last sync; null before its first.
  final bool? signedIn;

  /// Taps waiting in CONECTR to go out (offline, say).
  final int queued;
  final bool xpencInstalled;
  final bool xpencSharing;
  final bool xpencCanSuggest;
  final String currency;
  final List<XpencAccount> accounts;
  final List<XpencCategory> categories;
  final bool fitnsInstalled;
  final bool fitnsSharing;

  bool get canLogExpense => available && xpencSharing && xpencCanSuggest;
  bool get canLogFood => available && fitnsSharing;

  /// The one thing to fix first, in words, or null when all is set.
  String? get nextStep {
    if (!installed) {
      return 'Install CONECTR to log into XPENC and FITNS from a tag.';
    }
    if (!available) return 'Update CONECTR: this version doesn\'t know ORBTR yet.';
    if (signedIn == false) return 'Sign in to CONECTR.';
    if (!xpencSharing && !fitnsSharing) {
      return 'In XPENC or FITNS, turn on Settings → CONECTR → "Share with AI apps".';
    }
    return null;
  }

  List<XpencCategory> categoriesFor(String type) =>
      categories.where((c) => c.kind == type).toList();
}
