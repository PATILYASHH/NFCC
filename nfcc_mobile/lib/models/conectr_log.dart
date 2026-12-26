import 'dart:convert';

/// A tag that logs into ExoSynk's offline apps through CONECTR: an expense
/// (or income) in XPENC, food in FITNS, water in FITNS — any mix of the
/// three, so one "Chai" sticker can log ₹15 and 100 kcal in one tap.
///
/// Each part becomes a suggestion that XPENC or FITNS shows and applies only
/// when the user accepts it there. See `services/conectr_service.dart`.
class ConectrLog {
  final int? id;
  final String name;

  /// One emoji shown on the card, e.g. ☕.
  final String emoji;
  final int colorValue;
  final ExpensePart? expense;
  final FoodPart? food;

  /// Water for FITNS, in ml; null for none.
  final int? waterMl;

  /// Taps of the same tag within this many seconds count once, so a
  /// sticker brushed twice doesn't log twice.
  final int cooldownSec;
  final bool enabled;
  final List<String> tagUids;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// When this log last went to CONECTR (for the cooldown and the card).
  final DateTime? lastFiredAt;

  const ConectrLog({
    this.id,
    required this.name,
    this.emoji = '🏷️',
    this.colorValue = 0xFF22D3EE,
    this.expense,
    this.food,
    this.waterMl,
    this.cooldownSec = 30,
    this.enabled = true,
    this.tagUids = const [],
    required this.createdAt,
    required this.updatedAt,
    this.lastFiredAt,
  });

  /// At least one thing to log.
  bool get hasParts => expense != null || food != null || waterMl != null;

  /// "₹15 · 100 kcal · 250 ml"
  String describe() => [
        if (expense != null) expense!.short(),
        if (food != null) food!.short(),
        if (waterMl != null) '$waterMl ml water',
      ].join(' · ');

  /// Within [cooldownSec] of the last fire, at [now].
  bool coolingDown(DateTime now) =>
      lastFiredAt != null &&
      cooldownSec > 0 &&
      now.difference(lastFiredAt!).inSeconds < cooldownSec;

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'emoji': emoji,
        'color_value': colorValue,
        'config_json': jsonEncode({
          if (expense != null) 'expense': expense!.toJson(),
          if (food != null) 'food': food!.toJson(),
          if (waterMl != null) 'waterMl': waterMl,
        }),
        'cooldown_sec': cooldownSec,
        'enabled': enabled ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'last_fired_at': lastFiredAt?.toIso8601String(),
      };

  factory ConectrLog.fromMap(Map<String, dynamic> m,
      {List<String> tagUids = const []}) {
    Map<String, dynamic> config = const {};
    try {
      final decoded = jsonDecode(m['config_json'] as String? ?? '{}');
      if (decoded is Map<String, dynamic>) config = decoded;
    } on FormatException {
      // A broken row logs nothing rather than crashing the list.
    }
    return ConectrLog(
      id: m['id'] as int?,
      name: m['name'] as String,
      emoji: (m['emoji'] as String?) ?? '🏷️',
      colorValue: (m['color_value'] as int?) ?? 0xFF22D3EE,
      expense: config['expense'] is Map<String, dynamic>
          ? ExpensePart.fromJson(config['expense'] as Map<String, dynamic>)
          : null,
      food: config['food'] is Map<String, dynamic>
          ? FoodPart.fromJson(config['food'] as Map<String, dynamic>)
          : null,
      waterMl: (config['waterMl'] as num?)?.toInt(),
      cooldownSec: (m['cooldown_sec'] as int?) ?? 30,
      enabled: (m['enabled'] as int? ?? 1) == 1,
      tagUids: tagUids,
      createdAt: DateTime.parse(m['created_at'] as String),
      updatedAt: DateTime.parse(m['updated_at'] as String),
      lastFiredAt: m['last_fired_at'] == null
          ? null
          : DateTime.tryParse(m['last_fired_at'] as String),
    );
  }

  ConectrLog copyWith({
    int? id,
    String? name,
    String? emoji,
    int? colorValue,
    ExpensePart? expense,
    bool clearExpense = false,
    FoodPart? food,
    bool clearFood = false,
    int? waterMl,
    bool clearWater = false,
    int? cooldownSec,
    bool? enabled,
    List<String>? tagUids,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastFiredAt,
  }) =>
      ConectrLog(
        id: id ?? this.id,
        name: name ?? this.name,
        emoji: emoji ?? this.emoji,
        colorValue: colorValue ?? this.colorValue,
        expense: clearExpense ? null : (expense ?? this.expense),
        food: clearFood ? null : (food ?? this.food),
        waterMl: clearWater ? null : (waterMl ?? this.waterMl),
        cooldownSec: cooldownSec ?? this.cooldownSec,
        enabled: enabled ?? this.enabled,
        tagUids: tagUids ?? this.tagUids,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        lastFiredAt: lastFiredAt ?? this.lastFiredAt,
      );
}

