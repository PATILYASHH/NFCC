import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/conectr_log.dart';
import '../../services/conectr_service.dart';
import '../../services/database_service.dart';
import '../../services/nfc_service.dart';
import '../../utils/conectr_templates.dart';
import '../theme/app_theme.dart';
import 'conectr_log_editor_screen.dart';

/// CONECTR logs: NFC tags that log an expense in XPENC, or food or water in
/// FITNS, through CONECTR. One tap, and the entry waits in XPENC / FITNS for
/// your Accept.
class ConectrLogsScreen extends StatefulWidget {
  const ConectrLogsScreen({super.key, this.service});

  /// For tests; the real bridge otherwise.
  final ConectrService? service;

  @override
  State<ConectrLogsScreen> createState() => _ConectrLogsScreenState();
}

class _ConectrLogsScreenState extends State<ConectrLogsScreen>
    with WidgetsBindingObserver {
  late final ConectrService _conectr = widget.service ?? ConectrService();
  List<ConectrLog> _logs = [];
  ConectrStatus _status = ConectrStatus.unavailable(installed: false);
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from XPENC / FITNS / CONECTR settings: sharing may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final db = context.read<DatabaseService>();
    final logs = await db.getAllConectrLogs();
    final status = await _conectr.status();
    if (!mounted) return;
    setState(() {
      _logs = logs;
      _status = status;
      _loading = false;
    });
  }

  void _snack(String text, {bool ok = true}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: ok
          ? AppColors.success.withValues(alpha: 0.9)
          : AppColors.error.withValues(alpha: 0.9),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(16),
    ));
  }

  Future<void> _edit({ConectrLog? existing, LogTemplate? template}) async {
    hapticMedium();
    final db = context.read<DatabaseService>();
    final result = await Navigator.push<ConectrLog>(
      context,
      MaterialPageRoute(
        builder: (_) => ConectrLogEditorScreen(
            status: _status, existing: existing, template: template),
      ),
    );
    if (result == null) return;
    if (result.id == null) {
      final id = await db.insertConectrLog(result);
      await _load();
      if (!mounted) return;
      if (result.tagUids.isEmpty) {
        final saved = _logs.where((l) => l.id == id).firstOrNull;
        if (saved != null) _offerWrite(saved);
      }
    } else {
      await db.updateConectrLog(result);
      await _load();
    }
  }

  /// A new log with no tag: offer to write one now.
  void _offerWrite(ConectrLog log) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('"${log.name}" saved. Write it to a tag?'),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(16),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(label: 'Write tag', onPressed: () => _write(log)),
    ));
  }

  Future<void> _toggle(ConectrLog log, bool on) async {
    await context
        .read<DatabaseService>()
        .updateConectrLog(log.copyWith(enabled: on, updatedAt: DateTime.now()));
    _load();
  }

  Future<void> _delete(ConectrLog log) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Delete "${log.name}"?',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        content: const Text(
            'Its tags stop logging. Nothing changes in XPENC or FITNS.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete',
                  style: TextStyle(color: AppColors.error))),
        ],
      ),
    );
    if (ok != true || !mounted || log.id == null) return;
    await context.read<DatabaseService>().deleteConectrLog(log.id!);
    _load();
  }

  /// Sends the log now, as a tap would (cooldown aside).
  Future<void> _test(ConectrLog log) async {
    hapticMedium();
    final results = await _conectr.fire(log);
    if (log.id != null && results.any((r) => r.ok)) {
      if (!mounted) return;
      await context
          .read<DatabaseService>()
          .markConectrLogFired(log.id!, DateTime.now());
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ResultsSheet(log: log, results: results),
    );
    _load();
  }

  Future<void> _write(ConectrLog log) async {
    if (log.id == null) return;
    hapticMedium();
    final nfc = context.read<NfcService>();
    final db = context.read<DatabaseService>();
    if (!await nfc.isAvailable()) {
      if (mounted) _snack('NFC is off or not available', ok: false);
      return;
    }
    if (!mounted) return;
    final accent = Color(log.colorValue);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(log.emoji, style: const TextStyle(fontSize: 30)),
            ),
            const SizedBox(height: 18),
            const Text('Hold a tag near the phone',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Each tap will log ${log.describe()}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              nfc.stopSession();
              Navigator.pop(ctx);
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    await nfc.startWriteAndIdentifySession(
      records: NfcService.nfccRecords('NFCC_L:${log.id}'),
      onResult: (success, uid, message) async {
        if (success && uid != null) {
          await db.addTagToConectrLog(log.id!, uid);
        }
        if (!mounted) return;
        Navigator.of(context, rootNavigator: true).pop();
        _snack(success ? 'Tag ready: tap it to log "${log.name}"' : message,
            ok: success);
        _load();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('CONECTR logs',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () {
              _conectr.sync();
              _load();
            },
            icon: const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        backgroundColor: AppColors.accentWhite,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New log',
            style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.nfcGlow))
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.nfcGlow,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                children: [
                  _StatusCard(status: _status, conectr: _conectr),
                  const SizedBox(height: 18),
                  const _Heading('Start from a template'),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 96,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: LogTemplate.all.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final t = LogTemplate.all[i];
                        return _TemplateChip(
                          template: t,
                          currency: _status.currency,
                          onTap: () => _edit(template: t),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),
                  _Heading(_logs.isEmpty
                      ? 'Your logs'
                      : 'Your logs · ${_logs.length}'),
                  const SizedBox(height: 8),
                  if (_logs.isEmpty)
                    const _EmptyState()
                  else
                    for (final log in _logs) ...[
                      _LogCard(
                        log: log,
                        onTap: () => _edit(existing: log),
                        onTest: () => _test(log),
                        onWrite: () => _write(log),
                        onToggle: (v) => _toggle(log, v),
                        onDelete: () => _delete(log),
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
    );
  }
}

// ── Status ───────────────────────────────────────────────────────────────

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status, required this.conectr});
  final ConectrStatus status;
  final ConectrService conectr;

  @override
  Widget build(BuildContext context) {
    final next = status.nextStep;
    final ok = next == null;
    final accent = ok ? AppColors.success : AppColors.warning;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.14),
            AppColors.surfaceElevated,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Icon(Icons.hub_rounded,
                    color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('CONECTR',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5)),
                    Text(
                      ok
                          ? (status.queued > 0
                              ? 'Connected · ${status.queued} tap${status.queued == 1 ? '' : 's'} waiting to go out'
                              : 'Connected')
                          : 'Not ready yet',
                      style: TextStyle(color: accent, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              if (status.installed)
                TextButton(
                  onPressed: () => conectr.open(),
                  child: const Text('Open'),
                ),
            ],
          ),
          if (!ok) ...[
            const SizedBox(height: 12),
            Text(next,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13, height: 1.4)),
            if (!status.installed) ...[
              const SizedBox(height: 6),
              const SelectableText(ConectrService.releasesUrl,
                  style: TextStyle(color: AppColors.nfcGlow, fontSize: 12)),
            ],
          ],
          if (status.available) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _AppChip(
                  name: 'XPENC',
                  what: 'money',
                  ready: status.canLogExpense,
                  detail: !status.xpencInstalled
                      ? 'not installed'
                      : !status.xpencSharing
                          ? 'sharing off'
                          : !status.xpencCanSuggest
                              ? 'suggestions off'
                              : '${status.accounts.length} accounts',
                  onTap: () => conectr.open(ConectrService.xpencPackage),
                ),
                _AppChip(
                  name: 'FITNS',
                  what: 'food & water',
                  ready: status.canLogFood,
                  detail: !status.fitnsInstalled
                      ? 'not installed'
                      : status.fitnsSharing
                          ? 'ready'
                          : 'sharing off',
                  onTap: () => conectr.open(ConectrService.fitnsPackage),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AppChip extends StatelessWidget {
  const _AppChip({
    required this.name,
    required this.what,
    required this.ready,
    required this.detail,
    required this.onTap,
  });
  final String name;
  final String what;
  final bool ready;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ready ? AppColors.success : AppColors.textTertiary;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ready ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 14, color: c),
            const SizedBox(width: 6),
            Text('$name ',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700)),
            Text('$what · $detail',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

// ── Templates ────────────────────────────────────────────────────────────

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({
    required this.template,
    required this.currency,
    required this.onTap,
  });
  final LogTemplate template;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Color(template.colorValue);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        width: 124,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(template.emoji, style: const TextStyle(fontSize: 22)),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(template.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700)),
                Text(template.describe(currency),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textTertiary)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Logs ─────────────────────────────────────────────────────────────────

