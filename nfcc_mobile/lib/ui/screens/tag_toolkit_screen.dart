import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/nfc_tag.dart';
import '../../models/saved_tag.dart';
import '../../models/tag_record.dart';
import '../../services/database_service.dart';
import '../../services/nfc_service.dart';
import '../theme/app_theme.dart';
import 'tag_screen.dart';

/// NFC toolkit: read everything on a tag, copy it, keep it, write it back,
/// erase it or lock it. The "NFC tools" half of NFCC.
class TagToolkitScreen extends StatefulWidget {
  const TagToolkitScreen({super.key});

  @override
  State<TagToolkitScreen> createState() => _TagToolkitScreenState();
}

class _TagToolkitScreenState extends State<TagToolkitScreen> {
  bool _busy = false;

  Future<bool> _nfcReady() async {
    final ok = await context.read<NfcService>().isAvailable();
    if (!ok && mounted) snack(context, 'NFC is off or not available', ok: false);
    return ok;
  }

  Future<void> _read() async {
    if (_busy || !await _nfcReady() || !mounted) return;
    setState(() => _busy = true);
    final nfc = context.read<NfcService>();
    final close = showScanDialog(context, nfc,
        icon: Icons.document_scanner_rounded,
        title: 'Hold a tag near the phone',
        subtitle: 'Reading chip, memory and every record');
    await nfc.startInspectSession(
      onDiscovered: (snap) {
        close();
        if (!mounted) return;
        Navigator.push(context,
            MaterialPageRoute(builder: (_) => TagInspectorScreen(snapshot: snap)));
      },
      onError: (e) {
        close();
        if (mounted) snack(context, 'Couldn\'t read the tag: $e', ok: false);
      },
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _copy() async {
    if (_busy || !await _nfcReady() || !mounted) return;
    final nfc = context.read<NfcService>();
    final close = showScanDialog(context, nfc,
        icon: Icons.copy_all_rounded,
        title: 'Step 1 of 2: hold the tag to copy',
        subtitle: 'ORBTR reads it first');
    await nfc.startInspectSession(
      onDiscovered: (snap) {
        close();
        if (!mounted) return;
        if (snap.records.isEmpty) {
          snack(context, 'That tag has nothing on it to copy', ok: false);
          return;
        }
        copyRecordsToTag(context, snap.records,
            sourceUid: snap.uid, label: snap.chip ?? 'tag');
      },
      onError: (e) {
        close();
        if (mounted) snack(context, 'Couldn\'t read the tag: $e', ok: false);
      },
    );
  }

  Future<void> _erase() async {
    if (_busy || !await _nfcReady() || !mounted) return;
    final ok = await confirm(context,
        title: 'Erase a tag?',
        body: 'Everything on the next tag you hold is wiped. Its links to '
            'tag actions and CONECTR logs stay until you remove them.',
        action: 'Erase');
    if (!ok || !mounted) return;
    final nfc = context.read<NfcService>();
    final close = showScanDialog(context, nfc,
        icon: Icons.cleaning_services_rounded,
        title: 'Hold the tag to erase',
        subtitle: 'This can\'t be undone');
    await nfc.startFormatSession(onResult: (success, msg) {
      close();
      if (mounted) snack(context, success ? 'Tag erased' : msg, ok: success);
    });
  }

  Future<void> _lock() async {
    if (_busy || !await _nfcReady() || !mounted) return;
    await lockTagFlow(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('NFC toolkit',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          _HeroRead(onTap: _read),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.2,
            children: [
              _ToolTile(
                icon: Icons.copy_all_rounded,
                color: AppColors.accentPurple,
                title: 'Copy a tag',
                subtitle: 'Read one, write it onto another',
                onTap: _copy,
              ),
              _ToolTile(
                icon: Icons.bookmarks_rounded,
                color: AppColors.accentGreen,
                title: 'Saved tags',
                subtitle: 'Build, keep and rewrite',
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const SavedTagsScreen())),
              ),
              _ToolTile(
                icon: Icons.cleaning_services_rounded,
                color: AppColors.warning,
                title: 'Erase',
                subtitle: 'Wipe everything on a tag',
                onTap: _erase,
              ),
              _ToolTile(
                icon: Icons.lock_rounded,
                color: AppColors.error,
                title: 'Lock',
                subtitle: 'Make a tag read-only, for good',
                onTap: _lock,
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'To write links, Wi-Fi, UPI and more, use the NFC Writer tab. '
            'Saved tags let you put several records on one tag.',
            style: TextStyle(
                color: AppColors.textTertiary, fontSize: 12.5, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _HeroRead extends StatelessWidget {
  const _HeroRead({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [Color(0xFF0B2540), Color(0xFF101828)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: AppColors.nfcGlow.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    gradient: AppColors.gradientNfc,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(Icons.document_scanner_rounded,
                      color: Colors.white, size: 30),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Read a tag',
                          style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w800)),
                      SizedBox(height: 4),
                      Text('Chip, memory, lock state and every record',
                          style: TextStyle(
                              color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_rounded,
                    color: AppColors.nfcGlow),
              ],
            ),
          ),
        ),
      );
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 2,
                        style: const TextStyle(
                            color: AppColors.textTertiary, fontSize: 11.5)),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

// ── Inspector ────────────────────────────────────────────────────────────

/// Everything one scan found on a tag, with what you can do next.
class TagInspectorScreen extends StatelessWidget {
  const TagInspectorScreen({super.key, required this.snapshot});
  final TagSnapshot snapshot;

  Future<void> _save(BuildContext context) async {
    final name = await askText(context,
        title: 'Save this tag', hint: 'Name, like Office Wi-Fi');
    if (name == null || !context.mounted) return;
    final now = DateTime.now();
    await context.read<DatabaseService>().insertSavedTag(SavedTag(
          name: name,
          records: snapshot.records,
          sourceUid: snapshot.uid,
          chip: snapshot.chip,
          createdAt: now,
          updatedAt: now,
        ));
    if (context.mounted) snack(context, 'Saved "$name"');
  }

  /// Adds the tag to My tags if it's new, then opens its setup.
  Future<void> _setUp(BuildContext context) async {
    final db = context.read<DatabaseService>();
    var tag = await db.getTagByUid(snapshot.uid);
    if (tag == null) {
      final now = DateTime.now();
      tag = NfcTag(
          uid: snapshot.uid,
          tagType: snapshot.chip,
          firstScanned: now,
          lastScanned: now,
          scanCount: 0);
      await db.insertTag(tag);
      tag = await db.getTagByUid(snapshot.uid) ?? tag;
    }
    if (!context.mounted) return;
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => TagScreen(tag: tag!)));
  }

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final locked = s.isWritable == false;
    final pct = (s.maxSize == null || s.maxSize == 0)
        ? 0.0
        : (s.usedBytes / s.maxSize!).clamp(0.0, 1.0);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(s.chip ?? 'Tag',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _Badge(
                      text: !s.isNdef
                          ? (s.ndefFormatable ? 'Blank · can format' : 'Not NDEF')
                          : locked
                              ? 'Locked'
                              : 'Writable',
                      color: locked
                          ? AppColors.error
                          : s.isNdef
                              ? AppColors.success
                              : AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    if (s.canMakeReadOnly == true && !locked)
                      const _Badge(text: 'Lockable', color: AppColors.textTertiary),
                  ],
                ),
                const SizedBox(height: 14),
                _Fact('UID', s.uid, copy: true),
                if (s.chip != null) _Fact('Chip', s.chip!),
                if (s.ndefType != null) _Fact('Type', s.ndefType!),
                _Fact('Technologies', s.techList.join(', ')),
                if (s.maxSize != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('Memory',
                          style: TextStyle(
                              color: AppColors.textTertiary, fontSize: 12.5)),
                      const Spacer(),
                      Text('${s.usedBytes} / ${s.maxSize} bytes',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 6,
                      backgroundColor: AppColors.surfaceHigh,
                      color: pct > 0.9 ? AppColors.warning : AppColors.nfcGlow,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            s.records.isEmpty
                ? 'NO RECORDS'
                : 'RECORDS · ${s.records.length}',
            style: const TextStyle(
                color: AppColors.textTertiary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1),
          ),
          const SizedBox(height: 8),
          if (s.records.isEmpty)
            const _Panel(
              child: Text('This tag is empty.',
                  style: TextStyle(color: AppColors.textSecondary)),
            ),
          for (final r in s.records) ...[
            RecordTile(record: r),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _setUp(context),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('What this tag does'),
              ),
              if (s.records.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => _save(context),
                  icon: const Icon(Icons.bookmark_add_rounded, size: 18),
                  label: const Text('Save'),
                ),
              if (s.records.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => copyRecordsToTag(context, s.records,
                      sourceUid: s.uid, label: s.chip ?? 'tag'),
                  icon: const Icon(Icons.copy_all_rounded, size: 18),
                  label: const Text('Copy to another tag'),
                ),
              if (s.isNdef && !locked && s.canMakeReadOnly == true)
                OutlinedButton.icon(
                  onPressed: () => lockTagFlow(context, expectUid: s.uid),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error),
                  icon: const Icon(Icons.lock_rounded, size: 18),
                  label: const Text('Lock'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One record: what it is, and its content (long-press copies it).
class RecordTile extends StatelessWidget {
  const RecordTile({super.key, required this.record, this.trailing});
  final TagRecord record;
  final Widget? trailing;

  static IconData icon(RecordKind k) => switch (k) {
        RecordKind.text => Icons.notes_rounded,
        RecordKind.uri => Icons.link_rounded,
        RecordKind.phone => Icons.call_rounded,
        RecordKind.email => Icons.mail_rounded,
        RecordKind.geo => Icons.place_rounded,
        RecordKind.app => Icons.apps_rounded,
        RecordKind.wifi => Icons.wifi_rounded,
        RecordKind.nfcc => Icons.nfc_rounded,
        RecordKind.other => Icons.data_object_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final v = record.describe();
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onLongPress: v.detail.isEmpty
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: v.detail));
              snack(context, 'Copied');
            },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icon(v.kind), size: 20, color: AppColors.nfcGlow),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${v.title} · ${record.size} B',
                      style: const TextStyle(
                          color: AppColors.textTertiary, fontSize: 11.5)),
                  const SizedBox(height: 2),
                  Text(v.detail.isEmpty ? '—' : v.detail,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14)),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

// ── Saved tags ───────────────────────────────────────────────────────────

class SavedTagsScreen extends StatefulWidget {
  const SavedTagsScreen({super.key});

