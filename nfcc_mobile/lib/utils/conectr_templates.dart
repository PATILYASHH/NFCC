import '../models/conectr_log.dart';
import '../services/conectr_service.dart';

/// Ready-made CONECTR logs for the everyday stickers people actually make.
/// Calories are typical values for one serving, to be adjusted in the
/// editor; amounts are a starting point in the user's own currency.
class LogTemplate {
  const LogTemplate({
    required this.name,
    required this.emoji,
    required this.colorValue,
    this.amount,
    this.categoryHints = const [],
    this.food,
    this.waterMl,
  });

  final String name;
  final String emoji;
  final int colorValue;

  /// In whole units of the currency (₹15); null for no expense.
  final int? amount;

  /// XPENC category names to try, best first.
  final List<String> categoryHints;
  final FoodPart? food;
  final int? waterMl;

  static const all = <LogTemplate>[
    LogTemplate(
      name: 'Chai',
      emoji: '☕',
      colorValue: 0xFFF59E0B,
      amount: 15,
      categoryHints: ['tea', 'chai', 'snacks', 'food'],
      food: FoodPart(
          name: 'Chai',
          kcal: 100,
          proteinG: 3,
          carbsG: 14,
          fatG: 3.5,
          serving: '1 cup'),
    ),
    LogTemplate(
      name: 'Coffee',
      emoji: '🥤',
      colorValue: 0xFFB45309,
      amount: 30,
      categoryHints: ['coffee', 'cafe', 'snacks', 'food'],
      food: FoodPart(
          name: 'Coffee with milk',
          kcal: 90,
          proteinG: 3,
          carbsG: 11,
          fatG: 3.5,
          serving: '1 cup'),
    ),
    LogTemplate(
      name: 'Water',
      emoji: '💧',
      colorValue: 0xFF22D3EE,
      waterMl: 250,
    ),
    LogTemplate(
      name: 'Bottle',
      emoji: '🍶',
      colorValue: 0xFF3B82F6,
      waterMl: 500,
    ),
    LogTemplate(
      name: 'Lunch thali',
      emoji: '🍱',
      colorValue: 0xFF10B981,
      amount: 120,
      categoryHints: ['lunch', 'mess', 'meals', 'food'],
      food: FoodPart(
          name: 'Veg thali',
          kcal: 650,
          proteinG: 18,
          carbsG: 95,
          fatG: 20,
          serving: '1 plate',
          meal: 'lunch'),
    ),
    LogTemplate(
      name: 'Protein shake',
      emoji: '💪',
      colorValue: 0xFF8B5CF6,
      food: FoodPart(
          name: 'Whey protein shake',
          kcal: 120,
          proteinG: 24,
          carbsG: 3,
          fatG: 1.5,
          serving: '1 scoop'),
    ),
    LogTemplate(
      name: 'Banana',
      emoji: '🍌',
      colorValue: 0xFFFACC15,
      food: FoodPart(
          name: 'Banana',
          kcal: 105,
          proteinG: 1.3,
          carbsG: 27,
          fatG: 0.4,
          serving: '1 medium'),
    ),
    LogTemplate(
      name: 'Bus ticket',
      emoji: '🚌',
      colorValue: 0xFFEC4899,
      amount: 20,
      categoryHints: ['bus', 'transport', 'travel', 'commute'],
    ),
    LogTemplate(
      name: 'Fuel',
      emoji: '⛽',
      colorValue: 0xFFEF4444,
      amount: 200,
      categoryHints: ['fuel', 'petrol', 'vehicle', 'transport'],
    ),
  ];

  /// What the template adds up to, for its chip: "₹15 · 100 kcal".
  String describe(String currency) => [
        if (amount != null) formatMoney(amount! * 100, currency),
        if (food != null) '${food!.kcal.round()} kcal',
        if (waterMl != null) '$waterMl ml',
      ].join(' · ');

  /// A log made from this template, using what CONECTR knows of XPENC:
  /// the first account, and the best matching expense category.
  ConectrLog toLog(ConectrStatus status, DateTime now) {
    ExpensePart? expense;
    if (amount != null && status.accounts.isNotEmpty) {
      final account = status.accounts.first;
      final category = bestCategory(status, categoryHints);
      expense = ExpensePart(
        amountMinor: amount! * 100,
        currency: account.currency,
        accountId: account.id,
        accountName: account.name,
        categoryId: category?.id,
        categoryName: category?.name,
        payee: null,
      );
    }
    return ConectrLog(
      name: name,
      emoji: emoji,
      colorValue: colorValue,
      expense: expense,
      food: food,
      waterMl: waterMl,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// The expense category whose name best matches [hints], or null.
  static XpencCategory? bestCategory(
      ConectrStatus status, List<String> hints) {
    final cats = status.categoriesFor('expense');
    for (final hint in hints) {
      for (final c in cats) {
        if (c.name.toLowerCase() == hint) return c;
      }
      for (final c in cats) {
        if (c.name.toLowerCase().contains(hint)) return c;
      }
    }
    return null;
  }
}
