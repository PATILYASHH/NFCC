import 'dart:convert';

import 'tag_record.dart';

/// A tag's contents kept in NFCC: read from a tag, or put together by
/// hand, ready to write to any number of tags.
class SavedTag {
  const SavedTag({
    this.id,
    required this.name,
    required this.records,
    this.sourceUid,
    this.chip,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String name;
  final List<TagRecord> records;

  /// The tag it was read from, if any.
  final String? sourceUid;
  final String? chip;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get size => records.fold(0, (s, r) => s + r.size);

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'records_json': jsonEncode([for (final r in records) r.toJson()]),
        'source_uid': sourceUid,
        'chip': chip,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory SavedTag.fromMap(Map<String, dynamic> m) {
    var records = <TagRecord>[];
    try {
      final list = jsonDecode(m['records_json'] as String? ?? '[]');
      if (list is List) {
        records = [
          for (final r in list.whereType<Map<String, dynamic>>())
            TagRecord.fromJson(r),
        ];
      }
    } on FormatException {
      // Unreadable: shown empty rather than crashing the list.
    }
    return SavedTag(
      id: m['id'] as int?,
      name: m['name'] as String,
      records: records,
      sourceUid: m['source_uid'] as String?,
      chip: m['chip'] as String?,
      createdAt: DateTime.parse(m['created_at'] as String),
      updatedAt: DateTime.parse(m['updated_at'] as String),
    );
  }

  SavedTag copyWith({int? id, String? name, List<TagRecord>? records, DateTime? updatedAt}) =>
      SavedTag(
        id: id ?? this.id,
        name: name ?? this.name,
        records: records ?? this.records,
        sourceUid: sourceUid,
        chip: chip,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
