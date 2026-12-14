import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../money.dart';
import 'recipients.dart';

export 'recipients.dart' show WhomOption;

class GoodRow {
  const GoodRow({
    this.id = '',
    required this.title,
    required this.priceCents,
    required this.purchasedOn,
    required this.whom,
    this.category = 'other',
    this.url,
    this.notes,
    this.imageDataUrl,
    this.returnedOn,
    this.enabled = true,
    this.arrived = true,
    this.comment,
    this.calledPriceCents,
  });

  final String id;
  final String title;
  final int priceCents;
  final String purchasedOn;
  final String whom;
  final String category;
  final String? url;
  final String? notes;
  final String? imageDataUrl;
  final String? returnedOn;
  final bool enabled;
  final bool arrived;
  final String? comment;
  final int? calledPriceCents;

  bool get outsideWallet =>
      whom == 'self' || (notes ?? '').contains('[outside-wallet]');
}

class ProjectRow {
  const ProjectRow({
    required this.name,
    required this.clientName,
    required this.projectType,
    required this.releasedNetCents,
  });

  final String name;
  final String clientName;
  final String projectType;
  final int releasedNetCents;
}

class ClientRollup {
  const ClientRollup({
    required this.name,
    required this.releasedNetCents,
    required this.projectCount,
  });

  final String name;
  final int releasedNetCents;
  final int projectCount;
}

class ReturnRefund {
  const ReturnRefund({
    required this.refundCents,
    required this.feeCents,
    this.occurredOn,
  });

  final int refundCents;
  final int feeCents;
  final String? occurredOn;
}

class WalletIncome {
  const WalletIncome({
    required this.id,
    required this.title,
    required this.amountCents,
    required this.occurredOn,
    this.note = '',
    this.createdAt = '',
    this.editable = true,
  });

  final String id;
  final String title;
  final int amountCents;
  final String occurredOn;
  final String note;
  final String createdAt;
  final bool editable;
}

class WalletStep {
  const WalletStep({required this.beforeCents, required this.afterCents});

  final int beforeCents;
  final int afterCents;
}

class LineWallet {
  const LineWallet({
    required this.beforeCents,
    required this.afterCents,
    this.beforeReturnCents,
    this.afterReturnCents,
  });

  final int beforeCents;
  final int afterCents;
  final int? beforeReturnCents;
  final int? afterReturnCents;
}

class MonthLineWallets {
  const MonthLineWallets({
    this.goods = const {},
    this.income = const {},
    this.openingCents = 0,
    this.closingCents = 0,
  });

  final Map<String, LineWallet> goods;
  final Map<String, WalletStep> income;
  final int openingCents;
  final int closingCents;
}

class LedgerSnapshot {
  const LedgerSnapshot({
    required this.ready,
    this.greetingName,
    this.goodsCount = 0,
    this.projectCount = 0,
    this.releasedNetCents = 0,
    this.walletCents = 0,
    this.goods = const [],
    this.projects = const [],
    this.clients = const [],
  });

  final bool ready;
  final String? greetingName;
  final int goodsCount;
  final int projectCount;
  final int releasedNetCents;
  final int walletCents;
  final List<GoodRow> goods;
  final List<ProjectRow> projects;
  final List<ClientRollup> clients;

  bool get hasActivity => goodsCount > 0 || projectCount > 0;
}

class LedgerStore {
  Database? _db;
  String? _path;
  LedgerSnapshot snapshot = const LedgerSnapshot(ready: false);

  /// "For whom" choices (active first). Synced from the computer.
  List<WhomOption> whomOptions = defaultWhomOptions;
  String? notice;
  String? error;
  final _listeners = <void Function()>[];

  void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void _emit() {
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }

  Future<void> open() async {
    final dir = await getApplicationDocumentsDirectory();
    _path = p.join(dir.path, 'luckygain.sqlite');
    final file = File(_path!);
    final fresh = !file.existsSync() || file.lengthSync() == 0;
    _db = sqlite3.open(_path!);
    _db!.execute('PRAGMA foreign_keys = ON;');
    _ensureArrived(_db!);
    if (fresh ||
        !_hasTable('accounts') ||
        !_hasTable('milestones') ||
        !_hasTable('goods')) {
      final schema = await rootBundle.loadString('assets/db/schema.sql');
      _execScript(_db!, schema);
    }
    _ensureWhomList(_db!);
    refresh();
  }

  void _ensureWhomList(Database db) {
    dropGoodsWhomCheck(db);
    ensureRecipientsTable(db);
  }

  void _loadWhomOptions(Database db) {
    try {
      whomOptions = loadWhomOptions(db);
    } catch (_) {
      whomOptions = defaultWhomOptions;
    }
    whomLabelOverrides
      ..clear()
      ..addAll({for (final r in whomOptions) r.id: r.label});
  }

  /// Called by sync with the computer's list (newest edit wins).
  void saveWhomOptions(List<dynamic> incoming) {
    final db = _require();
    saveSyncedRecipients(db, incoming);
    _loadWhomOptions(db);
    _emit();
  }

  /// The phone's list, sent to the computer in the sync hello.
  List<Map<String, Object>> whomForSync() => recipientsForSync(_require());

  Map<String, int> whomUsageCounts() => whomUsage(_require());

  void _editWhom(void Function(Database db) change) {
    final db = _require();
    change(db);
    _loadWhomOptions(db);
    _emit();
  }

  void addWhomOption(String label) => _editWhom((db) => addWhom(db, label));

  void renameWhomOption(String id, String label) =>
      _editWhom((db) => renameWhom(db, id, label));

  void removeWhomOption(String id) => _editWhom((db) => removeWhom(db, id));

  void moveWhomOption(String id, int direction) =>
      _editWhom((db) => moveWhom(db, id, direction));

