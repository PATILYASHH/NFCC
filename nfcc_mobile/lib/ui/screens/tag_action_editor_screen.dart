import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/action_item.dart';
import '../../models/automation.dart';
import '../../models/condition_branch.dart';
import '../../services/database_service.dart';
import '../../services/nfc_service.dart';
import '../theme/app_theme.dart';
import 'action_picker_screen.dart';
import 'condition_picker_screen.dart';
import 'tag_toolkit_screen.dart' show showScanDialog, snack;

/// One tag, one list of actions: tap the tag and they all run, in order.
/// Schedules (time / day IF-ELSE) moved to PLANR in 1.7.
class TagActionEditorScreen extends StatefulWidget {
  final Automation? automation;
  const TagActionEditorScreen({super.key, this.automation});

  @override
  State<TagActionEditorScreen> createState() => _TagActionEditorScreenState();
}

class _TagActionEditorScreenState extends State<TagActionEditorScreen> {
  late final TextEditingController _name =
      TextEditingController(text: widget.automation?.name ?? '');
  late List<ActionItem> _actions = [...?widget.automation?.tapActions];
  late final bool _hadSchedule = widget.automation?.hasSchedule ?? false;
  bool _saving = false;

  bool get _isNew => widget.automation?.id == null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _addAction() async {
    final a = await Navigator.push<ActionItem>(
        context, MaterialPageRoute(builder: (_) => const ActionPickerScreen()));
    if (a == null) return;
    setState(() => _actions = [..._actions, a]);
  }