  @override
  State<SavedTagsScreen> createState() => _SavedTagsScreenState();
}

class _SavedTagsScreenState extends State<SavedTagsScreen> {
  List<SavedTag> _tags = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tags = await context.read<DatabaseService>().getSavedTags();
    if (!mounted) return;
    setState(() {
      _tags = tags;
      _loading = false;
    });
  }

  Future<void> _open([SavedTag? t]) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => SavedTagEditorScreen(existing: t)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('Saved tags',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(),
        backgroundColor: AppColors.accentWhite,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.nfcGlow))
          : _tags.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Read a tag and tap Save, or tap New to build one '
                      'with several records.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  itemCount: _tags.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final t = _tags[i];
                    final first = t.records.isEmpty ? null : t.records.first.describe();
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _open(t),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                  first == null
                                      ? Icons.bookmark_rounded
                                      : RecordTile.icon(first.kind),
                                  color: AppColors.accentGreen),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(t.name,
                                        style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700)),
                                    Text(
                                      '${t.records.length} record${t.records.length == 1 ? '' : 's'} · ${t.size} bytes'
                                      '${first == null ? '' : ' · ${first.detail}'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: AppColors.textTertiary,
                                          fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded,
                                  color: AppColors.textTertiary),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

/// Builds a saved tag record by record, and writes it to tags.
class SavedTagEditorScreen extends StatefulWidget {
  const SavedTagEditorScreen({super.key, this.existing});
  final SavedTag? existing;