  Future<void> restore(Uint8List bytes) async {
    if (bytes.length < 16) {
      throw const FormatException('Backup file is empty');
    }
    final header = String.fromCharCodes(bytes.sublist(0, 15));
    if (header != 'SQLite format 3') {
      throw const FormatException('Not a valid SQLite backup');
    }

    final dir = await getApplicationDocumentsDirectory();
    final probePath = p.join(dir.path, 'luckygain.restore-probe.sqlite');
    final probeFile = File(probePath);
    await probeFile.writeAsBytes(bytes, flush: true);
    final probe = sqlite3.open(probePath);
    try {
      final hit = probe.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='accounts' LIMIT 1",
      );
      if (hit.isEmpty) {
        throw const FormatException('Backup is missing LuckyGain tables');
      }
    } finally {
      probe.close();
      if (probeFile.existsSync()) probeFile.deleteSync();
    }

    _db?.close();
    _db = null;
    final live = File(_path!);
    for (final suffix in ['', '-wal', '-shm']) {
      final extra = File('${live.path}$suffix');
      if (suffix.isNotEmpty && extra.existsSync()) extra.deleteSync();
    }
    await live.writeAsBytes(bytes, flush: true);
    _db = sqlite3.open(_path!);
    _db!.execute('PRAGMA foreign_keys = ON;');
    _ensureArrived(_db!);
    _ensureWhomList(_db!);
    refresh();
    notice = 'Ledger restored on this phone.';
    error = null;
  }

  Future<File> exportFile() async {
    final db = _require();
    db.execute('PRAGMA wal_checkpoint(FULL);');
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-')
        .split('Z')
        .first;
    final dir = await getTemporaryDirectory();
    final out = File(p.join(dir.path, 'luckygain-backup-$stamp.sqlite'));
    await File(_path!).copy(out.path);
    notice = out.uri.pathSegments.last;
    error = null;
    return out;
  }

  void _ensureArrived(Database db) {
    if (!_table(db, 'goods') || _hasColumn(db, 'goods', 'arrived')) return;
    db.execute(
      'ALTER TABLE goods ADD COLUMN arrived INTEGER NOT NULL DEFAULT 1',
    );
  }

  void refresh() {
    final db = _require();
    try {
      _ensureArrived(db);
      _repairWalletCopies(db);
      _loadWhomOptions(db);
      snapshot = LedgerSnapshot(
        ready: true,
        greetingName: _greeting(db),
        goodsCount: _count(db, 'goods', softDelete: true),
        projectCount: _count(db, 'projects', archived: true),
        releasedNetCents: _releasedNet(db),
        walletCents: _walletBalance(db),
        goods: _goods(db),
        projects: _projects(db),
        clients: _clients(db),
      );
      error = null;
    } catch (_) {
      snapshot = const LedgerSnapshot(ready: true);
      error = 'This backup opened, but some tables could not be read.';
    }
    _emit();
  }

  void clearNotice() {
    notice = null;
    error = null;
  }

  Database get database => _require();

  Database _require() {
    final db = _db;
    if (db == null) {
      throw StateError('Ledger is not open');
    }
    return db;
  }

  bool _hasTable(String name) {
    final rows = _db!.select(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1",
      [name],
    );
    return rows.isNotEmpty;
  }

  bool _hasColumn(Database db, String table, String column) {
    if (!_table(db, table)) return false;
    final info = db.select('PRAGMA table_info($table)');
    return info.any((row) => row['name'] == column);
  }

  bool _table(Database db, String name) {
    final rows = db.select(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1",
      [name],
    );
    return rows.isNotEmpty;
  }

  String? _greeting(Database db) {
    if (!_table(db, 'users') || !_hasColumn(db, 'users', 'greeting_name')) {
      return null;
    }
    final rows = db.select('SELECT greeting_name FROM users LIMIT 1');
    if (rows.isEmpty) return null;
    final name = rows.first['greeting_name'] as String?;
    if (name == null || name.trim().isEmpty) return null;
    return name.trim();
  }

  int _count(
    Database db,
    String table, {
    bool softDelete = false,
    bool archived = false,
  }) {
    if (!_table(db, table)) return 0;
    final filters = <String>[];
    if (softDelete && _hasColumn(db, table, 'soft_deleted')) {
      filters.add('soft_deleted = 0');
    }
    if (archived && _hasColumn(db, table, 'archived')) {
      filters.add('archived = 0');
    }
    final where = filters.isEmpty ? '' : ' WHERE ${filters.join(' AND ')}';
    final rows = db.select('SELECT COUNT(*) AS c FROM $table$where');
    return _int(rows.first['c']);
  }

  Map<String, int> goodsMonthCounts() {
    final db = _require();
    if (!_table(db, 'goods')) return const {};
    final where = _hasColumn(db, 'goods', 'soft_deleted')
        ? 'WHERE soft_deleted = 0 AND '
        : 'WHERE ';
    final rows = db.select('''
      SELECT month, COUNT(*) AS c FROM (
        SELECT id, substr(purchased_on, 1, 7) AS month
        FROM goods
        $where length(purchased_on) >= 7
        UNION
        SELECT id, substr(returned_on, 1, 7) AS month
        FROM goods
        $where returned_on IS NOT NULL AND length(returned_on) >= 7
      )
      GROUP BY month
      ''');
    return {
      for (final row in rows)
        if ((row['month'] as String?)?.length == 7)
          row['month'] as String: _int(row['c']),
    };
  }

  List<GoodRow> goodsInMonth(String monthKey) {
    final db = _require();
    if (!_table(db, 'goods') || monthKey.length != 7) return const [];
    final deleted = _hasColumn(db, 'goods', 'soft_deleted')
        ? 'AND soft_deleted = 0'
        : '';
    final rows = db.select(
      '''
      SELECT id, title, price_cents, purchased_on, for_whom, category, url, notes,
             image_data_url, returned_on, enabled, arrived, comment, called_price_cents
      FROM goods
      WHERE (purchased_on LIKE ? OR returned_on LIKE ?) $deleted
      ORDER BY COALESCE(returned_on, purchased_on) DESC, created_at DESC
      ''',
      ['$monthKey%', '$monthKey%'],
    );
    return rows.map(_mapGood).toList();
  }

  bool dropGhosts() {
    final db = _require();
    return _repairWalletCopies(db);
  }

  /// Keep the real Aug 9 import. Drop only the Oct 31 same-second sync copies.
  bool _repairWalletCopies(Database db) {
    if (!_table(db, 'goods') || !_hasColumn(db, 'goods', 'created_at')) {
      return false;
    }
    const ghostStamp = '2026-10-31 01:24:15';
    const importStamp = '2026-08-09 02:51:24';
    final canSoft = _hasColumn(db, 'goods', 'soft_deleted');
    final restore = canSoft
        ? db.select(
            '''
            SELECT COUNT(*) AS c FROM goods
            WHERE created_at = ? AND soft_deleted = 1
              AND updated_at >= datetime('now', '-6 hours')
            ''',
            [importStamp],
          )
        : db.select('SELECT 0 AS c');
    final ghosts = db.select(
      '''
      SELECT COUNT(*) AS c FROM goods
      WHERE created_at = ? ${canSoft ? 'AND soft_deleted = 0' : ''}
      ''',
      [ghostStamp],
    );
    final needRestore = _int(restore.first['c']) > 0;
    final needDrop = _int(ghosts.first['c']) > 0;
    if (!needRestore && !needDrop) return false;
    db.execute('BEGIN');
    try {
      if (needRestore && canSoft) {
        db.execute(
          '''
          UPDATE goods
          SET soft_deleted = 0
          WHERE created_at = ? AND soft_deleted = 1
            AND updated_at >= datetime('now', '-6 hours')
          ''',
          [importStamp],
        );
        if (_table(db, 'purse_entries') &&
            _hasColumn(db, 'purse_entries', 'soft_deleted')) {
          db.execute(
            '''
            UPDATE purse_entries
            SET soft_deleted = 0
            WHERE soft_deleted = 1
              AND updated_at >= datetime('now', '-6 hours')
              AND goods_id IN (SELECT id FROM goods WHERE created_at = ?)
            ''',
            [importStamp],
          );
        }
      }
      if (needDrop) {
        if (canSoft) {
          db.execute(
            '''
            UPDATE goods
            SET soft_deleted = 1
            WHERE created_at = ? AND soft_deleted = 0
            ''',
            [ghostStamp],
          );
        } else {
          db.execute('DELETE FROM goods WHERE created_at = ?', [ghostStamp]);
        }
        if (_table(db, 'purse_entries')) {
          if (_hasColumn(db, 'purse_entries', 'soft_deleted')) {
            db.execute(
              '''
              UPDATE purse_entries
              SET soft_deleted = 1
              WHERE goods_id IN (SELECT id FROM goods WHERE created_at = ?)
              ''',
              [ghostStamp],
            );
          } else {
            db.execute(
              '''
              DELETE FROM purse_entries
              WHERE goods_id IN (SELECT id FROM goods WHERE created_at = ?)
              ''',
              [ghostStamp],
            );
          }
        }
      }
      db.execute('COMMIT');
      return true;
    } catch (_) {
      db.execute('ROLLBACK');
      return false;
    }
  }

  int walletBalanceCents() => _walletBalance(_require());

  List<WalletIncome> walletIncomeInMonth(String monthKey) {
    final db = _require();
    if (!_table(db, 'purse_entries') || monthKey.length != 7) return const [];
    final deleted = _hasColumn(db, 'purse_entries', 'soft_deleted')
        ? 'AND soft_deleted = 0'
        : '';
    final rows = db.select(
      '''
      SELECT id, amount_cents, occurred_on, note, created_at
      FROM purse_entries
      WHERE kind = 'deposit'
        AND IFNULL(goods_id, '') = ''
        AND occurred_on LIKE ?
        $deleted
      ORDER BY occurred_on DESC, created_at DESC
      ''',
      ['$monthKey%'],
    );
    return [
      for (final row in rows)
        if (!_partnerNote(row['note'] as String?))
          WalletIncome(
            id: (row['id'] as String?) ?? '',
            title: _incomeTitle(row['note'] as String?),
            note: _incomeNote(row['note'] as String?),
            amountCents: _int(row['amount_cents']),
            occurredOn: (row['occurred_on'] as String?) ?? '',
            createdAt: (row['created_at'] as String?) ?? '',
            editable: !_markedCash(row['note'] as String?),
          ),
    ];
  }

  Map<String, int> walletIncomeMonthCounts() {
    final db = _require();
    if (!_table(db, 'purse_entries')) return const {};
    final deleted = _hasColumn(db, 'purse_entries', 'soft_deleted')
        ? 'AND soft_deleted = 0'
        : '';
    final rows = db.select('''
      SELECT substr(occurred_on, 1, 7) AS month, note
      FROM purse_entries
      WHERE kind = 'deposit'
        AND IFNULL(goods_id, '') = ''
        AND length(occurred_on) >= 7
        $deleted
      ''');
    final counts = <String, int>{};
    for (final row in rows) {
      if (_partnerNote(row['note'] as String?)) continue;
      final month = row['month'] as String?;
      if (month == null || month.length != 7) continue;
      counts[month] = (counts[month] ?? 0) + 1;
    }
    return counts;
  }

  MonthLineWallets walletLinesForMonth(String monthKey) {
    if (monthKey.length != 7) return const MonthLineWallets();
    final db = _require();
    final goodGone = _hasColumn(db, 'goods', 'soft_deleted')
        ? 'AND soft_deleted = 0'
        : '';
    final purseGone = _hasColumn(db, 'purse_entries', 'soft_deleted')
        ? 'AND soft_deleted = 0'
        : '';
    final goods = _table(db, 'goods')
        ? db.select('''
            SELECT id, price_cents, purchased_on, returned_on, for_whom, notes,
                   enabled, created_at, updated_at
            FROM goods
            WHERE 1 = 1 $goodGone
            ''')
        : const <Row>[];
    final deposits = _table(db, 'purse_entries')
        ? db.select('''
            SELECT id, amount_cents, occurred_on, note, goods_id, created_at
            FROM purse_entries
            WHERE kind = 'deposit' $purseGone
            ''')
        : const <Row>[];
    final fees = _table(db, 'purse_entries')
        ? db.select('''
            SELECT id, amount_cents, occurred_on, goods_id, created_at
            FROM purse_entries
            WHERE kind = 'withdraw'
              AND IFNULL(note, '') LIKE '%[return-fee]%'
              $purseGone
            ''')
        : const <Row>[];

    final disabled = {
      for (final row in goods)
        if (_int(row['enabled']) == 0) '${row['id']}',
    };
    bool counts(String? goodsId) =>
        goodsId == null || goodsId.isEmpty || !disabled.contains(goodsId);

    var opening = 0;
    for (final row in deposits) {
      final on = '${row['occurred_on'] ?? ''}';
      if (on.length < 7 || on.substring(0, 7).compareTo(monthKey) >= 0) {
        continue;
      }
      if (_partnerNote(row['note'] as String?)) continue;
      if (!counts(row['goods_id'] as String?)) continue;
      opening += _int(row['amount_cents']);
    }
    for (final row in goods) {
      final on = '${row['purchased_on'] ?? ''}';
      if (on.length < 7 || on.substring(0, 7).compareTo(monthKey) >= 0) {
        continue;
      }
      if (_int(row['enabled']) == 0) continue;
      if (_outside(row['for_whom'] as String?, row['notes'] as String?)) {
        continue;
      }
      opening -= _int(row['price_cents']);
    }
    for (final row in fees) {
      final on = '${row['occurred_on'] ?? ''}';
      if (on.length < 7 || on.substring(0, 7).compareTo(monthKey) >= 0) {
        continue;
      }
      if (!counts(row['goods_id'] as String?)) continue;
      opening -= _int(row['amount_cents']);
    }

    final refundByGood = <String, int>{};
    for (final row in deposits) {
      final note = row['note'] as String? ?? '';
      final id = row['goods_id'] as String?;
      if (id == null || id.isEmpty || !note.contains('[return-refund]')) {
        continue;
      }
      refundByGood[id] = _int(row['amount_cents']);
    }
    final feeByGood = <String, int>{};
    for (final row in fees) {
      final id = row['goods_id'] as String?;
      if (id == null || id.isEmpty) continue;
      feeByGood[id] = _int(row['amount_cents']);
    }

    final events = <({String key, String kind, String id, int delta})>[];
    for (final row in deposits) {
      final on = '${row['occurred_on'] ?? ''}';
      if (!on.startsWith(monthKey)) continue;
      if (_partnerNote(row['note'] as String?)) continue;
      if ((row['note'] as String? ?? '').contains('[return-refund]')) continue;
      if (!counts(row['goods_id'] as String?)) continue;
      if ((row['goods_id'] as String?)?.isNotEmpty == true) continue;
      events.add((
        key: '$on T${row['created_at']}\twallet\t${row['id']}',
        kind: 'income',
        id: '${row['id']}',
        delta: _int(row['amount_cents']),
      ));
    }
    for (final row in goods) {
      final id = '${row['id']}';
      final purchased = '${row['purchased_on'] ?? ''}';
      final returned = row['returned_on'] as String?;
      final enabled = _int(row['enabled']) != 0;
      final wallet = !_outside(
        row['for_whom'] as String?,
        row['notes'] as String?,
      );
      if (purchased.startsWith(monthKey)) {
        events.add((
          key: '$purchased T${row['created_at']}\tgood\t$id',
          kind: 'good',
          id: id,
          delta: enabled && wallet ? -_int(row['price_cents']) : 0,
        ));
      }
      if (returned != null && returned.startsWith(monthKey)) {
        final refund =
            refundByGood[id] ??
            (_int(row['price_cents']) - (feeByGood[id] ?? 0));
        events.add((
          key: '$returned T${row['updated_at']}\treturn\t$id',
          kind: 'return',
          id: id,
          delta: enabled ? (refund < 0 ? 0 : refund) : 0,
        ));
      }
    }
    for (final row in fees) {
      final on = '${row['occurred_on'] ?? ''}';
      if (!on.startsWith(monthKey)) continue;
      if (!counts(row['goods_id'] as String?)) continue;
      final gid = row['goods_id'] as String?;
      if (gid != null &&
          gid.isNotEmpty &&
          goods.any(
            (g) =>
                '${g['id']}' == gid &&
                (g['returned_on'] as String?)?.startsWith(monthKey) == true,
          )) {
        continue;
      }
      events.add((
        key: '$on T${row['created_at']}\tfeereturn\t${row['id']}',
        kind: 'fee',
        id: '${row['id']}',
        delta: -_int(row['amount_cents']),
      ));
    }
    events.sort((a, b) => a.key.compareTo(b.key));

    var running = opening;
    final goodStatus = <String, LineWallet>{};
    final incomeStatus = <String, WalletStep>{};
    for (final event in events) {
      final before = running;
      running += event.delta;
      if (event.kind == 'income') {
        incomeStatus[event.id] = WalletStep(
          beforeCents: before,
          afterCents: running,
        );
      } else if (event.kind == 'good') {
        final prev = goodStatus[event.id];
        goodStatus[event.id] = LineWallet(
          beforeCents: before,
          afterCents: running,
          beforeReturnCents: prev?.beforeReturnCents,
          afterReturnCents: prev?.afterReturnCents,
        );
      } else if (event.kind == 'return') {
        final prev = goodStatus[event.id];
        goodStatus[event.id] = LineWallet(
          beforeCents: prev?.beforeCents ?? before,
          afterCents: prev?.afterCents ?? running,
          beforeReturnCents: before,
          afterReturnCents: running,
        );
      }
    }
    return MonthLineWallets(
      goods: goodStatus,
      income: incomeStatus,
      openingCents: opening,
      closingCents: running,
    );
  }

  Map<String, ReturnRefund> returnRefundsFor(Iterable<GoodRow> goods) {
    final db = _require();
    if (!_table(db, 'purse_entries')) return const {};
    final wanted = {
      for (final good in goods)
        if (good.id.isNotEmpty && good.returnedOn != null) good.id: good,
    };
    if (wanted.isEmpty) return const {};
    final marks = db.select('''
      SELECT goods_id, kind, amount_cents, occurred_on, note
      FROM purse_entries
      WHERE ${_hasColumn(db, 'purse_entries', 'soft_deleted') ? 'soft_deleted = 0 AND ' : ''}
            goods_id IS NOT NULL
            AND (
              (kind = 'deposit' AND IFNULL(note, '') LIKE '%[return-refund]%')
              OR (kind = 'withdraw' AND IFNULL(note, '') LIKE '%[return-fee]%')
            )
      ''');
    final refundByGood = <String, ({int cents, String? on})>{};
    final feeByGood = <String, int>{};
    for (final row in marks) {
      final id = (row['goods_id'] as String?) ?? '';
      if (!wanted.containsKey(id)) continue;
      final cents = _int(row['amount_cents']);
      final on = row['occurred_on'] as String?;
      if (row['kind'] == 'deposit') {
        refundByGood[id] = (cents: cents, on: on);
      } else {
        feeByGood[id] = cents;
      }
    }
    final out = <String, ReturnRefund>{};
    for (final entry in wanted.entries) {
      final good = entry.value;
      final refund = refundByGood[good.id];
      var refundCents =
          refund?.cents ?? (good.priceCents - (feeByGood[good.id] ?? 0));
      if (refundCents < 0) refundCents = 0;
      if (refundCents > good.priceCents) refundCents = good.priceCents;
      var feeCents = good.priceCents - refundCents;
      if (feeCents < 0) feeCents = 0;
      out[good.id] = ReturnRefund(
        refundCents: refundCents,
        feeCents: feeCents,
        occurredOn: refund?.on ?? good.returnedOn,
      );
    }
    return out;
  }

  int _walletBalance(Database db) {
    if (!_table(db, 'purse_entries') && !_table(db, 'goods')) return 0;
    final purseGone = _hasColumn(db, 'purse_entries', 'soft_deleted')
        ? 'AND e.soft_deleted = 0'
        : '';
    final goodGone = _hasColumn(db, 'goods', 'soft_deleted')
        ? 'AND g.soft_deleted = 0'
        : '';
    final enabled = _hasColumn(db, 'goods', 'enabled')
        ? 'AND IFNULL(g.enabled, 1) = 1'
        : '';
    var deposits = 0;
    if (_table(db, 'purse_entries')) {
      final rows = db.select('''
        SELECT e.amount_cents AS cents, e.note AS note, e.goods_id AS goods_id,
               g.enabled AS enabled
        FROM purse_entries e
        LEFT JOIN goods g ON g.id = e.goods_id
        WHERE e.kind = 'deposit' $purseGone
        ''');
      for (final row in rows) {
        if (_partnerNote(row['note'] as String?)) continue;
        if (row['goods_id'] != null &&
            row['enabled'] != null &&
            _int(row['enabled']) == 0) {
          continue;
        }
        deposits += _int(row['cents']);
      }
    }
    var goods = 0;
    if (_table(db, 'goods')) {
      final rows = db.select('''
        SELECT price_cents, for_whom, notes
        FROM goods g
        WHERE 1 = 1 $goodGone $enabled
        ''');
      for (final row in rows) {
        if (_outside(row['for_whom'] as String?, row['notes'] as String?)) {
          continue;
        }
        goods += _int(row['price_cents']);
      }
    }
    var fees = 0;
    if (_table(db, 'purse_entries')) {
      final rows = db.select('''
        SELECT e.amount_cents AS cents, e.goods_id AS goods_id, g.enabled AS enabled
        FROM purse_entries e
        LEFT JOIN goods g ON g.id = e.goods_id
        WHERE e.kind = 'withdraw'
          AND IFNULL(e.note, '') LIKE '%[return-fee]%'
          $purseGone
        ''');
      for (final row in rows) {
        if (row['goods_id'] != null &&
            row['enabled'] != null &&
            _int(row['enabled']) == 0) {
          continue;
        }
        fees += _int(row['cents']);
      }
    }
    return deposits - goods - fees;
  }

  bool _partnerNote(String? note) {
    final text = (note ?? '').trim().toLowerCase();
    // Partners added on the computer carry a hidden "[partner:id]" marker.
    if (text.contains('[partner:')) return true;
    return text == 'jackie' ||
        text == 'chuck' ||
        text.startsWith('jackie ') ||
        text.startsWith('chuck ');
  }

  String _incomeTitle(String? note) {
    final text = _incomeNote(note);
    if (text.isEmpty) return 'Wallet in';
    return text.split('\n').first.trim();
  }

  String _incomeNote(String? note) {
    return (note ?? '')
        .replaceAll('[return-refund]', '')
        .replaceAll('[return-fee]', '')
        .trim();
  }

  bool _markedCash(String? note) {
    final text = note ?? '';
    return text.contains('[return-refund]') || text.contains('[return-fee]');
  }

  void saveGood(GoodRow next) {
    final db = _require();
    final title = next.title.trim();
    if (title.isEmpty) {
      throw const FormatException('Title is required');
    }
    if (next.priceCents < 0) {
      throw const FormatException('Price must be zero or positive');
    }
    final date = next.purchasedOn.length >= 10
        ? next.purchasedOn.substring(0, 10)
        : '';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw const FormatException('Invalid purchase date');
    }
    final existing = db.select(
      '''
      SELECT price_cents, for_whom, notes
      FROM goods
      WHERE id = ? ${_hasColumn(db, 'goods', 'soft_deleted') ? 'AND soft_deleted = 0' : ''}
      ''',
      [next.id],
    );
    if (existing.isEmpty) {
      throw const FormatException('Good not found');
    }
    final old = existing.first;
    final wasWallet = !_outside(
      old['for_whom'] as String?,
      old['notes'] as String?,
    );
    final nowWallet = !next.outsideWallet;
    final sets = <String>[
      'title = ?',
      'price_cents = ?',
      'purchased_on = ?',
      'for_whom = ?',
      'category = ?',
      'url = ?',
      'notes = ?',
    ];
    final args = <Object?>[
      title,
      next.priceCents,
      date,
      next.whom == 'self' ? 'me' : next.whom,
      next.category,
      _blank(next.url),
      _blank(next.notes),
    ];
    if (_hasColumn(db, 'goods', 'image_data_url')) {
      sets.add('image_data_url = ?');
      args.add(_blank(next.imageDataUrl));
    }
    if (_hasColumn(db, 'goods', 'enabled')) {
      sets.add('enabled = ?');
      args.add(next.enabled ? 1 : 0);
    }
    if (_hasColumn(db, 'goods', 'arrived')) {
      sets.add('arrived = ?');
      args.add(next.arrived ? 1 : 0);
    }
    if (_hasColumn(db, 'goods', 'comment')) {
      sets.add('comment = ?');
      args.add(_blank(next.comment));
    }
    if (_hasColumn(db, 'goods', 'called_price_cents')) {
      sets.add('called_price_cents = ?');
      args.add(next.calledPriceCents);
    }
    sets.add("updated_at = datetime('now')");
    args.add(next.id);

    db.execute('BEGIN');
    try {
      db.execute('UPDATE goods SET ${sets.join(', ')} WHERE id = ?', args);
      _syncPurse(
        db,
        id: next.id,
        title: title,
        date: date,
        priceCents: next.priceCents,
        oldPrice: _int(old['price_cents']),
        wasWallet: wasWallet,
        nowWallet: nowWallet,
      );
      db.execute('COMMIT');
    } catch (error) {
      db.execute('ROLLBACK');
      rethrow;
    }
    refresh();
  }

  void _syncPurse(
    Database db, {
    required String id,
    required String title,
    required String date,
    required int priceCents,
    required int oldPrice,
    required bool wasWallet,
    required bool nowWallet,
  }) {
    if (!_table(db, 'purse_entries')) return;
    if (!wasWallet && !nowWallet) return;
    if (wasWallet && !nowWallet) {
      db.execute(
        '''
        UPDATE purse_entries
        SET soft_deleted = 1, updated_at = datetime('now')
        WHERE goods_id = ? AND soft_deleted = 0
        ''',
        [id],
      );
      return;
    }
    if (!wasWallet && nowWallet) {
      if (priceCents > 0) {
        db.execute(
          '''
          INSERT INTO purse_entries
            (id, kind, amount_cents, occurred_on, note, goods_id)
          VALUES (?, 'goods_debit', ?, ?, ?, ?)
          ''',
          [_entryId(), priceCents, date, title, id],
        );
      }
      return;
    }
    final delta = priceCents - oldPrice;
    if (delta > 0) {
      db.execute(
        '''
        INSERT INTO purse_entries
          (id, kind, amount_cents, occurred_on, note, goods_id)
        VALUES (?, 'goods_debit', ?, ?, ?, ?)
        ''',
        [_entryId(), delta, date, 'Price up · $title', id],
      );
    } else if (delta < 0) {
      db.execute(
        '''
        INSERT INTO purse_entries
          (id, kind, amount_cents, occurred_on, note, goods_id)
        VALUES (?, 'goods_credit', ?, ?, ?, ?)
        ''',
        [_entryId(), -delta, date, 'Price down · $title', id],
      );
    } else {
      db.execute(
        '''
        UPDATE purse_entries
        SET occurred_on = ?, note = ?, updated_at = datetime('now')
        WHERE goods_id = ? AND kind = 'goods_debit' AND soft_deleted = 0
          AND id = (
            SELECT id FROM purse_entries
            WHERE goods_id = ? AND kind = 'goods_debit' AND soft_deleted = 0
            ORDER BY created_at ASC LIMIT 1
          )
        ''',
        [date, title, id, id],
      );
    }
  }

  GoodRow _mapGood(Row row) {
    final title = (row['title'] as String?)?.trim();
    final called = row['called_price_cents'];
    return GoodRow(
      id: (row['id'] as String?) ?? '',
      title: title == null || title.isEmpty ? 'Untitled' : title,
      priceCents: _int(row['price_cents']),
      purchasedOn: (row['purchased_on'] as String?) ?? '',
      whom: (row['for_whom'] as String?) ?? 'me',
      category: (row['category'] as String?) ?? 'other',
      url: row['url'] as String?,
      notes: row['notes'] as String?,
      imageDataUrl: row['image_data_url'] as String?,
      returnedOn: row['returned_on'] as String?,
      enabled: row['enabled'] == null || _int(row['enabled']) != 0,
      arrived: row['arrived'] == null || _int(row['arrived']) != 0,
      comment: row['comment'] as String?,
      calledPriceCents: called == null ? null : _int(called),
    );
  }

  bool _outside(String? whom, String? notes) {
    return whom == 'self' || (notes ?? '').contains('[outside-wallet]');
  }

  String? _blank(String? value) {
    final text = value?.trim();
    if (text == null || text.isEmpty) return null;
    return text;
  }

  String _entryId() {
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final salt = Random().nextInt(1 << 20).toRadixString(36);
    return 'pse_$stamp$salt';
  }

  String _goodId() {
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final salt = Random().nextInt(1 << 20).toRadixString(36);
    return 'god_$stamp$salt';
  }

  String addGood(GoodRow next) {
    final db = _require();
    final title = next.title.trim();
    if (title.isEmpty) throw const FormatException('Title is required');
    if (next.priceCents < 0) {
      throw const FormatException('Price must be zero or positive');
    }
    final date = next.purchasedOn.length >= 10
        ? next.purchasedOn.substring(0, 10)
        : '';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw const FormatException('Invalid purchase date');
    }
    final person = next.whom == 'self' ? 'me' : next.whom.trim();
    if (person.isEmpty) {
      throw const FormatException('Choose who this is for');
    }
    final id = _goodId();
    final cols = <String>[
      'id',
      'title',
      'price_cents',
      'purchased_on',
      'for_whom',
      'category',
      'url',
      'notes',
    ];
    final args = <Object?>[
      id,
      title,
      next.priceCents,
      date,
      person,
      next.category,
      _blank(next.url),
      _blank(next.notes),
    ];
    if (_hasColumn(db, 'goods', 'image_data_url')) {
      cols.add('image_data_url');
      args.add(_blank(next.imageDataUrl));
    }
    if (_hasColumn(db, 'goods', 'enabled')) {
      cols.add('enabled');
      args.add(next.enabled ? 1 : 0);
    }
    if (_hasColumn(db, 'goods', 'arrived')) {
      cols.add('arrived');
      args.add(next.arrived ? 1 : 0);
    }
    if (_hasColumn(db, 'goods', 'comment')) {
      cols.add('comment');
      args.add(_blank(next.comment));
    }
    if (_hasColumn(db, 'goods', 'called_price_cents')) {
      cols.add('called_price_cents');
      args.add(next.calledPriceCents);
    }
    final marks = List.filled(cols.length, '?').join(', ');
    db.execute('BEGIN');
    try {
      db.execute(
        'INSERT INTO goods (${cols.join(', ')}) VALUES ($marks)',
        args,
      );
      if (!next.outsideWallet &&
          next.priceCents > 0 &&
          _table(db, 'purse_entries')) {
        db.execute(
          '''
          INSERT INTO purse_entries
            (id, kind, amount_cents, occurred_on, note, goods_id)
          VALUES (?, 'goods_debit', ?, ?, ?, ?)
          ''',
          [_entryId(), next.priceCents, date, title, id],
        );
      }
      db.execute('COMMIT');
    } catch (error) {
      db.execute('ROLLBACK');
      rethrow;
    }
    refresh();
    return id;
  }

  String addWalletIncome({
    required int amountCents,
    required String occurredOn,
    String? title,
  }) {
    final db = _require();
    final name = (title ?? '').trim();
    if (amountCents <= 0) {
      throw const FormatException('Amount must be positive');
    }
    if (name.isNotEmpty && _partnerNote(name)) {
      throw const FormatException(
        'Jackie and Chuck income stays on the computer.',
      );
    }
    final date = occurredOn.length >= 10 ? occurredOn.substring(0, 10) : '';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw const FormatException('Invalid date');
    }
    if (!_table(db, 'purse_entries')) {
      throw const FormatException('This ledger has no wallet.');
    }
    final id = _entryId();
    db.execute(
      '''
      INSERT INTO purse_entries (id, kind, amount_cents, occurred_on, note)
      VALUES (?, 'deposit', ?, ?, ?)
      ''',
      [id, amountCents, date, name.isEmpty ? null : name],
    );
    refresh();
    return id;
  }

  void updateWalletIncome({
    required String id,
    required int amountCents,
    required String occurredOn,
    String? title,
  }) {
    final db = _require();
    final name = (title ?? '').trim();
    if (amountCents <= 0) {
      throw const FormatException('Amount must be positive');
    }
    if (name.isNotEmpty && _partnerNote(name)) {
      throw const FormatException(
        'Jackie and Chuck income stays on the computer.',
      );
    }
    final date = occurredOn.length >= 10 ? occurredOn.substring(0, 10) : '';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw const FormatException('Invalid date');
    }
    final deleted = _hasColumn(db, 'purse_entries', 'soft_deleted')
        ? 'AND soft_deleted = 0'
        : '';
    final rows = db.select(
      '''
      SELECT kind, goods_id, note
      FROM purse_entries
      WHERE id = ? $deleted
      ''',
      [id],
    );
    if (rows.isEmpty) throw const FormatException('Income not found');
    final row = rows.first;
    final goodsId = '${row['goods_id'] ?? ''}'.trim();
    if (row['kind'] != 'deposit' || goodsId.isNotEmpty) {
      throw const FormatException('Only wallet income can be edited here.');
    }
    if (_markedCash(row['note'] as String?)) {
      throw const FormatException('This entry belongs to a return.');
    }
    db.execute(
      '''
      UPDATE purse_entries
      SET amount_cents = ?,
          occurred_on = ?,
          note = ?,
          updated_at = datetime('now')
      WHERE id = ? $deleted
      ''',
      [amountCents, date, name.isEmpty ? null : name, id],
    );
    refresh();
  }

  void setGoodArrived(String id, bool arrived) {
    final db = _require();
    if (!_hasColumn(db, 'goods', 'arrived')) _ensureArrived(db);
    final deleted = _hasColumn(db, 'goods', 'soft_deleted')
        ? 'AND soft_deleted = 0'
        : '';
    db.execute(
      '''
      UPDATE goods
      SET arrived = ?, updated_at = datetime('now')
      WHERE id = ? $deleted
      ''',
      [arrived ? 1 : 0, id],
    );
    refresh();
  }

  void deleteGoods(Iterable<String> ids) {
    final db = _require();
    final list = ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    if (list.isEmpty) return;
    final soft = _hasColumn(db, 'goods', 'soft_deleted');
    final purse = _table(db, 'purse_entries');
    final purseSoft = purse && _hasColumn(db, 'purse_entries', 'soft_deleted');
    db.execute('BEGIN');
    try {
      for (final id in list) {
        if (soft) {
          db.execute(
            '''
            UPDATE goods
            SET soft_deleted = 1, updated_at = datetime('now')
            WHERE id = ? AND soft_deleted = 0
            ''',
            [id],
          );
        } else {
          db.execute('DELETE FROM goods WHERE id = ?', [id]);
        }
        if (!purse) continue;
        if (purseSoft) {
          db.execute(
            '''
            UPDATE purse_entries
            SET soft_deleted = 1, updated_at = datetime('now')
            WHERE goods_id = ? AND soft_deleted = 0
            ''',
            [id],
          );
        } else {
          db.execute('DELETE FROM purse_entries WHERE goods_id = ?', [id]);
        }
      }
      db.execute('COMMIT');
    } catch (error) {
      db.execute('ROLLBACK');
      rethrow;
    }
    refresh();
  }

  List<GoodRow> _goods(Database db) {
    if (!_table(db, 'goods')) return const [];
    final where = _hasColumn(db, 'goods', 'soft_deleted')
        ? 'WHERE soft_deleted = 0'
        : '';
    final enabledCol = _hasColumn(db, 'goods', 'enabled') ? ', enabled' : '';
    final rows = db.select('''
      SELECT title, price_cents, purchased_on, for_whom$enabledCol
      FROM goods
      $where
      ORDER BY purchased_on DESC
      LIMIT 80
      ''');
    return rows
        .map(
          (row) => GoodRow(
            title: (row['title'] as String?)?.trim().isNotEmpty == true
                ? row['title'] as String
                : 'Untitled',
            priceCents: _int(row['price_cents']),
            purchasedOn: (row['purchased_on'] as String?) ?? '',
            whom: (row['for_whom'] as String?) ?? '',
            enabled: row['enabled'] == null || _int(row['enabled']) != 0,
          ),
        )
        .toList();
  }

  List<ProjectRow> _projects(Database db) {
    if (!_table(db, 'projects') || !_table(db, 'clients')) return const [];
    final archived = _hasColumn(db, 'projects', 'archived')
        ? 'WHERE p.archived = 0'
        : '';
    final rows = db.select('''
      SELECT p.name AS name, c.name AS client_name,
             COALESCE(p.project_type, '') AS project_type, p.id AS id
      FROM projects p
      JOIN clients c ON c.id = p.client_id
      $archived
      ORDER BY c.name COLLATE NOCASE, p.name COLLATE NOCASE
      ''');
    final nets = _projectNets(db);
    return rows
        .map(
          (row) => ProjectRow(
            name: (row['name'] as String?) ?? 'Project',
            clientName: (row['client_name'] as String?) ?? '',
            projectType: (row['project_type'] as String?) ?? '',
            releasedNetCents: nets[row['id'] as String] ?? 0,
          ),
        )
        .toList();
  }

  Map<String, int> _projectNets(Database db) {
    final nets = <String, int>{};
    if (!_table(db, 'milestones')) return nets;
    final rows = db.select('''
      SELECT project_id, gross_cents, transfer_fee_bps, account_fee_bps,
             fee_compound, status
      FROM milestones
      ''');
    for (final row in rows) {
      if (row['status'] != 'released') continue;
      final id = row['project_id'] as String;
      nets[id] = (nets[id] ?? 0) + _net(row);
    }
    return nets;
  }

  List<ClientRollup> _clients(Database db) {
    final byKey = <String, _ClientAcc>{};
    for (final project in _projects(db)) {
      final key = project.clientName.trim().toLowerCase();
      if (key.isEmpty) continue;
      final acc = byKey.putIfAbsent(
        key,
        () => _ClientAcc(project.clientName.trim()),
      );
      acc.projectCount += 1;
      acc.releasedNetCents += project.releasedNetCents;
    }
    final list = byKey.values
        .map(
          (acc) => ClientRollup(
            name: acc.name,
            releasedNetCents: acc.releasedNetCents,
            projectCount: acc.projectCount,
          ),
        )
        .toList();
    list.sort((a, b) {
      final byMoney = b.releasedNetCents.compareTo(a.releasedNetCents);
      if (byMoney != 0) return byMoney;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  int _releasedNet(Database db) {
    if (!_table(db, 'milestones')) return 0;
    final rows = db.select('''
      SELECT gross_cents, transfer_fee_bps, account_fee_bps, fee_compound, status
      FROM milestones
      ''');
    var sum = 0;
    for (final row in rows) {
      if (row['status'] == 'released') sum += _net(row);
    }
    return sum;
  }

  int _net(Row row) {
    final gross = _int(row['gross_cents']);
    final transfer = _fee(gross, _int(row['transfer_fee_bps']));
    final compound = _int(row['fee_compound']) == 1;
    if (compound) {
      final after = gross - transfer;
      return after - _fee(after, _int(row['account_fee_bps']));
    }
    return gross - transfer - _fee(gross, _int(row['account_fee_bps']));
  }

  int _fee(int gross, int bps) => ((gross * bps) / 10000).round();

  int _int(Object? value) {
    if (value is int) return value;
    if (value is BigInt) return value.toInt();
    if (value is num) return value.round();
    return 0;
  }

  void _execScript(Database db, String script) {
    for (final statement in _splitSql(_stripSqlComments(script))) {
      db.execute(statement);
    }
  }

  List<String> _splitSql(String sql) {
    final statements = <String>[];
    final buf = StringBuffer();
    var inQuote = false;
    for (var i = 0; i < sql.length; i++) {
      final char = sql[i];
      if (char == "'") {
        if (inQuote && i + 1 < sql.length && sql[i + 1] == "'") {
          buf.write("''");
          i++;
          continue;
        }
        inQuote = !inQuote;
        buf.write(char);
        continue;
      }
      if (char == ';' && !inQuote) {
        final text = buf.toString().trim();
        if (text.isNotEmpty) statements.add(text);
        buf.clear();
        continue;
      }
      buf.write(char);
    }
    final tail = buf.toString().trim();
    if (tail.isNotEmpty) statements.add(tail);
    return statements;
  }

  String _stripSqlComments(String sql) {
    final buf = StringBuffer();
    var i = 0;
    while (i < sql.length) {
      final next = i + 1 < sql.length ? sql[i + 1] : '';
      if (sql[i] == '-' && next == '-') {
        while (i < sql.length && sql[i] != '\n') {
          i++;
        }
        continue;
      }
      if (sql[i] == '/' && next == '*') {
        i += 2;
        while (i + 1 < sql.length && !(sql[i] == '*' && sql[i + 1] == '/')) {
          i++;
        }
        i = (i + 2).clamp(0, sql.length);
        buf.write(' ');
        continue;
      }
      buf.write(sql[i]);
      i++;
    }
    return buf.toString();
  }

  void dispose() {
    _db?.close();
    _db = null;
  }
}

class _ClientAcc {
  _ClientAcc(this.name);
  final String name;
  int releasedNetCents = 0;
  int projectCount = 0;
}
