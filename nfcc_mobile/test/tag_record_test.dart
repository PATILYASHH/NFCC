import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nfcc_mobile/models/automation.dart';
import 'package:nfcc_mobile/models/action_item.dart';
import 'package:nfcc_mobile/models/condition_branch.dart';
import 'package:nfcc_mobile/models/saved_tag.dart';
import 'package:nfcc_mobile/models/tag_record.dart';

void main() {
  group('TagRecord builders', () {
    test('uri picks the longest NFC Forum prefix', () {
      final r = TagRecord.uri('https://www.exosynk.com/nfcc');
      expect(r.payload.first, 2); // https://www.
      expect(utf8.decode(r.payload.sublist(1)), 'exosynk.com/nfcc');
      final v = r.describe();
      expect(v.kind, RecordKind.uri);
      expect(v.detail, 'https://www.exosynk.com/nfcc');
    });

    test('phone, email, geo and text read back', () {
      expect(TagRecord.phone('+91 98765 43210').describe().detail,
          '+919876543210');
      expect(TagRecord.email('a@b.co', subject: 'Hi there').describe().detail,
          'a@b.co?subject=Hi%20there');
      expect(TagRecord.geo(16.705, 74.243).describe().kind, RecordKind.geo);
      final t = TagRecord.text('Hello NFCC', lang: 'en').describe();
      expect(t.kind, RecordKind.text);
      expect(t.title, 'Text (en)');
      expect(t.detail, 'Hello NFCC');
    });

    test('app record is an Android Application Record', () {
      final r = TagRecord.app('com.yash.xpenc');
      expect(r.tnf, 'external');
      expect(utf8.decode(r.type), 'android.com:pkg');
      expect(r.describe().detail, 'com.yash.xpenc');
    });

    test('NFCC payloads are named, retired ones marked', () {
      TagRecord nfcc(String p) =>
          TagRecord.mime('application/com.nfccontrol.nfcc', p);
      expect(nfcc('NFCC:4').describe().detail, 'Tag action #4');
      expect(nfcc('NFCC_L:9').describe().detail, 'CONECTR log #9');
      expect(nfcc('NFCC_D:2').describe().detail, contains('retired'));
    });

    test('vCard is a contact card, not plain text', () {
      final r = TagRecord.mime('text/vcard', 'BEGIN:VCARD');
      expect(r.describe().title, 'Contact card');
    });

    test('JSON round trip keeps every byte', () {
      final r = TagRecord.uri('tel:+911234');
      final back = TagRecord.fromJson(r.toJson());
      expect(back.tnf, r.tnf);
      expect(back.type, r.type);
      expect(back.payload, r.payload);
      final nd = back.toNdef();
      expect(TagRecord.fromNdef(nd).payload, r.payload);
    });
  });

  test('wifiSsid finds the SSID inside the credential', () {
    List<int> attr(int t, List<int> v) =>
        [t >> 8, t & 0xff, v.length >> 8, v.length & 0xff, ...v];
    final cred = attr(0x100E, [
      ...attr(0x1026, [1]),
      ...attr(0x1045, utf8.encode('Office')),
    ]);
    expect(TagRecord.wifiSsid(cred), 'Office');
    final r = TagRecord.mime('application/vnd.wfa.wsc', '')
        .describe(); // empty payload: still says Wi-Fi
    expect(r.kind, RecordKind.wifi);
  });

  test('guessChip reads NTAG21x from capacity', () {
    const ul = ['NfcA', 'MifareUltralight', 'Ndef'];
    expect(TagSnapshot.guessChip(techList: ul, maxSize: 137), 'NTAG213');
    expect(TagSnapshot.guessChip(techList: ul, maxSize: 492), 'NTAG215');
    expect(TagSnapshot.guessChip(techList: ul, maxSize: 868), 'NTAG216');
    expect(TagSnapshot.guessChip(techList: const ['NfcA', 'MifareClassic']),
        'MIFARE Classic');
    expect(TagSnapshot.niceNdefType('org.nfcforum.ndef.type2'),
        'NFC Forum Type 2');
  });

  test('SavedTag survives the database round trip', () {
    final now = DateTime(2026, 12, 26, 10);
    final t = SavedTag(
      id: 3,
      name: 'Desk card',
      records: [TagRecord.uri('https://exosynk.com'), TagRecord.text('hi')],
      sourceUid: 'AB:CD',
      chip: 'NTAG215',
      createdAt: now,
      updatedAt: now,
    );
    final back = SavedTag.fromMap(t.toMap());
    expect(back.name, 'Desk card');
    expect(back.records.length, 2);
    expect(back.records.first.describe().detail, 'https://exosynk.com');
    expect(back.size, t.size);
    expect(back.chip, 'NTAG215');
  });

  group('tag actions', () {
    ActionItem act(String type) => ActionItem(
        orderIndex: 0, target: ActionTarget.phone, actionType: type);

    test('a single always branch has no schedule', () {
      final a = Automation(
        name: 'Desk',
        branches: [
          ConditionBranch(
              orderIndex: 0,
              type: ConditionType.always,
              actions: [act('toggleWifi')]),
        ],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(a.hasSchedule, isFalse);
      expect(a.tapActions.single.actionType, 'toggleWifi');
    });

    test('an old IF / otherwise routine is flagged, first actions win', () {
      final a = Automation(
        name: 'Morning',
        branches: [
          ConditionBranch(
              orderIndex: 0, type: ConditionType.timeRange, actions: const []),
          ConditionBranch(
              orderIndex: 1,
              type: ConditionType.timeRange,
              actions: [act('musicPlayPause')]),
          ConditionBranch(
              orderIndex: 2,
              type: ConditionType.always,
              actions: [act('toggleDnd')]),
        ],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(a.hasSchedule, isTrue);
      expect(a.tapActions.single.actionType, 'musicPlayPause');
    });
  });
}
