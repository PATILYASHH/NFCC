import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/nfc_tag.dart';
import '../models/automation.dart';
import '../models/condition_branch.dart';
import '../models/action_item.dart';
import '../models/tag_scan_log.dart';
import '../models/paired_pc.dart';
import '../models/conectr_log.dart';
import '../models/saved_tag.dart';
import 'phone_clipboard_service.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._();
  factory DatabaseService() => _instance;
  DatabaseService._();

  Database? _db;

  Future<Database> get database async {
    _db ??= await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final path = join(await getDatabasesPath(), 'nfcc.db');
    return openDatabase(
      path,
      version: 6,
      onConfigure: (db) async {
        // sqflite defaults to FK off — turn it on so ON DELETE CASCADE works.
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, v) async {
        await _onCreate(db, v);
        await _createTrackerTodoTables(db);
        await _addTodoReminderTime(db);
        await _createConectrLogTables(db);
        await _createSavedTagsTable(db);
        await _createTagLinksTable(db);
      },
      onUpgrade: (db, oldV, newV) async {
        if (oldV < 2) await _createTrackerTodoTables(db);
        if (oldV < 3) await _addTodoReminderTime(db);
        if (oldV < 4) await _createConectrLogTables(db);
        if (oldV < 5) await _createSavedTagsTable(db);
        if (oldV < 6) await _createTagLinksTable(db);
      },
    );
  }

  /// Tag links (v6): which tags tell PLANR when they're tapped.
  Future<void> _createTagLinksTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tag_links (
        tag_uid TEXT PRIMARY KEY,
        to_planr INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<bool> tagSendsToPlanr(String uid) async {
    final db = await database;
    final rows = await db.query('tag_links',
        where: 'tag_uid = ? AND to_planr = 1', whereArgs: [uid]);
    return rows.isNotEmpty;
  }

  Future<void> setTagSendsToPlanr(String uid, bool on) async {
    final db = await database;
    await db.insert('tag_links', {'tag_uid': uid, 'to_planr': on ? 1 : 0},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Set<String>> planrTagUids() async {
    final db = await database;
    final rows = await db.query('tag_links', where: 'to_planr = 1');
    return {for (final r in rows) r['tag_uid'] as String};
  }

  /// The one device action a tag runs (stored as a one-step automation).
  Future<Automation?> getTagAutomation(String uid) async {
    final db = await database;
    final rows = await db.query('automations',
        where: 'tag_uid = ?', whereArgs: [uid], orderBy: 'updated_at DESC', limit: 1);
    if (rows.isEmpty) return null;
    final branches = await getBranchesForAutomation(rows.first['id'] as int);
    return Automation.fromMap(rows.first, branches);
  }

  /// Sets (or with null, clears) the one action [uid] runs on a tap.
  Future<void> setTagAction(String uid, String tagName, ActionItem? action) async {
    final existing = await getTagAutomation(uid);
    if (action == null) {
      if (existing?.id != null) await deleteAutomation(existing!.id!);
      return;
    }
    final now = DateTime.now();
    final branches = [
      ConditionBranch(
        orderIndex: 0,
        type: ConditionType.always,
        actions: [action.copyWith(orderIndex: 0)],
      ),
    ];
    if (existing == null) {
      await insertAutomation(Automation(
          name: tagName, tagUid: uid, branches: branches,
          createdAt: now, updatedAt: now));
    } else {
      await updateAutomation(existing.copyWith(
          name: tagName, branches: branches, isEnabled: true, updatedAt: now));
    }
  }

  /// CONECTR logs (v4): tags that log into XPENC / FITNS through CONECTR.
  Future<void> _createConectrLogTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS conectr_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        emoji TEXT NOT NULL,
        color_value INTEGER NOT NULL,
        config_json TEXT NOT NULL,
        cooldown_sec INTEGER NOT NULL DEFAULT 30,
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_fired_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS conectr_log_tags (
        log_id INTEGER NOT NULL,
        tag_uid TEXT NOT NULL,
        PRIMARY KEY (log_id, tag_uid),
        FOREIGN KEY (log_id) REFERENCES conectr_logs(id) ON DELETE CASCADE
      )
    ''');
  }

  /// Saved tags (v5): tag contents kept to write again.
  Future<void> _createSavedTagsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        records_json TEXT NOT NULL,
        source_uid TEXT,
        chip TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  Future<List<SavedTag>> getSavedTags() async {
    final db = await database;
    final rows = await db.query('saved_tags', orderBy: 'updated_at DESC');
    return rows.map(SavedTag.fromMap).toList();
  }

  Future<int> insertSavedTag(SavedTag t) async {
    final db = await database;
    return db.insert('saved_tags', t.toMap()..remove('id'));
  }

  Future<void> updateSavedTag(SavedTag t) async {
    final db = await database;
    await db.update('saved_tags', t.toMap(), where: 'id = ?', whereArgs: [t.id]);
  }

  Future<void> deleteSavedTag(int id) async {
    final db = await database;
    await db.delete('saved_tags', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> _addTodoReminderTime(Database db) async {
    try {
      await db.execute('ALTER TABLE todos ADD COLUMN reminder_time TEXT');
    } catch (_) { /* column may already exist */ }
  }

  /// Trackers and TODOs (v2), retired in 1.7 now that PLANR does them.
  /// The tables stay so old databases still open; nothing reads them.
  Future<void> _createTrackerTodoTables(Database db) async {
    await db.execute('''
      CREATE TABLE trackers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        unit TEXT,
        per_tap_amount REAL NOT NULL DEFAULT 1,
        daily_goal REAL,
        icon_code INTEGER NOT NULL,
        color_value INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE tracker_tags (
        tracker_id INTEGER NOT NULL,
        tag_uid TEXT NOT NULL,
        PRIMARY KEY (tracker_id, tag_uid),
        FOREIGN KEY (tracker_id) REFERENCES trackers(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE tracker_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tracker_id INTEGER NOT NULL,
        tag_uid TEXT,
        value REAL NOT NULL,
        state TEXT,
        ts TEXT NOT NULL,
        FOREIGN KEY (tracker_id) REFERENCES trackers(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE todos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        recurrence TEXT NOT NULL DEFAULT 'daily',
        streak INTEGER NOT NULL DEFAULT 0,
        best_streak INTEGER NOT NULL DEFAULT 0,
        icon_code INTEGER NOT NULL,
        color_value INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE todo_tags (
        todo_id INTEGER NOT NULL,
        tag_uid TEXT NOT NULL,
        PRIMARY KEY (todo_id, tag_uid),
        FOREIGN KEY (todo_id) REFERENCES todos(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE todo_completions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        todo_id INTEGER NOT NULL,
        tag_uid TEXT,
        completed_at TEXT NOT NULL,
        date_key TEXT NOT NULL,
        FOREIGN KEY (todo_id) REFERENCES todos(id) ON DELETE CASCADE,
        UNIQUE (todo_id, date_key)
      )
    ''');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE nfc_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uid TEXT UNIQUE NOT NULL,
        tag_type TEXT,
        technology TEXT,
        nickname TEXT,
        first_scanned TEXT NOT NULL,
        last_scanned TEXT NOT NULL,
        scan_count INTEGER DEFAULT 1,
        automation_id INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE automations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        tag_uid TEXT,
        is_enabled INTEGER DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE condition_branches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        automation_id INTEGER NOT NULL,
        order_index INTEGER NOT NULL,
        condition_type TEXT NOT NULL,
        params TEXT NOT NULL DEFAULT '{}',
        FOREIGN KEY (automation_id) REFERENCES automations(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE action_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        condition_branch_id INTEGER NOT NULL,
        order_index INTEGER NOT NULL,
        target TEXT NOT NULL,
        action_type TEXT NOT NULL,
        params TEXT NOT NULL DEFAULT '{}',
        delay_ms INTEGER DEFAULT 0,
        FOREIGN KEY (condition_branch_id) REFERENCES condition_branches(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE tag_scan_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tag_uid TEXT NOT NULL,
        tag_nickname TEXT,
        scanned_at TEXT NOT NULL,
        automation_name TEXT,
        branch_matched TEXT,
        success INTEGER DEFAULT 1,
        error_message TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE paired_pcs (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        ip TEXT NOT NULL,
        port INTEGER NOT NULL,
        pairing_token TEXT NOT NULL,
        paired_at TEXT NOT NULL
      )
    ''');
  }

  // ── NFC Tags ─────────────────────────────────────────────────────────────

  Future<NfcTag?> getTagByUid(String uid) async {
    final db = await database;
    final rows = await db.query('nfc_tags', where: 'uid = ?', whereArgs: [uid]);
    if (rows.isEmpty) return null;
    return NfcTag.fromMap(rows.first);
  }

  Future<List<NfcTag>> getAllTags() async {
    final db = await database;
    final rows = await db.query('nfc_tags', orderBy: 'last_scanned DESC');
    return rows.map(NfcTag.fromMap).toList();
  }

  Future<int> insertTag(NfcTag tag) async {
    final db = await database;
    return db.insert('nfc_tags', tag.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> updateTag(NfcTag tag) async {
    final db = await database;
    await db.update('nfc_tags', tag.toMap(),
        where: 'id = ?', whereArgs: [tag.id]);
  }

  Future<void> incrementTagScan(String uid) async {
    final db = await database;
    await db.rawUpdate('''
      UPDATE nfc_tags
      SET scan_count = scan_count + 1, last_scanned = ?
      WHERE uid = ?
    ''', [DateTime.now().toIso8601String(), uid]);
  }

  Future<void> deleteTag(int id) async {
    final db = await database;
    await db.delete('nfc_tags', where: 'id = ?', whereArgs: [id]);
  }

  // ── Automations ──────────────────────────────────────────────────────────

  Future<List<Automation>> getAllAutomations() async {
    final db = await database;
    final rows = await db.query('automations', orderBy: 'updated_at DESC');
    final automations = <Automation>[];
    for (final row in rows) {
      final branches = await getBranchesForAutomation(row['id'] as int);
      automations.add(Automation.fromMap(row, branches));
    }
    return automations;
  }

  Future<Automation?> getAutomationByTagUid(String uid) async {
    final db = await database;
    final rows = await db.query('automations',
        where: 'tag_uid = ? AND is_enabled = 1', whereArgs: [uid]);
    if (rows.isEmpty) return null;
    final branches = await getBranchesForAutomation(rows.first['id'] as int);
    return Automation.fromMap(rows.first, branches);
  }

  Future<Automation?> getAutomationById(int id) async {
    final db = await database;
    final rows =
        await db.query('automations', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final branches = await getBranchesForAutomation(id);
    return Automation.fromMap(rows.first, branches);
  }

  Future<int> insertAutomation(Automation automation) async {
    final db = await database;
    final newId = await db.transaction((txn) async {
      final id = await txn.insert('automations', automation.toMap());
      for (final branch in automation.branches) {
        await _insertBranchTxn(
          txn,
          branch.copyWith(id: null, automationId: id),
        );
      }
      return id;
    });
    await syncClipboardTriggers();
    return newId;
  }

  Future<void> updateAutomation(Automation automation) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('automations', automation.toMap(),
          where: 'id = ?', whereArgs: [automation.id]);
      // Replace all branches. action_items cascade-delete via FK.
      await txn.delete('condition_branches',
          where: 'automation_id = ?', whereArgs: [automation.id]);
      for (final branch in automation.branches) {
        await _insertBranchTxn(
          txn,
          // Strip the old PK so SQLite assigns a fresh one — old IDs may
          // belong to rows we just deleted, but explicit-PK reinsert is
          // brittle if anything ever leaves orphans.
          branch.copyWith(id: null, automationId: automation.id),
        );
      }
    });
    await syncClipboardTriggers();
  }

  Future<void> deleteAutomation(int id) async {
    final db = await database;
    await db.delete('automations', where: 'id = ?', whereArgs: [id]);
    await syncClipboardTriggers();
  }

  /// Native NfcReceiverActivity needs to know, before Flutter is even up,
  /// which tags must grab the phone clipboard at tap time. Re-pushed after
  /// every automation write and once at startup.
  Future<void> syncClipboardTriggers() async {
    await const PhoneClipboardService().syncTriggers(await getAllAutomations());
  }

  // ── Condition Branches ───────────────────────────────────────────────────

  Future<List<ConditionBranch>> getBranchesForAutomation(
      int automationId) async {
    final db = await database;
    final rows = await db.query('condition_branches',
        where: 'automation_id = ?',
        whereArgs: [automationId],
        orderBy: 'order_index ASC');
    final branches = <ConditionBranch>[];
    for (final row in rows) {
      final actions = await getActionsForBranch(row['id'] as int);
      branches.add(ConditionBranch.fromMap(row, actions));
    }
    return branches;
  }

  Future<int> _insertBranchTxn(
      DatabaseExecutor txn, ConditionBranch branch) async {
    final id = await txn.insert('condition_branches', branch.toMap());
    for (final action in branch.actions) {
      await txn.insert(
        'action_items',
        action.copyWith(id: null, conditionBranchId: id).toMap(),
      );
    }
    return id;
  }

  // ── Action Items ─────────────────────────────────────────────────────────

  Future<List<ActionItem>> getActionsForBranch(int branchId) async {
    final db = await database;
    final rows = await db.query('action_items',
        where: 'condition_branch_id = ?',
        whereArgs: [branchId],
        orderBy: 'order_index ASC');
    return rows.map(ActionItem.fromMap).toList();
  }

  // ── Tag Scan Logs ────────────────────────────────────────────────────────

  Future<void> insertScanLog(TagScanLog log) async {
    final db = await database;
    await db.insert('tag_scan_logs', log.toMap());
  }

  /// Tag taps since local midnight, and how many of them worked.
  Future<({int taps, int ok})> todayScanCounts() async {
    final db = await database;
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day).toIso8601String();
    final rows = await db.rawQuery(
        'SELECT COUNT(*) AS taps, COALESCE(SUM(success), 0) AS ok '
        'FROM tag_scan_logs WHERE scanned_at >= ?',
        [midnight]);
    final r = rows.first;
    return (
      taps: (r['taps'] as num?)?.toInt() ?? 0,
      ok: (r['ok'] as num?)?.toInt() ?? 0,
    );
  }

  /// CONECTR logs sent since local midnight (each log counted once).
  Future<int> todayConectrSends() async {
    final db = await database;
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day).toIso8601String();
    final rows = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM conectr_logs WHERE last_fired_at >= ?',
        [midnight]);
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  Future<List<TagScanLog>> getRecentScans({int limit = 20}) async {
    final db = await database;
    final rows = await db.query('tag_scan_logs',
        orderBy: 'scanned_at DESC', limit: limit);
    return rows.map(TagScanLog.fromMap).toList();
  }

  Future<List<TagScanLog>> getScansForTag(String uid) async {
    final db = await database;
    final rows = await db.query('tag_scan_logs',
        where: 'tag_uid = ?', whereArgs: [uid], orderBy: 'scanned_at DESC');
    return rows.map(TagScanLog.fromMap).toList();
  }

  // ── Paired PCs ───────────────────────────────────────────────────────────

  Future<List<PairedPc>> getPairedPcs() async {
    final db = await database;
    final rows = await db.query('paired_pcs', orderBy: 'paired_at DESC');
    return rows.map(PairedPc.fromMap).toList();
  }

  Future<void> insertPairedPc(PairedPc pc) async {
    final db = await database;
    await db.insert('paired_pcs', pc.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deletePairedPc(String id) async {
    final db = await database;
    await db.delete('paired_pcs', where: 'id = ?', whereArgs: [id]);
  }

  // ── CONECTR logs ─────────────────────────────────────────────────────────

  Future<List<String>> _tagsForConectrLog(DatabaseExecutor db, int id) async {
    final rows = await db
        .query('conectr_log_tags', where: 'log_id = ?', whereArgs: [id]);
    return rows.map((r) => r['tag_uid'] as String).toList();
  }

  Future<List<ConectrLog>> getAllConectrLogs() async {
    final db = await database;
    final rows = await db.query('conectr_logs', orderBy: 'updated_at DESC');
    return [
      for (final r in rows)
        ConectrLog.fromMap(r,
            tagUids: await _tagsForConectrLog(db, r['id'] as int)),
    ];
  }

  Future<ConectrLog?> getConectrLogById(int id) async {
    final db = await database;
    final rows =
        await db.query('conectr_logs', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return ConectrLog.fromMap(rows.first,
        tagUids: await _tagsForConectrLog(db, id));
  }

  Future<List<ConectrLog>> getConectrLogsForTagUid(String uid) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT l.* FROM conectr_logs l
      INNER JOIN conectr_log_tags t ON t.log_id = l.id
      WHERE t.tag_uid = ?
    ''', [uid]);
    return [
      for (final r in rows)
        ConectrLog.fromMap(r,
            tagUids: await _tagsForConectrLog(db, r['id'] as int)),
    ];
  }

  Future<int> insertConectrLog(ConectrLog log) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = await txn.insert('conectr_logs', log.toMap()..remove('id'));
      for (final uid in log.tagUids.toSet()) {
        await txn.insert('conectr_log_tags', {'log_id': id, 'tag_uid': uid},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return id;
    });
  }

  Future<void> updateConectrLog(ConectrLog log) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('conectr_logs', log.toMap(),
          where: 'id = ?', whereArgs: [log.id]);
      await txn.delete('conectr_log_tags',
          where: 'log_id = ?', whereArgs: [log.id]);
      for (final uid in log.tagUids.toSet()) {
        await txn.insert(
            'conectr_log_tags', {'log_id': log.id, 'tag_uid': uid},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  /// Binds [uid] to log [id] (a tag written as `NFCC_L:<id>`). Idempotent.
  Future<void> addTagToConectrLog(int id, String uid) async {
    final db = await database;
    await db.insert('conectr_log_tags', {'log_id': id, 'tag_uid': uid},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> markConectrLogFired(int id, DateTime at) async {
    final db = await database;
    await db.update('conectr_logs', {'last_fired_at': at.toIso8601String()},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteConectrLog(int id) async {
    final db = await database;
    await db.delete('conectr_logs', where: 'id = ?', whereArgs: [id]);
  }
}
