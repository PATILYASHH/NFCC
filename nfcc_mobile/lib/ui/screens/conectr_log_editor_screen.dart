import 'package:flutter/material.dart';

import '../../models/conectr_log.dart';
import '../../services/conectr_service.dart';
import '../../utils/conectr_templates.dart';
import '../theme/app_theme.dart';
import '../widgets/tag_picker_sheet.dart';

/// Makes or changes a CONECTR log: what one tap sends to XPENC and FITNS.
/// Pops with the [ConectrLog] to save, or null.
class ConectrLogEditorScreen extends StatefulWidget {
  const ConectrLogEditorScreen({
    super.key,
    required this.status,
    this.existing,
    this.template,
  });

  final ConectrStatus status;
  final ConectrLog? existing;
  final LogTemplate? template;

  @override
  State<ConectrLogEditorScreen> createState() => _ConectrLogEditorScreenState();
}

class _ConectrLogEditorScreenState extends State<ConectrLogEditorScreen> {
  static const _emojis = [
    '☕', '🥤', '💧', '🍶', '🍱', '🍕', '🍔', '🥗', '🍌', '🍎', '💪', '🥛',
    '🍫', '🍪', '🚌', '🚕', '⛽', '🅿️', '🛒', '💊', '🎬', '🏋️', '📚', '🏷️',
  ];
  static const _colors = [
    0xFF22D3EE, 0xFF3B82F6, 0xFF8B5CF6, 0xFFEC4899,
    0xFFF59E0B, 0xFF10B981, 0xFFEF4444, 0xFFF97316,
  ];
  static const _cooldowns = [0, 10, 30, 60, 300];

  late final TextEditingController _name;
  late String _emoji;
  late int _color;
  late int _cooldown;
  late List<String> _tags;

  // Expense
  late bool _expenseOn;
  late String _type;
  late final TextEditingController _amount;
  XpencAccount? _account;
  int? _categoryId;
  late final TextEditingController _payee;
  late final TextEditingController _note;

  // Food
  late bool _foodOn;
  late final TextEditingController _foodName;
  late final TextEditingController _kcal;
  late final TextEditingController _protein;
  late final TextEditingController _carbs;
  late final TextEditingController _fat;
  late final TextEditingController _serving;
  String? _meal;

  // Water
  late bool _waterOn;
  late final TextEditingController _water;

  String? _error;

  ConectrStatus get _status => widget.status;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final t = widget.template;
    final log = widget.existing ??
        (t != null
            ? t.toLog(_status, now)
            : ConectrLog(name: '', createdAt: now, updatedAt: now));
    _name = TextEditingController(text: log.name);
    _emoji = log.emoji;
    _color = log.colorValue;
    _cooldown = log.cooldownSec;
    _tags = [...log.tagUids];

    final e = log.expense;
    _expenseOn = e != null || t?.amount != null;
    _type = e?.type ?? 'expense';
    final minor = e?.amountMinor ?? (t?.amount != null ? t!.amount! * 100 : null);
    _amount = TextEditingController(
        text: minor == null
            ? ''
            : (minor % 100 == 0
                ? '${minor ~/ 100}'
                : (minor / 100).toStringAsFixed(2)));
    if (e != null) {
      _account = _status.accounts.where((a) => a.id == e.accountId).firstOrNull ??
          XpencAccount(e.accountId, e.accountName, '', e.currency);
      _categoryId = e.categoryId;
    }
    _payee = TextEditingController(text: e?.payee ?? '');
    _note = TextEditingController(text: e?.note ?? '');

    final f = log.food;
    _foodOn = f != null;
    _foodName = TextEditingController(text: f?.name ?? '');
    _kcal = TextEditingController(text: f == null ? '' : _num(f.kcal));
    _protein = TextEditingController(text: _num(f?.proteinG));
    _carbs = TextEditingController(text: _num(f?.carbsG));
    _fat = TextEditingController(text: _num(f?.fatG));
    _serving = TextEditingController(text: f?.serving ?? '');
    _meal = f?.meal;

