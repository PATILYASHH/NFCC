import 'dart:convert';
import 'dart:typed_data';

import 'package:nfc_manager/ndef_record.dart';

/// One NDEF record, as NFCC keeps it (saved tags, copies) and shows it.
///
/// Stored as plain JSON with base64 bytes, so a saved tag survives app
/// updates and can be written back byte for byte.
class TagRecord {
  const TagRecord({
    required this.tnf,
    required this.type,
    this.id = const [],
    required this.payload,
  });

  /// [TypeNameFormat] by name: wellKnown, media, absoluteUri, external, …
  final String tnf;
  final List<int> type;
  final List<int> id;
  final List<int> payload;

  factory TagRecord.fromNdef(NdefRecord r) => TagRecord(
        tnf: r.typeNameFormat.name,
        type: r.type.toList(),
        id: r.identifier.toList(),
        payload: r.payload.toList(),
      );

  NdefRecord toNdef() => NdefRecord(
        typeNameFormat: TypeNameFormat.values.asNameMap()[tnf] ??
            TypeNameFormat.unknown,
        type: Uint8List.fromList(type),
        identifier: Uint8List.fromList(id),
        payload: Uint8List.fromList(payload),
      );

  Map<String, dynamic> toJson() => {
        'tnf': tnf,
        'type': base64Encode(type),
        if (id.isNotEmpty) 'id': base64Encode(id),
        'payload': base64Encode(payload),
      };

  factory TagRecord.fromJson(Map<String, dynamic> j) => TagRecord(
        tnf: j['tnf'] as String? ?? 'unknown',
        type: base64Decode(j['type'] as String? ?? ''),
        id: base64Decode(j['id'] as String? ?? ''),
        payload: base64Decode(j['payload'] as String? ?? ''),
      );

  /// Rough bytes this record takes in an NDEF message (short records).
  int get size {
    final long = payload.length > 255;
    return 1 + 1 + (long ? 4 : 1) + (id.isEmpty ? 0 : 1) +
        type.length + id.length + payload.length;
  }

  // ── Builders ──────────────────────────────────────────────────────────

  static TagRecord text(String text, {String lang = 'en'}) {
    final l = utf8.encode(lang);
    return TagRecord(
      tnf: 'wellKnown',
      type: const [0x54], // "T"
      payload: [l.length, ...l, ...utf8.encode(text)],
    );
  }

  /// A URI record, using the NFC Forum prefix codes to save space.
  static TagRecord uri(String uri) {
    var code = 0;
    var rest = uri;
    for (var i = 1; i < uriPrefixes.length; i++) {
      final p = uriPrefixes[i];
      if (p.isNotEmpty && uri.startsWith(p) &&
          p.length > (code == 0 ? 0 : uriPrefixes[code].length)) {
        code = i;
      }
    }
    if (code != 0) rest = uri.substring(uriPrefixes[code].length);
    return TagRecord(
      tnf: 'wellKnown',
      type: const [0x55], // "U"
      payload: [code, ...utf8.encode(rest)],
    );
  }

  static TagRecord phone(String number) =>
      uri('tel:${number.replaceAll(' ', '')}');

  static TagRecord email(String to, {String? subject}) => uri(
      'mailto:$to${subject == null || subject.isEmpty ? '' : '?subject=${Uri.encodeComponent(subject)}'}');

  static TagRecord geo(double lat, double lng) => uri('geo:$lat,$lng');

  /// Android Application Record: opens (or offers to install) [package].
  static TagRecord app(String package) => TagRecord(
        tnf: 'external',
        type: utf8.encode('android.com:pkg'),
        payload: utf8.encode(package),
      );

  static TagRecord mime(String mimeType, String data) => TagRecord(
        tnf: 'media',
        type: utf8.encode(mimeType),
        payload: utf8.encode(data),
      );

  // ── Reading ───────────────────────────────────────────────────────────

