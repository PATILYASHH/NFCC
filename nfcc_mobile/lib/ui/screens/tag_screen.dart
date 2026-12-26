import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/action_item.dart';
import '../../models/automation.dart';
import '../../models/conectr_log.dart';
import '../../models/nfc_tag.dart';
import '../../services/database_service.dart';
import '../../services/planr_service.dart';
import '../../services/silent_executor.dart';
import '../theme/app_theme.dart';
import 'action_picker_screen.dart';
import 'conectr_logs_screen.dart';
import 'scan_history_screen.dart';
import 'tag_toolkit_screen.dart' show askText, snack;

/// What one tag does when it's tapped. Three things, all optional:
/// tell PLANR (which runs the routine you set there), send CONECTR logs,
/// and run one action on this phone or your PC.
class TagScreen extends StatefulWidget {
  const TagScreen({super.key, required this.tag});
  final NfcTag tag;

  @override
  State<TagScreen> createState() => _TagScreenState();
}

class _TagScreenState extends State<TagScreen> {
  late NfcTag _tag = widget.tag;
  bool _toPlanr = false;
  bool _planrInstalled = true;
  ActionItem? _action;
  List<ConectrLog> _logs = [];
  bool _loading = true;

  String get _name => _tag.nickname ?? 'Tag ${_tag.uid}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<DatabaseService>();
    final toPlanr = await db.tagSendsToPlanr(_tag.uid);
    final installed = await const PlanrService().installed();
    final auto = await db.getTagAutomation(_tag.uid);
    final logs = await db.getConectrLogsForTagUid(_tag.uid);
    if (!mounted) return;
    setState(() {
      _toPlanr = toPlanr;
      _planrInstalled = installed;
      _action = auto?.tapActions.firstOrNull;
      _logs = logs;
      _loading = false;
    });
  }

  Future<void> _rename() async {
    final name = await askText(context, title: 'Name this tag', hint: 'Desk, Car, Kitchen…');
    if (name == null || !mounted) return;
    final db = context.read<DatabaseService>();
    final updated = _tag.copyWith(nickname: name);
    await db.updateTag(updated);
    if (_action != null) await db.setTagAction(_tag.uid, name, _action);
    setState(() => _tag = updated);
  }

  Future<void> _setPlanr(bool on) async {
    await context.read<DatabaseService>().setTagSendsToPlanr(_tag.uid, on);
    setState(() => _toPlanr = on);
  }

  Future<void> _pickAction() async {
    final a = await Navigator.push<ActionItem>(
        context, MaterialPageRoute(builder: (_) => const ActionPickerScreen()));
    if (a == null || !mounted) return;
    await context.read<DatabaseService>().setTagAction(_tag.uid, _name, a);
    setState(() => _action = a);
  }

  Future<void> _clearAction() async {
    await context.read<DatabaseService>().setTagAction(_tag.uid, _name, null);
    setState(() => _action = null);
  }

  Future<void> _test() async {
    final db = context.read<DatabaseService>();
    await context.read<SilentExecutor>().onTagDetected(_tag.uid, null);
    final scans = await db.getScansForTag(_tag.uid);
    if (!mounted) return;
    final last = scans.isEmpty ? null : scans.first;
    if (last == null || last.errorMessage == 'No automation') {
      snack(context, 'Nothing is set up on this tag yet', ok: false);
    } else {
      snack(context,
          last.success ? (last.branchMatched ?? 'Done') : 'Didn\'t work: ${last.errorMessage}',
          ok: last.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(_name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
              tooltip: 'Rename',
              onPressed: _rename,
              icon: const Icon(Icons.edit_rounded, size: 20)),
          IconButton(
              tooltip: 'Tap history',
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) =>
                          ScanHistoryScreen(tagUid: _tag.uid, title: _name))),
              icon: const Icon(Icons.history_rounded, size: 20)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.nfcGlow))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
              children: [
                Text('UID ${_tag.uid} · tapped ${_tag.scanCount} times',
                    style: const TextStyle(
                        color: AppColors.textTertiary, fontSize: 12)),
                const SizedBox(height: 16),
                const _Label('WHEN YOU TAP IT'),
                _Card(
                  color: AppColors.accentPurple,
                  icon: Icons.event_note_rounded,
                  title: 'Tell PLANR',
                  subtitle: !_planrInstalled
                      ? 'Install PLANR to run routines from this tag'
                      : _toPlanr
                          ? 'PLANR runs the routine you set for this tag'
                          : 'Run a PLANR routine, like a timer or Do Not Disturb',
                  trailing: Switch.adaptive(
                    value: _toPlanr,
                    activeTrackColor: AppColors.accentPurple,
                    onChanged: _planrInstalled || _toPlanr ? _setPlanr : null,
                  ),
                ),
                if (_toPlanr && _planrInstalled)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 6, 8, 2),
                    child: Text(
                      'In PLANR, add a routine that starts "When a tag is '
                      'tapped" and pick this tag.',
                      style: TextStyle(
                          color: AppColors.textTertiary, fontSize: 12, height: 1.4),
                    ),
                  ),
                const SizedBox(height: 10),
                _Card(
                  color: AppColors.accentOrange,
                  icon: _action?.target == ActionTarget.pc
                      ? Icons.desktop_windows_rounded
                      : Icons.phone_android_rounded,
                  title: _action?.displayName ?? 'Run an action',
                  subtitle: _action == null
                      ? 'One action on this phone or your PC'
                      : (_action!.target == ActionTarget.pc ? 'On your PC' : 'On this phone') +
                          (_action!.params.isEmpty
                              ? ''
                              : ' · ${_action!.params.values.first}'),
                  onTap: _pickAction,
                  trailing: _action == null
                      ? const Icon(Icons.add_rounded, color: AppColors.textTertiary)
                      : IconButton(
                          tooltip: 'Remove',
                          onPressed: _clearAction,
                          icon: const Icon(Icons.close_rounded,
                              size: 18, color: AppColors.textTertiary)),
                ),
                const SizedBox(height: 10),
                _Card(
                  color: AppColors.accentGreen,
                  icon: Icons.receipt_long_rounded,
                  title: _logs.isEmpty
                      ? 'Log to XPENC or FITNS'
                      : _logs.map((l) => l.name).join(', '),
                  subtitle: _logs.isEmpty
                      ? 'Through CONECTR, like ₹15 chai or a glass of water'
                      : '${_logs.length} CONECTR ${_logs.length == 1 ? 'log' : 'logs'}',
                  onTap: () async {
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const ConectrLogsScreen()));
                    _load();
                  },
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: AppColors.textTertiary),
                ),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _test,
                  icon: const Icon(Icons.touch_app_rounded),
                  label: const Text('Test it without the tag'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                ),
              ],
            ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(text,
            style: const TextStyle(
                color: AppColors.textTertiary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1)),
      );
}

class _Card extends StatelessWidget {
  const _Card({
    required this.color,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });
  final Color color;
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: color.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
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
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          maxLines: 2,
                          style: const TextStyle(
                              color: AppColors.textTertiary, fontSize: 12.5)),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      );
}