    _waterOn = log.waterMl != null;
    _water = TextEditingController(text: '${log.waterMl ?? 250}');
  }

  @override
  void dispose() {
    for (final c in [
      _name, _amount, _payee, _note, _foodName, _kcal, _protein, _carbs,
      _fat, _serving, _water,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _num(double? v) {
    if (v == null) return '';
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  }

  double? _parse(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  String get _currency => _account?.currency ?? _status.currency;

  void _save() {
    final name = _name.text.trim();
    String? fail(String why) {
      setState(() => _error = why);
      return null;
    }

    if (name.isEmpty) {
      fail('Give this log a name, like "Chai".');
      return;
    }
    if (!_expenseOn && !_foodOn && !_waterOn) {
      fail('Turn on at least one of expense, food or water.');
      return;
    }

    ExpensePart? expense;
    if (_expenseOn) {
      final minor = parseAmountMinor(_amount.text);
      if (minor == null) {
        fail('Enter the amount, like 15.');
        return;
      }
      if (_account == null) {
        fail('Pick the XPENC account it comes from.');
        return;
      }
      final cat = _status.categories.where((c) => c.id == _categoryId).firstOrNull;
      if (cat != null && cat.kind != _type) _categoryId = null;
      expense = ExpensePart(
        type: _type,
        amountMinor: minor,
        currency: _account!.currency,
        accountId: _account!.id,
        accountName: _account!.name,
        categoryId: _categoryId,
        categoryName: cat?.kind == _type ? cat?.name : null,
        payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      );
    }

    FoodPart? food;
    if (_foodOn) {
      final kcal = _parse(_kcal);
      if (kcal == null || kcal < 0 || kcal > 5000) {
        fail('Enter the calories (0 to 5000).');
        return;
      }
      final foodName =
          _foodName.text.trim().isEmpty ? name : _foodName.text.trim();
      food = FoodPart(
        name: foodName.length > 80 ? foodName.substring(0, 80) : foodName,
        kcal: kcal,
        proteinG: _parse(_protein),
        carbsG: _parse(_carbs),
        fatG: _parse(_fat),
        serving: _serving.text.trim().isEmpty ? null : _serving.text.trim(),
        meal: _meal,
      );
    }

    int? water;
    if (_waterOn) {
      water = int.tryParse(_water.text.trim());
      if (water == null || water < 10 || water > 5000) {
        fail('Water must be between 10 and 5000 ml.');
        return;
      }
    }

    final now = DateTime.now();
    final base = widget.existing;
    Navigator.pop(
      context,
      ConectrLog(
        id: base?.id,
        name: name.length > 40 ? name.substring(0, 40) : name,
        emoji: _emoji,
        colorValue: _color,
        expense: expense,
        food: food,
        waterMl: water,
        cooldownSec: _cooldown,
        enabled: base?.enabled ?? true,
        tagUids: _tags,
        createdAt: base?.createdAt ?? now,
        updatedAt: now,
        lastFiredAt: base?.lastFiredAt,
      ),
    );
  }

  Future<void> _pickTags() async {
    final res = await TagPickerSheet.show(context,
        initial: _tags, title: 'Tags that fire this log');
    if (res != null) setState(() => _tags = res);
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(_color);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.existing == null ? 'New CONECTR log' : 'Edit log',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentWhite,
                foregroundColor: Colors.black,
                minimumSize: const Size(72, 38),
              ),
              child: const Text('Save',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 48),
        children: [
          _identityCard(accent),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _ErrorBanner(text: _error!),
          ],
          const SizedBox(height: 14),
          _expenseSection(),
          const SizedBox(height: 12),
          _foodSection(),
          const SizedBox(height: 12),
          _waterSection(),
          const SizedBox(height: 12),
          _tapSection(),
          const SizedBox(height: 16),
          const _Footnote(
            'Each tap sends a suggestion. XPENC and FITNS add it only '
            'when you tap Accept there, or on CONECTR\'s notification.',
          ),
        ],
      ),
    );
  }

  // ── Name, emoji, colour ────────────────────────────────────────────────

  Widget _identityCard(Color accent) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: accent.withValues(alpha: 0.4)),
                ),
                child: Text(_emoji, style: const TextStyle(fontSize: 28)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: TextField(
                  controller: _name,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(
                    hintText: 'Name, like Chai',
                    counterText: '',
                    border: InputBorder.none,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _emojis.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final e = _emojis[i];
                final on = e == _emoji;
                return GestureDetector(
                  onTap: () => setState(() => _emoji = e),
                  child: Container(
                    width: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? accent.withValues(alpha: 0.2) : AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: on ? accent : Colors.transparent, width: 1.4),
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 20)),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final c in _colors)
                GestureDetector(
                  onTap: () => setState(() => _color = c),
                  child: Container(
                    width: 26,
                    height: 26,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: c == _color ? Colors.white : Colors.transparent,
                          width: 2),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ── XPENC ──────────────────────────────────────────────────────────────

  Widget _expenseSection() {
    final ready = _status.canLogExpense;
    final cats = _status.categoriesFor(_type);
    final byId = {for (final c in _status.categories) c.id: c};
    String catLabel(XpencCategory c) {
      final parent = c.parent == null ? null : byId[c.parent];
      return parent == null ? c.name : '${parent.name} › ${c.name}';
    }

    return _Section(
      icon: Icons.account_balance_wallet_rounded,
      color: AppColors.accentGreen,
      title: 'Money in XPENC',
      subtitle: 'An expense or income in one account',
      enabled: _expenseOn,
      onChanged: (v) => setState(() => _expenseOn = v),
      warning: ready
          ? null
          : (!_status.available
              ? 'CONECTR isn\'t connected, so accounts can\'t be listed.'
              : !_status.xpencSharing
                  ? 'In XPENC, turn on Settings → CONECTR → "Share with AI apps".'
                  : 'In XPENC, turn on "Suggest entries" for AI apps.'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'expense', label: Text('Expense')),
              ButtonSegment(value: 'income', label: Text('Income')),
            ],
            selected: {_type},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() {
              _type = s.first;
              final c = byId[_categoryId];
              if (c != null && c.kind != _type) _categoryId = null;
            }),
          ),
          const SizedBox(height: 12),
          _Field(
            controller: _amount,
            label: 'Amount',
            prefix: formatMoney(0, _currency).replaceAll('0', ''),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 10),
          _Dropdown<int>(
            label: 'Account',
            value: _account?.id,
            hint: _status.accounts.isEmpty
                ? (_account?.name ?? 'No accounts shared yet')
                : 'Pick an account',
            items: {
              for (final a in _status.accounts)
                a.id: a.type.isEmpty ? a.name : '${a.name}  ·  ${a.type}',
              if (_account != null &&
                  !_status.accounts.any((a) => a.id == _account!.id))
                _account!.id: '${_account!.name} (not in XPENC now)',
            },
            onChanged: (id) => setState(() => _account = _status.accounts
                    .where((a) => a.id == id)
                    .firstOrNull ??
                _account),
          ),
          const SizedBox(height: 10),
          _Dropdown<int>(
            label: 'Category',
            value: cats.any((c) => c.id == _categoryId) ? _categoryId : null,
            hint: cats.isEmpty ? 'No categories shared yet' : 'None',
            items: {for (final c in cats) c.id: catLabel(c)},
            allowNone: true,
            onChanged: (id) => setState(() => _categoryId = id),
          ),
          const SizedBox(height: 10),
          _Field(controller: _payee, label: 'Payee (optional)', maxLength: 80),
          const SizedBox(height: 10),
          _Field(controller: _note, label: 'Note (optional)', maxLength: 300),
        ],
      ),
    );
  }

  // ── FITNS food ─────────────────────────────────────────────────────────

  Widget _foodSection() {
    return _Section(
      icon: Icons.restaurant_rounded,
      color: AppColors.accentOrange,
      title: 'Food in FITNS',
      subtitle: 'Calories and macros for one serving',
      enabled: _foodOn,
      onChanged: (v) => setState(() => _foodOn = v),
      warning: _status.canLogFood
          ? null
          : 'In FITNS, turn on sharing with AI apps (Settings → CONECTR).',
      child: Column(
        children: [
          _Field(
              controller: _foodName,
              label: 'Food (empty: the log\'s name)',
              maxLength: 80),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                  child: _Field(
                      controller: _kcal,
                      label: 'kcal',
                      keyboard: const TextInputType.numberWithOptions(
                          decimal: true))),
              const SizedBox(width: 10),
              Expanded(
                  child: _Field(
                      controller: _serving,
                      label: 'Serving',
                      hint: '1 cup',
                      maxLength: 40)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                  child: _Field(
                      controller: _protein,
                      label: 'Protein g',
                      keyboard: const TextInputType.numberWithOptions(
                          decimal: true))),
              const SizedBox(width: 8),
              Expanded(
                  child: _Field(
                      controller: _carbs,
                      label: 'Carbs g',
                      keyboard: const TextInputType.numberWithOptions(
                          decimal: true))),
              const SizedBox(width: 8),
              Expanded(
                  child: _Field(
                      controller: _fat,
                      label: 'Fat g',
                      keyboard: const TextInputType.numberWithOptions(
                          decimal: true))),
            ],
          ),
          const SizedBox(height: 10),
          _Dropdown<String>(
            label: 'Meal',
            value: _meal,
            hint: 'By the time of the tap',
            allowNone: true,
            items: {
              for (final m in FoodPart.meals)
                m: '${m[0].toUpperCase()}${m.substring(1)}',
            },
            onChanged: (m) => setState(() => _meal = m),
          ),
        ],
      ),
    );
  }

  // ── FITNS water ────────────────────────────────────────────────────────

  Widget _waterSection() {
    return _Section(
      icon: Icons.water_drop_rounded,
      color: AppColors.accentCyan,
      title: 'Water in FITNS',
      subtitle: 'A glass is about 250 ml',
      enabled: _waterOn,
      onChanged: (v) => setState(() => _waterOn = v),
      warning: _status.canLogFood
          ? null
          : 'In FITNS, turn on sharing with AI apps (Settings → CONECTR).',
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: _Field(
                controller: _water,
                label: 'ml',
                keyboard: TextInputType.number),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              spacing: 6,
              children: [
                for (final ml in [150, 250, 500, 1000])
                  ChoiceChip(
                    label: Text('$ml'),
                    selected: _water.text == '$ml',
                    onSelected: (_) => setState(() => _water.text = '$ml'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Tags and cooldown ──────────────────────────────────────────────────

  Widget _tapSection() {
    String label(int s) => s == 0
        ? 'Off'
        : s < 60
            ? '${s}s'
            : '${s ~/ 60} min';
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.nfc_rounded, size: 20, color: AppColors.nfcGlow),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Tags',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              TextButton(
                onPressed: _pickTags,
                child: Text(_tags.isEmpty
                    ? 'Pair tags'
                    : '${_tags.length} paired · change'),
              ),
            ],
          ),
          const Text(
            'Or save first and use "Write tag": one tap writes and pairs it.',
            style: TextStyle(color: AppColors.textTertiary, fontSize: 12),
          ),
          const SizedBox(height: 14),
          const Text('Double-tap guard',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text(
            'Taps within this time count once, so a tag brushed twice '
            'doesn\'t log twice.',
            style: TextStyle(color: AppColors.textTertiary, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final s in _cooldowns)
                ChoiceChip(
                  label: Text(label(s)),
                  selected: _cooldown == s,
                  onSelected: (_) => setState(() => _cooldown = s),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Small building blocks ────────────────────────────────────────────────

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      );
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onChanged,
    required this.child,
    this.warning,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final Widget child;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: enabled ? color.withValues(alpha: 0.45) : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(subtitle,
                        style: const TextStyle(
                            color: AppColors.textTertiary, fontSize: 12)),
                  ],
                ),
              ),
              Switch(
                value: enabled,
                activeThumbColor: color,
                onChanged: onChanged,
              ),
            ],
          ),
          if (enabled) ...[
            if (warning != null) ...[
              const SizedBox(height: 10),
              _ErrorBanner(text: warning!, soft: true),
            ],
            const SizedBox(height: 14),
            child,
          ],
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.hint,
    this.prefix,
    this.keyboard,
    this.maxLength,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? prefix;
  final TextInputType? keyboard;
  final int? maxLength;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: keyboard,
        maxLength: maxLength,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixText: prefix,
          counterText: '',
          isDense: true,
          filled: true,
          fillColor: AppColors.surfaceHigh,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      );
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    required this.hint,
    this.allowNone = false,
  });

  final String label;
  final T? value;
  final Map<T, String> items;
  final ValueChanged<T?> onChanged;
  final String hint;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T?>(
      // Rebuilt when the choice changes from outside (Expense → Income).
      key: ValueKey('$label|$value|${items.length}'),
      initialValue: items.containsKey(value) ? value : null,
      isExpanded: true,
      dropdownColor: AppColors.surfaceHigh,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: AppColors.surfaceHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      hint: Text(hint, style: const TextStyle(color: AppColors.textTertiary)),
      items: [
        if (allowNone)
          DropdownMenuItem<T?>(value: null, child: Text(hint)),
        for (final e in items.entries)
          DropdownMenuItem<T?>(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: items.isEmpty ? null : onChanged,
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.text, this.soft = false});
  final String text;
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final c = soft ? AppColors.warning : AppColors.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(soft ? Icons.info_outline_rounded : Icons.error_outline_rounded,
              size: 16, color: c),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(color: c, fontSize: 12.5, height: 1.35)),
          ),
        ],
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
            color: AppColors.textTertiary, fontSize: 12, height: 1.45),
      );
}
