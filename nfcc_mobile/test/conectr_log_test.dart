import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfcc_mobile/models/conectr_log.dart';
import 'package:nfcc_mobile/services/conectr_service.dart';
import 'package:nfcc_mobile/utils/conectr_templates.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime(2026, 12, 26, 9, 30);

  ConectrLog chai() => ConectrLog(
        id: 7,
        name: 'Chai',
        emoji: '☕',
        expense: const ExpensePart(
          amountMinor: 1500,
          accountId: 2,
          accountName: 'Cash',
          categoryId: 20,
          categoryName: 'Tea',
          payee: '  Tapri  ',
        ),
        food: const FoodPart(
            name: 'Chai', kcal: 100, proteinG: 3, serving: '1 cup'),
        waterMl: 250,
        cooldownSec: 30,
        tagUids: const ['04:A1'],
        createdAt: t0,
        updatedAt: t0,
      );

  group('ConectrLog', () {
    test('survives the database row', () {
      final back = ConectrLog.fromMap(chai().toMap(), tagUids: ['04:A1']);
      expect(back.name, 'Chai');
      expect(back.expense!.amountMinor, 1500);
      expect(back.expense!.categoryName, 'Tea');
      expect(back.food!.serving, '1 cup');
      expect(back.waterMl, 250);
      expect(back.tagUids, ['04:A1']);
      expect(back.describe(), '₹15 · 100 kcal · 250 ml water');
    });

    test('a broken config row logs nothing instead of crashing', () {
      final row = chai().toMap()..['config_json'] = '{not json';
      final back = ConectrLog.fromMap(row);
      expect(back.hasParts, isFalse);
    });

    test('cooldown counts from the last fire', () {
      final log = chai().copyWith(lastFiredAt: t0);
      expect(log.coolingDown(t0.add(const Duration(seconds: 10))), isTrue);
      expect(log.coolingDown(t0.add(const Duration(seconds: 31))), isFalse);
      expect(log.copyWith(cooldownSec: 0).coolingDown(t0), isFalse);
      expect(chai().coolingDown(t0), isFalse); // Never fired.
    });

    test('payloads match what XPENC and FITNS take', () {
      final log = chai();
      expect(log.expense!.payload('2026-12-26'), {
        'type': 'expense',
        'amount': 1500,
        'date': '2026-12-26',
        'accountId': 2,
        'categoryId': 20,
        'payee': 'Tapri',
      });
      expect(log.food!.payload(),
          {'name': 'Chai', 'kcal': 100.0, 'proteinG': 3.0, 'serving': '1 cup'});
    });
  });

  group('money', () {
    test('Indian grouping for rupees, plain for others', () {
      expect(formatMoney(1500, 'INR'), '₹15');
      expect(formatMoney(12345650, 'INR'), '₹1,23,456.50');
      expect(formatMoney(123456700, 'USD'), r'$1,234,567');
    });

    test('amounts people type', () {
      expect(parseAmountMinor('15'), 1500);
      expect(parseAmountMinor('₹1,200.5'), 120050);
      expect(parseAmountMinor('0'), isNull);
      expect(parseAmountMinor('abc'), isNull);
    });
  });

  group('ConectrService', () {
    const channel = MethodChannel('com.nfccontrol/conectr');
    final sent = <Map<String, dynamic>>[];
    late String? statusJson;

    setUp(() {
      sent.clear();
      statusJson = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'installed':
            return true;
          case 'status':
            return statusJson;
          case 'propose':
            final j = jsonDecode((call.arguments as Map)['json'] as String)
                as Map<String, dynamic>;
            sent.add(j);
            if (j['action'] == 'add_water') {
              return {'ok': false, 'error': 'Turn on sharing in FITNS first.'};
            }
            return {'ok': true, 'id': 'x', 'summary': 'Add ${j['action']}'};
        }
        return null;
      });
    });

    test('a log sends one suggestion per part, each to its app', () async {
      final results =
          await ConectrService().fire(chai(), now: DateTime(2026, 1, 5));
      expect(sent.map((s) => '${s['app']}/${s['action']}'),
          ['xpenc/add_transaction', 'fitns/add_food', 'fitns/add_water']);
      expect(sent.first['payload']['date'], '2026-01-05');
      expect(sent.first['label'], 'Chai');
      expect(results.map((r) => r.ok), [true, true, false]);
      expect(results.last.error, contains('FITNS'));
      expect(results.last.appName, 'FITNS');
    });

    test('no CONECTR (or an old one): unavailable, with the step to take',
        () async {
      final s = await ConectrService().status();
      expect(s.available, isFalse);
      expect(s.installed, isTrue);
      expect(s.nextStep, contains('Update CONECTR'));
    });

    test('status lists XPENC accounts and categories', () async {
      statusJson = jsonEncode({
        'version': 1,
        'queued': 2,
        'signedIn': true,
        'xpenc': {
          'installed': true,
          'sharing': true,
          'canSuggest': true,
          'currency': 'INR',
          'accounts': [
            {'id': 2, 'name': 'Cash', 'type': 'cash', 'currency': 'INR'},
          ],
          'categories': [
            {'id': 3, 'name': 'Food', 'kind': 'expense', 'parent': null},
            {'id': 20, 'name': 'Tea', 'kind': 'expense', 'parent': 3},
            {'id': 9, 'name': 'Salary', 'kind': 'income', 'parent': null},
          ],
        },
        'fitns': {'installed': true, 'sharing': false},
      });
      final s = await ConectrService().status();
      expect(s.available, isTrue);
      expect(s.canLogExpense, isTrue);
      expect(s.canLogFood, isFalse);
      expect(s.queued, 2);
      expect(s.nextStep, isNull);
      expect(s.categoriesFor('expense').map((c) => c.name), ['Food', 'Tea']);

      // Templates pick the closest category and the first account.
      final log = LogTemplate.all.first.toLog(s, t0);
      expect(log.expense!.accountName, 'Cash');
      expect(log.expense!.categoryName, 'Tea');
      expect(log.food!.kcal, 100);
    });
  });
}