/// An XPENC transaction: an expense or an income in one account.
class ExpensePart {
  /// `expense` or `income`.
  final String type;

  /// In minor units (paise, cents): ₹15 is 1500.
  final int amountMinor;
  final String currency;
  final int accountId;

  /// Shown in NFCC; XPENC goes by [accountId].
  final String accountName;
  final int? categoryId;
  final String? categoryName;
  final String? payee;
  final String? note;

  const ExpensePart({
    this.type = 'expense',
    required this.amountMinor,
    this.currency = 'INR',
    required this.accountId,
    required this.accountName,
    this.categoryId,
    this.categoryName,
    this.payee,
    this.note,
  });

  bool get isIncome => type == 'income';

  String short() => '${isIncome ? '+' : ''}${formatMoney(amountMinor, currency)}';

  /// What XPENC's `add_transaction` takes, for [day] (YYYY-MM-DD).
  Map<String, dynamic> payload(String day) => {
        'type': type,
        'amount': amountMinor,
        'date': day,
        'accountId': accountId,
        if (categoryId != null) 'categoryId': categoryId,
        if (payee != null && payee!.trim().isNotEmpty) 'payee': payee!.trim(),
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };

  Map<String, dynamic> toJson() => {
        'type': type,
        'amountMinor': amountMinor,
        'currency': currency,
        'accountId': accountId,
        'accountName': accountName,
        if (categoryId != null) 'categoryId': categoryId,
        if (categoryName != null) 'categoryName': categoryName,
        if (payee != null) 'payee': payee,
        if (note != null) 'note': note,
      };

  factory ExpensePart.fromJson(Map<String, dynamic> j) => ExpensePart(
        type: j['type'] == 'income' ? 'income' : 'expense',
        amountMinor: (j['amountMinor'] as num).toInt(),
        currency: (j['currency'] as String?) ?? 'INR',
        accountId: (j['accountId'] as num).toInt(),
        accountName: (j['accountName'] as String?) ?? 'Account',
        categoryId: (j['categoryId'] as num?)?.toInt(),
        categoryName: j['categoryName'] as String?,
        payee: j['payee'] as String?,
        note: j['note'] as String?,
      );
}

/// Food for FITNS's log.
class FoodPart {
  final String name;
  final double kcal;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;

  /// "1 cup", "150 g".
  final String? serving;

  /// breakfast, lunch, dinner or snacks; null lets FITNS go by the time.
  final String? meal;

  const FoodPart({
    required this.name,
    required this.kcal,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.serving,
    this.meal,
  });

  static const meals = ['breakfast', 'lunch', 'dinner', 'snacks'];

  String short() => '${kcal.round()} kcal';

  /// What FITNS's `add_food` takes.
  Map<String, dynamic> payload() => {
        'name': name.trim(),
        'kcal': kcal,
        if (proteinG != null) 'proteinG': proteinG,
        if (carbsG != null) 'carbsG': carbsG,
        if (fatG != null) 'fatG': fatG,
        if (serving != null && serving!.trim().isNotEmpty)
          'serving': serving!.trim(),
        if (meal != null) 'meal': meal,
      };

  Map<String, dynamic> toJson() => {
        'name': name,
        'kcal': kcal,
        if (proteinG != null) 'proteinG': proteinG,
        if (carbsG != null) 'carbsG': carbsG,
        if (fatG != null) 'fatG': fatG,
        if (serving != null) 'serving': serving,
        if (meal != null) 'meal': meal,
      };

  factory FoodPart.fromJson(Map<String, dynamic> j) => FoodPart(
        name: (j['name'] as String?) ?? 'Food',
        kcal: (j['kcal'] as num?)?.toDouble() ?? 0,
        proteinG: (j['proteinG'] as num?)?.toDouble(),
        carbsG: (j['carbsG'] as num?)?.toDouble(),
        fatG: (j['fatG'] as num?)?.toDouble(),
        serving: j['serving'] as String?,
        meal: meals.contains(j['meal']) ? j['meal'] as String : null,
      );
}

/// ₹1,500 / $12.50 — Indian grouping for INR, as XPENC shows it.
String formatMoney(int minor, String currency) {
  final symbol = switch (currency) {
    'INR' => '₹',
    'USD' => r'$',
    'EUR' => '€',
    'GBP' => '£',
    _ => '$currency ',
  };
  final negative = minor < 0;
  final abs = minor.abs();
  final whole = abs ~/ 100;
  final cents = abs % 100;
  final digits = whole.toString();
  String grouped;
  if (currency == 'INR' && digits.length > 3) {
    final last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  } else {
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    grouped = buf.toString();
  }
  final frac = cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}$symbol$grouped$frac';
}

/// Parses "15", "15.5", "1,200" into minor units; null when it isn't a
/// positive amount.
int? parseAmountMinor(String text) {
  final t = text.replaceAll(',', '').replaceAll('₹', '').trim();
  final v = double.tryParse(t);
  if (v == null || v <= 0 || v > 1e9) return null;
  return (v * 100).round();
}