  /// What this record is, for people.
  RecordView describe() {
    String str(List<int> b) => utf8.decode(b, allowMalformed: true);
    final typeStr = str(type);
    if (tnf == 'wellKnown' && typeStr == 'T' && payload.isNotEmpty) {
      final langLen = payload[0] & 0x3f;
      final lang = payload.length > langLen
          ? str(payload.sublist(1, 1 + langLen))
          : '';
      final text = payload.length > langLen + 1
          ? str(payload.sublist(1 + langLen))
          : '';
      return RecordView(RecordKind.text, 'Text${lang.isEmpty ? '' : ' ($lang)'}', text);
    }
    if (tnf == 'wellKnown' && typeStr == 'U' && payload.isNotEmpty) {
      final code = payload[0];
      final prefix = code < uriPrefixes.length ? uriPrefixes[code] : '';
      final full = '$prefix${str(payload.sublist(1))}';
      if (full.startsWith('tel:')) {
        return RecordView(RecordKind.phone, 'Phone number', full.substring(4));
      }
      if (full.startsWith('mailto:')) {
        return RecordView(RecordKind.email, 'Email', full.substring(7));
      }
      if (full.startsWith('sms:')) {
        return RecordView(RecordKind.uri, 'SMS', full.substring(4));
      }
      if (full.startsWith('geo:')) {
        return RecordView(RecordKind.geo, 'Location', full.substring(4));
      }
      if (full.startsWith('upi:')) {
        return RecordView(RecordKind.uri, 'UPI payment', full);
      }
      return RecordView(RecordKind.uri, 'Link', full);
    }
    if (tnf == 'wellKnown' && typeStr == 'Sp') {
      return RecordView(RecordKind.other, 'Smart poster',
          '${payload.length} bytes');
    }
    if (tnf == 'external' && typeStr == 'android.com:pkg') {
      return RecordView(RecordKind.app, 'Opens app', str(payload));
    }
    if (tnf == 'media') {
      if (typeStr == 'application/com.nfccontrol.nfcc') {
        return RecordView(RecordKind.nfcc, 'ORBTR', _nfccMeaning(str(payload)));
      }
      if (typeStr == 'application/vnd.wfa.wsc') {
        return RecordView(RecordKind.wifi, 'Wi-Fi network',
            wifiSsid(payload) ?? 'Wi-Fi credentials');
      }
      if (typeStr == 'text/vcard' || typeStr == 'text/x-vcard') {
        return RecordView(RecordKind.other, 'Contact card', str(payload));
      }
      if (typeStr.startsWith('text/')) {
        return RecordView(RecordKind.text, typeStr, str(payload));
      }
      return RecordView(RecordKind.other, typeStr, _preview(payload));
    }
    if (tnf == 'empty') return const RecordView(RecordKind.other, 'Empty record', '');
    return RecordView(RecordKind.other,
        typeStr.isEmpty ? tnf : '$tnf · $typeStr', _preview(payload));
  }

  static String _nfccMeaning(String p) {
    if (p.startsWith('NFCC_L:')) return 'CONECTR log #${p.substring(7)}';
    if (p.startsWith('NFCC_T:')) return 'Tracker #${p.substring(7)} (retired)';
    if (p.startsWith('NFCC_D:')) return 'TODO #${p.substring(7)} (retired)';
    if (p.startsWith('NFCC:')) return 'Tag action #${p.substring(5)}';
    if (p.isEmpty) return 'Erased';
    return p;
  }