  Future<void> _addOnlyIf(int i) async {
    final cond = await Navigator.push<SubCondition>(context,
        MaterialPageRoute(builder: (_) => const ConditionPickerScreen()));
    if (cond == null || !mounted) return;
    final wantElse = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        title: const Text('Something else otherwise?'),
        content: const Text('Pick an action to run when this one is skipped.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No, just skip')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Pick one')),
        ],
      ),
    );
    ActionItem? other;
    if (wantElse == true && mounted) {
      other = await Navigator.push<ActionItem>(context,
          MaterialPageRoute(builder: (_) => const ActionPickerScreen()));
    }
    setState(() {
      final list = [..._actions];
      list[i] = list[i].copyWith(
          onlyIf: cond, elseActions: other == null ? const [] : [other]);
      _actions = list;
    });
  }

  void _clearOnlyIf(int i) {
    final a = _actions[i];
    setState(() {
      final list = [..._actions];
      list[i] = ActionItem(
        id: a.id,
        conditionBranchId: a.conditionBranchId,
        orderIndex: a.orderIndex,
        target: a.target,
        actionType: a.actionType,
        params: a.params,
        delayMs: a.delayMs,
      );
      _actions = list;
    });
  }

  /// Saves and returns the stored tag action, or null if it couldn't.
  Future<Automation?> _persist() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      snack(context, 'Give it a name first', ok: false);
      return null;
    }
    if (_actions.isEmpty) {
      snack(context, 'Add at least one action', ok: false);
      return null;
    }
    setState(() => _saving = true);
    try {
      final db = context.read<DatabaseService>();
      final now = DateTime.now();
      final branches = [
        ConditionBranch(
          orderIndex: 0,
          type: ConditionType.always,
          actions: [
            for (var i = 0; i < _actions.length; i++)
              _actions[i].copyWith(orderIndex: i),
          ],
        ),
      ];
      if (_isNew) {
        final id = await db.insertAutomation(Automation(
            name: name, branches: branches, createdAt: now, updatedAt: now));
        return await db.getAutomationById(id);
      }
      final updated = widget.automation!
          .copyWith(name: name, branches: branches, updatedAt: now);
      await db.updateAutomation(updated);
      return await db.getAutomationById(updated.id!);
    } catch (e) {
      if (mounted) snack(context, 'Couldn\'t save: $e', ok: false);
      return null;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (await _persist() != null && mounted) Navigator.pop(context);
  }

  Future<void> _saveAndWrite() async {
    if (_saving) return;
    final saved = await _persist();
    if (saved?.id == null || !mounted) return;
    final nfc = context.read<NfcService>();
    if (!await nfc.isAvailable()) {
      if (mounted) snack(context, 'Saved. NFC is off, so write it later.', ok: false);
      return;
    }
    if (!mounted) return;
    final close = showScanDialog(context, nfc,
        icon: Icons.nfc_rounded,
        title: 'Hold the tag to write',
        subtitle: 'Tapping it will run "${saved!.name}"');
    await nfc.startWriteSession(
      data: 'NFCC:${saved.id}',
      onResult: (success, msg) {
        close();
        if (!mounted) return;
        snack(context, success ? 'Written. Tap it to try.' : msg, ok: success);
        if (success) Navigator.pop(context);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(_isNew ? 'New tag action' : 'Tag action',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(16),
            ),
            child: TextField(
              controller: _name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                hintText: 'Name, like Desk mode',
                hintStyle: TextStyle(
                    color: AppColors.textTertiary, fontWeight: FontWeight.w400),
                border: InputBorder.none,
              ),
            ),
          ),
          if (_hadSchedule) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.3)),
              ),
              child: const Text(
                'This was a scheduled routine. Schedules live in PLANR now, '
                'so when you save, the tag runs the actions below on every '
                'tap. Until then it keeps its old schedule.',
                style: TextStyle(
                    color: AppColors.warning, fontSize: 12.5, height: 1.45),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              const Icon(Icons.nfc_rounded, size: 18, color: AppColors.nfcGlow),
              const SizedBox(width: 8),
              const Text('When the tag is tapped',
                  style: TextStyle(
                      color: AppColors.nfcGlow,
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
              const Spacer(),
              if (_actions.length > 1)
                const Text('Hold and drag to reorder',
                    style: TextStyle(
                        color: AppColors.textTertiary, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 10),
          if (_actions.isEmpty)
            _AddButton(
                label: 'Add what the tag does',
                onTap: _addAction,
                big: true)
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: _actions.length,
              onReorderItem: (from, to) => setState(() {
                final list = [..._actions];
                list.insert(to, list.removeAt(from));
                _actions = list;
              }),
              itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
                key: ObjectKey(_actions[i]),
                index: i,
                child: _ActionTile(
                  step: i + 1,
                  action: _actions[i],
                  onOnlyIf: () => _addOnlyIf(i),
                  onClearOnlyIf: () => _clearOnlyIf(i),
                  onRemove: () => setState(
                      () => _actions = [..._actions]..removeAt(i)),
                ),
              ),
            ),
          if (_actions.isNotEmpty) ...[
            const SizedBox(height: 4),
            _AddButton(label: 'Add another action', onTap: _addAction),
          ],
          const SizedBox(height: 18),
          const Text(
            'Phone actions run on this phone. PC actions go to your paired '
            'computer. Use "only if" to run an action just on a Wi-Fi '
            'network or Bluetooth device.',
            style: TextStyle(
                color: AppColors.textTertiary, fontSize: 12, height: 1.45),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _saveAndWrite,
            icon: const Icon(Icons.nfc_rounded),
            label: const Text('Save and write to a tag'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accentWhite,
              foregroundColor: Colors.black,
              minimumSize: const Size(0, 52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.step,
    required this.action,
    required this.onOnlyIf,
    required this.onClearOnlyIf,
    required this.onRemove,
  });
  final int step;
  final ActionItem action;
  final VoidCallback onOnlyIf;
  final VoidCallback onClearOnlyIf;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final isPhone = action.target == ActionTarget.phone;
    final color = isPhone ? AppColors.accentCyan : AppColors.accentOrange;
    final param =
        action.params.isNotEmpty ? action.params.values.first.toString() : '';
    final cond = action.onlyIf;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: cond != null
                ? AppColors.warning.withValues(alpha: 0.3)
                : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                    isPhone
                        ? Icons.phone_android_rounded
                        : Icons.desktop_windows_rounded,
                    size: 18,
                    color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$step. ${action.displayName}',
                        style: const TextStyle(fontSize: 14)),
                    if (param.isNotEmpty)
                      Text(param,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.textTertiary, fontSize: 12)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Only if…',
                onPressed: onOnlyIf,
                icon: Icon(
                    cond != null ? Icons.rule_rounded : Icons.add_task_rounded,
                    size: 18,
                    color: cond != null
                        ? AppColors.warning
                        : AppColors.textTertiary),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: onRemove,
                icon: const Icon(Icons.close_rounded,
                    size: 18, color: AppColors.textTertiary),
              ),
            ],
          ),
          if (cond != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(46, 2, 8, 0),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  Text('only if ${cond.label}',
                      style: const TextStyle(
                          color: AppColors.warning, fontSize: 11.5)),
                  if (action.elseActions.isNotEmpty)
                    Text(
                        'otherwise ${action.elseActions.map((e) => e.displayName).join(', ')}',
                        style: const TextStyle(
                            color: AppColors.textTertiary, fontSize: 11.5)),
                  GestureDetector(
                    onTap: onClearOnlyIf,
                    child: const Icon(Icons.close_rounded,
                        size: 14, color: AppColors.warning),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.label, required this.onTap, this.big = false});
  final String label;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: big ? 22 : 12),
            decoration: BoxDecoration(
              color: big ? AppColors.surfaceElevated : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: AppColors.nfcGlow.withValues(alpha: big ? 0.25 : 0.12)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.add_rounded, size: 18, color: AppColors.nfcGlow),
                const SizedBox(width: 6),
                Text(label,
                    style: const TextStyle(
                        color: AppColors.nfcGlow,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      );
}