class _LogCard extends StatelessWidget {
  const _LogCard({
    required this.log,
    required this.onTap,
    required this.onTest,
    required this.onWrite,
    required this.onToggle,
    required this.onDelete,
  });

  final ConectrLog log;
  final VoidCallback onTap;
  final VoidCallback onTest;
  final VoidCallback onWrite;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  @override
  Widget build(BuildContext context) {
    final c = Color(log.colorValue);
    return Opacity(
      opacity: log.enabled ? 1 : 0.55,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          onLongPress: onDelete,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 8, 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.withValues(alpha: 0.25)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Text(log.emoji,
                          style: const TextStyle(fontSize: 24)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(log.name,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(log.describe(),
                              style: TextStyle(
                                  color: c,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (log.expense != null)
                                'XPENC: ${log.expense!.accountName}'
                                    '${log.expense!.categoryName != null ? ' › ${log.expense!.categoryName}' : ''}',
                              log.tagUids.isEmpty
                                  ? 'no tag yet'
                                  : '${log.tagUids.length} tag${log.tagUids.length == 1 ? '' : 's'}',
                              if (log.lastFiredAt != null)
                                'last ${_ago(log.lastFiredAt!)}',
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: AppColors.textTertiary, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Switch(value: log.enabled, onChanged: onToggle),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _Action(
                        icon: Icons.nfc_rounded,
                        label: 'Write tag',
                        onTap: onWrite),
                    _Action(
                        icon: Icons.send_rounded,
                        label: 'Send now',
                        onTap: log.enabled ? onTest : null),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Delete',
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 20, color: AppColors.textTertiary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12.5)),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
      );
}

class _ResultsSheet extends StatelessWidget {
  const _ResultsSheet({required this.log, required this.results});
  final ConectrLog log;
  final List<ConectrResult> results;

  @override
  Widget build(BuildContext context) {
    final allOk = results.isNotEmpty && results.every((r) => r.ok);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              allOk
                  ? '${log.emoji}  Sent. Accept it in ${results.map((r) => r.appName).toSet().join(' and ')}.'
                  : '${log.emoji}  Some of it didn\'t go',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            for (final r in results)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                        r.ok
                            ? Icons.check_circle_rounded
                            : Icons.error_outline_rounded,
                        size: 18,
                        color: r.ok ? AppColors.success : AppColors.error),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${r.appName}: ${r.ok ? (r.summary ?? 'queued') : (r.error ?? 'failed')}',
                        style: const TextStyle(fontSize: 13.5, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            const Text(
              'Offline? CONECTR keeps it and sends it when you\'re back online.',
              style: TextStyle(color: AppColors.textTertiary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(),
      style: const TextStyle(
          color: AppColors.textTertiary,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1));
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
        ),
        child: const Column(
          children: [
            Text('☕ 🏷️ 📱', style: TextStyle(fontSize: 28)),
            SizedBox(height: 10),
            Text('Stick a tag on your mug, water bottle or bus pass',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            SizedBox(height: 6),
            Text(
              'Pick a template above, write it to a tag, and every tap logs '
              'the expense in XPENC and the food or water in FITNS.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: AppColors.textTertiary, fontSize: 12.5, height: 1.45),
            ),
          ],
        ),
      );
}