  @override
  State<SavedTagEditorScreen> createState() => _SavedTagEditorScreenState();
}

class _SavedTagEditorScreenState extends State<SavedTagEditorScreen> {
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');
  late List<TagRecord> _records = [...?widget.existing?.records];
  bool _dirty = false;

  int get _size => _records.fold(0, (s, r) => s + r.size);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<SavedTag?> _persist() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      snack(context, 'Give it a name first', ok: false);
      return null;
    }
    final db = context.read<DatabaseService>();
    final now = DateTime.now();
    final base = widget.existing;
    if (base?.id == null) {
      final t = SavedTag(name: name, records: _records, createdAt: now, updatedAt: now);
      final id = await db.insertSavedTag(t);
      _dirty = false;
      return t.copyWith(id: id);
    }
    final t = base!.copyWith(name: name, records: _records, updatedAt: now);
    await db.updateSavedTag(t);
    _dirty = false;
    return t;
  }

  Future<void> _save() async {
    final t = await _persist();
    if (t != null && mounted) Navigator.pop(context);
  }

  Future<void> _write() async {
    if (_records.isEmpty) {
      snack(context, 'Add a record first', ok: false);
      return;
    }
    if (_dirty && widget.existing?.id != null) await _persist();
    if (!mounted) return;
    await copyRecordsToTag(context, _records, label: _name.text.trim());
  }

  Future<void> _delete() async {
    final t = widget.existing;
    if (t?.id == null) return;
    final ok = await confirm(context,
        title: 'Delete "${t!.name}"?',
        body: 'Tags already written keep their contents.',
        action: 'Delete');
    if (!ok || !mounted) return;
    await context.read<DatabaseService>().deleteSavedTag(t.id!);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _add() async {
    final r = await showModalBottomSheet<TagRecord>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _AddRecordSheet(),
    );
    if (r != null) {
      setState(() {
        _records = [..._records, r];
        _dirty = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.existing == null ? 'New saved tag' : 'Saved tag',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          if (widget.existing?.id != null)
            IconButton(
                tooltip: 'Delete',
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline_rounded)),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _name,
              onChanged: (_) => _dirty = true,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(
                hintText: 'Name, like Desk card',
                border: InputBorder.none,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('${_records.length} record${_records.length == 1 ? '' : 's'} · $_size bytes',
                    style: const TextStyle(color: AppColors.textTertiary, fontSize: 12.5)),
                const Spacer(),
                const Text('NTAG213 holds 137 · 215 holds 492',
                    style: TextStyle(color: AppColors.textTertiary, fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _records.isEmpty
                ? const Center(
                    child: Text('No records yet. Tap Add record.',
                        style: TextStyle(color: AppColors.textSecondary)))
                : ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: _records.length,
                    onReorderItem: (from, to) => setState(() {
                      final list = [..._records];
                      list.insert(to, list.removeAt(from));
                      _records = list;
                      _dirty = true;
                    }),
                    itemBuilder: (_, i) => Padding(
                      key: ValueKey('r$i${_records[i].hashCode}'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: RecordTile(
                        record: _records[i],
                        trailing: IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.close_rounded,
                              size: 18, color: AppColors.textTertiary),
                          onPressed: () => setState(() {
                            _records = [..._records]..removeAt(i);
                            _dirty = true;
                          }),
                        ),
                      ),
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _add,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add record'),
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 50)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _write,
                      icon: const Icon(Icons.nfc_rounded),
                      label: const Text('Write to tag'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accentWhite,
                        foregroundColor: Colors.black,
                        minimumSize: const Size(0, 50),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddRecordSheet extends StatefulWidget {
  const _AddRecordSheet();

  @override
  State<_AddRecordSheet> createState() => _AddRecordSheetState();
}

class _AddRecordSheetState extends State<_AddRecordSheet> {
  static const _kinds = {
    'Link': Icons.link_rounded,
    'Text': Icons.notes_rounded,
    'Phone': Icons.call_rounded,
    'Email': Icons.mail_rounded,
    'Location': Icons.place_rounded,
    'Open app': Icons.apps_rounded,
  };
  String _kind = 'Link';
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  (String, String?) get _labels => switch (_kind) {
        'Link' => ('https://…', null),
        'Text' => ('Any text', null),
        'Phone' => ('+91 98765 43210', null),
        'Email' => ('name@example.com', 'Subject (optional)'),
        'Location' => ('Latitude, like 16.705', 'Longitude, like 74.243'),
        _ => ('Package, like com.yash.xpenc', null),
      };

  void _done() {
    final a = _a.text.trim();
    final b = _b.text.trim();
    TagRecord? r;
    String? err;
    switch (_kind) {
      case 'Link':
        final uri = a.contains('://') ? a : 'https://$a';
        if (a.isEmpty || Uri.tryParse(uri)?.host.isEmpty != false) {
          err = 'Enter a web address';
        } else {
          r = TagRecord.uri(uri);
        }
      case 'Text':
        if (a.isEmpty) {
          err = 'Enter some text';
        } else {
          r = TagRecord.text(a);
        }
      case 'Phone':
        if (!RegExp(r'^\+?[0-9 ()-]{3,20}$').hasMatch(a)) {
          err = 'Enter a phone number';
        } else {
          r = TagRecord.phone(a);
        }
      case 'Email':
        if (!a.contains('@')) {
          err = 'Enter an email address';
        } else {
          r = TagRecord.email(a, subject: b);
        }
      case 'Location':
        final lat = double.tryParse(a);
        final lng = double.tryParse(b);
        if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
          err = 'Enter latitude and longitude';
        } else {
          r = TagRecord.geo(lat, lng);
        }
      default:
        if (!RegExp(r'^[a-zA-Z][\w]*(\.[a-zA-Z][\w]*)+$').hasMatch(a)) {
          err = 'Enter a package name, like com.yash.xpenc';
        } else {
          r = TagRecord.app(a);
        }
    }
    if (r == null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final (hintA, hintB) = _labels;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Add a record',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in _kinds.entries)
                ChoiceChip(
                  avatar: Icon(e.value, size: 16),
                  label: Text(e.key),
                  selected: _kind == e.key,
                  onSelected: (_) => setState(() {
                    _kind = e.key;
                    _error = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _a,
            autofocus: true,
            keyboardType: switch (_kind) {
              'Phone' => TextInputType.phone,
              'Email' => TextInputType.emailAddress,
              'Link' => TextInputType.url,
              'Location' => const TextInputType.numberWithOptions(decimal: true, signed: true),
              _ => TextInputType.text,
            },
            maxLines: _kind == 'Text' ? 4 : 1,
            decoration: _field(hintA),
          ),
          if (hintB != null) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _b,
              keyboardType: _kind == 'Location'
                  ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                  : TextInputType.text,
              decoration: _field(hintB),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12.5)),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _done,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accentWhite,
                foregroundColor: Colors.black,
                minimumSize: const Size(0, 48),
              ),
              child: const Text('Add'),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _field(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: AppColors.surfaceHigh,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );
}

// ── Shared flows ─────────────────────────────────────────────────────────

/// Writes [records] onto the next tag held to the phone. Refuses the tag
/// they were read from, so a copy can't overwrite its own source by mistake.
Future<void> copyRecordsToTag(BuildContext context, List<TagRecord> records,
    {String? sourceUid, required String label}) async {
  final nfc = context.read<NfcService>();
  final close = showScanDialog(context, nfc,
      icon: Icons.nfc_rounded,
      title: sourceUid == null
          ? 'Hold the tag to write'
          : 'Step 2 of 2: hold the blank tag',
      subtitle: '${records.length} record${records.length == 1 ? '' : 's'} '
          '· ${records.fold<int>(0, (s, r) => s + r.size)} bytes');
  await nfc.startWriteRecordsSession(
    records: [for (final r in records) r.toNdef()],
    onResult: (success, uid, message) {
      close();
      if (!context.mounted) return;
      if (success && uid != null && uid == sourceUid) {
        snack(context, 'That was the same tag, so nothing changed', ok: false);
        return;
      }
      snack(context, success ? 'Written: $label' : message, ok: success);
    },
  );
}

/// Asks, then makes the next tag (or [expectUid]) read-only for good.
Future<void> lockTagFlow(BuildContext context, {String? expectUid}) async {
  final ok = await confirm(context,
      title: 'Lock this tag for good?',
      body: 'A locked tag can never be written, erased or unlocked again, '
          'by ORBTR or any other app. Its contents stay readable.',
      action: 'Lock forever',
      danger: true);
  if (!ok || !context.mounted) return;
  final nfc = context.read<NfcService>();
  final close = showScanDialog(context, nfc,
      icon: Icons.lock_rounded,
      title: 'Hold the tag to lock',
      subtitle: 'Keep it still until it buzzes');
  await nfc.startLockSession(
    expectUid: expectUid,
    onResult: (success, message) {
      close();
      if (context.mounted) snack(context, message, ok: success);
    },
  );
}

/// A "hold the tag" dialog; returns the function that closes it.
VoidCallback showScanDialog(BuildContext context, NfcService nfc,
    {required IconData icon, required String title, required String subtitle}) {
  var open = true;
  final navigator = Navigator.of(context, rootNavigator: true);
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
            decoration: BoxDecoration(
              color: AppColors.nfcGlow.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(icon, size: 30, color: AppColors.nfcGlow),
          ),
          const SizedBox(height: 18),
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            nfc.stopSession();
            if (open) {
              open = false;
              Navigator.pop(ctx);
            }
          },
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
  return () {
    if (open) {
      open = false;
      navigator.pop();
    }
  };
}

void snack(BuildContext context, String text, {bool ok = true}) {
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

Future<bool> confirm(BuildContext context,
    {required String title,
    required String body,
    required String action,
    bool danger = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      content: Text(body,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 14)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action,
                style: TextStyle(
                    color: danger ? AppColors.error : AppColors.warning,
                    fontWeight: FontWeight.w700))),
      ],
    ),
  );
  return ok == true;
}

Future<String?> askText(BuildContext context,
    {required String title, required String hint}) async {
  final c = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      content: TextField(
        controller: c,
        autofocus: true,
        maxLength: 40,
        decoration: InputDecoration(hintText: hint, counterText: ''),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Save')),
      ],
    ),
  );
  c.dispose();
  return (r == null || r.isEmpty) ? null : r;
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(text,
            style: TextStyle(
                color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.copy = false});
  final String label;
  final String value;
  final bool copy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 104,
              child: Text(label,
                  style: const TextStyle(
                      color: AppColors.textTertiary, fontSize: 12.5)),
            ),
            Expanded(
              child: GestureDetector(
                onLongPress: copy
                    ? () {
                        Clipboard.setData(ClipboardData(text: value));
                        snack(context, 'Copied');
                      }
                    : null,
                child: Text(value,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      );
}