  static String _preview(List<int> b) {
    final s = utf8.decode(b, allowMalformed: true);
    final printable = s.runes.every((r) => r >= 32 || r == 10 || r == 9);
    if (printable && s.isNotEmpty) return s;
    final hex = b
        .take(32)
        .map((x) => x.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    return b.length > 32 ? '$hex … (${b.length} bytes)' : hex;
  }

  /// The SSID inside a Wi-Fi Simple Configuration record (attribute 0x1045).
  static String? wifiSsid(List<int> p) {
    for (var i = 0; i + 4 <= p.length;) {
      final t = (p[i] << 8) | p[i + 1];
      final len = (p[i + 2] << 8) | p[i + 3];
      final start = i + 4;
      if (start + len > p.length) return null;
      if (t == 0x1045) {
        return utf8.decode(p.sublist(start, start + len), allowMalformed: true);
      }
      // 0x100E is the credential container: look inside it.
      if (t == 0x100E) {
        final inner = wifiSsid(p.sublist(start, start + len));
        if (inner != null) return inner;
      }
      i = start + len;
    }
    return null;
  }

  /// NFC Forum URI Record Type prefix table.
  static const uriPrefixes = [
    '', 'http://www.', 'https://www.', 'http://', 'https://', 'tel:',
    'mailto:', 'ftp://anonymous:anonymous@', 'ftp://ftp.', 'ftps://',
    'sftp://', 'smb://', 'nfs://', 'ftp://', 'dav://', 'news:',
    'telnet://', 'imap:', 'rtsp://', 'urn:', 'pop:', 'sip:', 'sips:',
    'tftp:', 'btspp://', 'btl2cap://', 'btgoep://', 'tcpobex://',
    'irdaobex://', 'file://', 'urn:epc:id:', 'urn:epc:tag:',
    'urn:epc:pat:', 'urn:epc:raw:', 'urn:epc:', 'urn:nfc:',
  ];
}

enum RecordKind { text, uri, phone, email, geo, app, wifi, nfcc, other }

class RecordView {
  const RecordView(this.kind, this.title, this.detail);
  final RecordKind kind;
  final String title;
  final String detail;
}

/// Everything one scan learned about a tag.
class TagSnapshot {
  const TagSnapshot({
    required this.uid,
    required this.techList,
    this.chip,
    this.ndefType,
    this.maxSize,
    this.isWritable,
    this.canMakeReadOnly,
    this.records = const [],
    this.ndefFormatable = false,
  });

  final String uid;

  /// Android's tech list, short names: NfcA, MifareUltralight, Ndef, …
  final List<String> techList;

  /// Best guess at the chip, e.g. "NTAG215".
  final String? chip;

  /// NFC Forum type, e.g. "Type 2".
  final String? ndefType;

  /// Bytes an NDEF message may take on this tag.
  final int? maxSize;
  final bool? isWritable;
  final bool? canMakeReadOnly;
  final List<TagRecord> records;

  /// Not NDEF yet, but can be formatted for NDEF.
  final bool ndefFormatable;

  bool get isNdef => maxSize != null;

  int get usedBytes => records.fold(0, (s, r) => s + r.size);

  /// "NTAG215" from the NDEF capacity, which identifies NTAG21x chips.
  static String? guessChip(
      {required List<String> techList, int? maxSize, String? ndefType}) {
    final ultralight = techList.contains('MifareUltralight');
    if (techList.contains('MifareClassic')) return 'MIFARE Classic';
    if (ultralight && maxSize != null) {
      if (maxSize <= 46) return 'MIFARE Ultralight';
      if (maxSize <= 137) return 'NTAG213';
      if (maxSize <= 492) return 'NTAG215';
      if (maxSize <= 868) return 'NTAG216';
    }
    if (ultralight) return 'MIFARE Ultralight family';
    if (techList.contains('IsoDep')) return 'ISO 14443-4 (Type 4)';
    if (techList.contains('NfcV')) return 'ISO 15693 (Type 5)';
    if (techList.contains('NfcF')) return 'FeliCa (Type 3)';
    return ndefType;
  }

  /// "org.nfcforum.ndef.type2" → "Type 2".
  static String? niceNdefType(String? t) {
    if (t == null || t.isEmpty) return null;
    final m = RegExp(r'type(\d)$').firstMatch(t);
    if (m != null) return 'NFC Forum Type ${m.group(1)}';
    if (t.contains('mifare')) return 'MIFARE Classic NDEF';
    return t;
  }
}
