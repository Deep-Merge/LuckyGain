import 'package:sqlite3/sqlite3.dart';

import '../money.dart';

/// A "for whom" choice on goods. The list is managed on the computer
/// on either device (Settings → For whom) and merged on each sync.
class WhomOption {
  const WhomOption({
    required this.id,
    required this.label,
    this.color = '#B8A07E',
    this.sortOrder = 0,
    this.active = true,
    this.updatedAt = '',
  });

  final String id;
  final String label;
  final String color;
  final int sortOrder;
  final bool active;

  /// SQLite datetime('now') text; the newest edit wins when syncing.
  final String updatedAt;
}

/// The original fixed list; ids match existing goods.for_whom values.
const defaultWhomOptions = <WhomOption>[
  WhomOption(id: 'me', label: 'Me', color: '#D4B06A', sortOrder: 0),
  WhomOption(id: 'jackie', label: 'Jackie', color: '#7EB892', sortOrder: 1),
  WhomOption(id: 'family', label: 'Family', color: '#C4A88A', sortOrder: 2),
  WhomOption(id: 'chuck', label: 'Chuck', color: '#8FA7C4', sortOrder: 3),
];

const _goodsDdl = '''
  CREATE TABLE goods_v3 (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    price_cents INTEGER NOT NULL CHECK (price_cents >= 0),
    purchased_on TEXT NOT NULL,
    for_whom TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'other',
    url TEXT,
    notes TEXT,
    image_data_url TEXT,
    returned_on TEXT,
    enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0,1)),
    arrived INTEGER NOT NULL DEFAULT 1 CHECK (arrived IN (0,1)),
    comment TEXT,
    called_price_cents INTEGER CHECK (called_price_cents IS NULL OR called_price_cents >= 0),
    soft_deleted INTEGER NOT NULL DEFAULT 0 CHECK (soft_deleted IN (0,1)),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
  )
''';

List<String> _columns(Database db, String table) => [
      for (final row in db.select('PRAGMA table_info($table)'))
        '${row['name']}',
    ];

bool _hasTable(Database db, String name) => db.select(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1",
      [name],
    ).isNotEmpty;

/// Drop the fixed for_whom CHECK so goods can use any whom from the list.
/// Every existing column is copied and the row count is verified; any
/// problem rolls back and leaves the table as it was.
void dropGoodsWhomCheck(Database db) {
  if (!_hasTable(db, 'goods')) return;
  final rows = db.select(
    "SELECT sql FROM sqlite_master WHERE type='table' AND name='goods'",
  );
  final sql = rows.isEmpty ? '' : '${rows.first['sql'] ?? ''}';
  if (!RegExp(r'for_whom[^,]*CHECK', caseSensitive: false).hasMatch(sql)) {
    return;
  }

  final oldCols = _columns(db, 'goods');
  db.execute('PRAGMA foreign_keys = OFF;');
  db.execute('BEGIN');
  try {
    db.execute('DROP TABLE IF EXISTS goods_v3');
    db.execute(_goodsDdl);
    final newCols = _columns(db, 'goods_v3').toSet();
    for (final col in oldCols) {
      if (!newCols.contains(col)) {
        db.execute('ALTER TABLE goods_v3 ADD COLUMN "$col"');
      }
    }
    final cols = oldCols.map((c) => '"$c"').join(', ');
    db.execute('INSERT INTO goods_v3 ($cols) SELECT $cols FROM goods');
    final before = db.select('SELECT COUNT(*) AS n FROM goods').first['n'];
    final after = db.select('SELECT COUNT(*) AS n FROM goods_v3').first['n'];
    if (before != after) {
      throw StateError('Goods rebuild copied $after of $before rows');
    }
    db.execute('DROP TABLE goods');
    db.execute('ALTER TABLE goods_v3 RENAME TO goods');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_goods_purchased ON goods(purchased_on)',
    );
    db.execute('CREATE INDEX IF NOT EXISTS idx_goods_whom ON goods(for_whom)');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_goods_category ON goods(category)',
    );
    db.execute('COMMIT');
  } catch (_) {
    try {
      db.execute('ROLLBACK');
    } catch (_) {}
  } finally {
    db.execute('PRAGMA foreign_keys = ON;');
  }
}

void ensureRecipientsTable(Database db) {
  db.execute('''
    CREATE TABLE IF NOT EXISTS goods_recipients (
      id TEXT PRIMARY KEY,
      label TEXT NOT NULL,
      color TEXT NOT NULL DEFAULT '#B8A07E',
      sort_order INTEGER NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      updated_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
  ''');
  for (final r in defaultWhomOptions) {
    db.execute(
      '''INSERT OR IGNORE INTO goods_recipients (id, label, color, sort_order, active)
         VALUES (?, ?, ?, ?, 1)''',
      [r.id, r.label, r.color, r.sortOrder],
    );
  }
}

/// Active first, by sort order. Whoms used on goods but missing from the
/// table are added as inactive so their labels resolve.
List<WhomOption> loadWhomOptions(Database db) {
  if (!_hasTable(db, 'goods_recipients')) return defaultWhomOptions;
  final list = <WhomOption>[
    for (final row in db.select(
      '''SELECT id, label, color, sort_order, active, updated_at FROM goods_recipients
         ORDER BY active DESC, sort_order ASC, created_at ASC''',
    ))
      WhomOption(
        id: '${row['id']}',
        label: '${row['label']}',
        color: '${row['color'] ?? '#B8A07E'}',
        sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
        active: (row['active'] as num?)?.toInt() != 0,
        updatedAt: '${row['updated_at'] ?? ''}',
      ),
  ];
  final known = {for (final r in list) r.id};
  if (_hasTable(db, 'goods')) {
    for (final row in db.select(
      'SELECT DISTINCT for_whom AS w FROM goods WHERE soft_deleted = 0',
    )) {
      final w = '${row['w'] ?? ''}';
      if (w.isEmpty || w == 'self' || known.contains(w)) continue;
      known.add(w);
      list.add(WhomOption(id: w, label: whomLabel(w), active: false));
    }
  }
  return list;
}

/// Merge a peer's list (sent in the sync hello). With `updatedAt`, the newer
/// edit of each person wins, so names changed on either device survive.
/// Without it (older computer app), the computer's copy replaces ours.
void saveSyncedRecipients(Database db, List<dynamic> incoming) {
  ensureRecipientsTable(db);
  final local = {
    for (final row in db.select('SELECT id, updated_at FROM goods_recipients'))
      '${row['id']}': '${row['updated_at'] ?? ''}',
  };
  db.execute('BEGIN');
  try {
    for (final raw in incoming) {
      if (raw is! Map) continue;
      final id = '${raw['id'] ?? ''}'.trim();
      final label = '${raw['label'] ?? ''}'.trim();
      if (id.isEmpty || label.isEmpty || id == 'self') continue;
      final stamp = '${raw['updatedAt'] ?? ''}'.trim();
      final mine = local[id];
      if (mine != null && stamp.isNotEmpty && stamp.compareTo(mine) <= 0) {
        continue;
      }
      final active = raw['active'] == false && id != defaultWhomId ? 0 : 1;
      db.execute(
        '''INSERT INTO goods_recipients (id, label, color, sort_order, active, updated_at)
           VALUES (?, ?, ?, ?, ?, COALESCE(?, datetime('now')))
           ON CONFLICT(id) DO UPDATE SET
             label = excluded.label, color = excluded.color,
             sort_order = excluded.sort_order, active = excluded.active,
             updated_at = excluded.updated_at''',
        [
          id,
          label,
          '${raw['color'] ?? '#B8A07E'}',
          (raw['sortOrder'] as num?)?.toInt() ?? 0,
          active,
          stamp.isEmpty ? null : stamp,
        ],
      );
    }
    db.execute('COMMIT');
  } catch (_) {
    try {
      db.execute('ROLLBACK');
    } catch (_) {}
    rethrow;
  }
}

/// The phone's list for the sync hello (stored rows only).
List<Map<String, Object>> recipientsForSync(Database db) {
  ensureRecipientsTable(db);
  return [
    for (final row in db.select(
      '''SELECT id, label, color, sort_order, active, updated_at
         FROM goods_recipients ORDER BY sort_order ASC''',
    ))
      {
        'id': '${row['id']}',
        'label': '${row['label']}',
        'color': '${row['color'] ?? '#B8A07E'}',
        'sortOrder': (row['sort_order'] as num?)?.toInt() ?? 0,
        'active': (row['active'] as num?)?.toInt() != 0,
        'updatedAt': '${row['updated_at'] ?? ''}',
      },
  ];
}

/// Fallback whom; cannot be removed.
const defaultWhomId = 'me';

const _palette = [
  '#D4B06A',
  '#7EB892',
  '#C4A88A',
  '#8FA7C4',
  '#C98A9A',
  '#9C8FC4',
  '#6FB3B0',
  '#D49A6A',
  '#A3B86C',
  '#B8A07E',
];

String _cleanLabel(String input) {
  final v = input.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (v.isEmpty) throw const FormatException('Enter a name');
  if (v.length > 40) throw const FormatException('Name is too long (max 40)');
  return v;
}

String _slug(String label) => label
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

/// Add a person, or bring back a removed one with the same name.
WhomOption addWhom(Database db, String input) {
  ensureRecipientsTable(db);
  final label = _cleanLabel(input);
  final all = loadWhomOptions(db);
  final same = all
      .where((r) => r.label.toLowerCase() == label.toLowerCase())
      .firstOrNull;
  if (same != null && same.active) {
    throw FormatException('“$label” already exists');
  }
  final orders = [for (final r in all) if (r.active) r.sortOrder];
  final next = orders.isEmpty ? 0 : orders.reduce((a, b) => a > b ? a : b) + 1;
  if (same != null) {
    db.execute(
      '''INSERT INTO goods_recipients (id, label, color, sort_order, active)
         VALUES (?, ?, ?, ?, 1)
         ON CONFLICT(id) DO UPDATE SET active = 1, label = excluded.label,
           sort_order = excluded.sort_order, updated_at = datetime('now')''',
      [same.id, label, same.color, next],
    );
    return WhomOption(
      id: same.id,
      label: label,
      color: same.color,
      sortOrder: next,
    );
  }
  final ids = {for (final r in all) r.id};
  var id = _slug(label);
  if (id.length > 32) id = id.substring(0, 32);
  final reserved = id.isEmpty || id == 'self' || id == 'all';
  if (reserved || ids.contains(id)) {
    final tag = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    id = '${reserved ? 'w' : id}_${tag.substring(tag.length - 6)}';
  }
  final color = _palette[all.length % _palette.length];
  db.execute(
    '''INSERT INTO goods_recipients (id, label, color, sort_order, active)
       VALUES (?, ?, ?, ?, 1)''',
    [id, label, color, next],
  );
  return WhomOption(id: id, label: label, color: color, sortOrder: next);
}

void renameWhom(Database db, String id, String input) {
  ensureRecipientsTable(db);
  final label = _cleanLabel(input);
  final clash = db.select(
    '''SELECT 1 FROM goods_recipients
       WHERE lower(label) = lower(?) AND id <> ? AND active = 1 LIMIT 1''',
    [label, id],
  );
  if (clash.isNotEmpty) throw FormatException('“$label” already exists');
  db.execute(
    '''INSERT INTO goods_recipients (id, label, sort_order, active)
       VALUES (?, ?, 9999, 1)
       ON CONFLICT(id) DO UPDATE SET label = excluded.label,
         updated_at = datetime('now')''',
    [id, label],
  );
}

/// Hide from pickers. Goods already tagged keep their whom and label.
void removeWhom(Database db, String id) {
  if (id == defaultWhomId) {
    throw const FormatException('“Me” cannot be removed');
  }
  db.execute(
    '''UPDATE goods_recipients SET active = 0, updated_at = datetime('now')
       WHERE id = ?''',
    [id],
  );
}

void moveWhom(Database db, String id, int direction) {
  final active = [
    for (final r in loadWhomOptions(db))
      if (r.active) r.id,
  ];
  final i = active.indexOf(id);
  final j = i + direction;
  if (i < 0 || j < 0 || j >= active.length) return;
  active[i] = active[j];
  active[j] = id;
  db.execute('BEGIN');
  try {
    for (var k = 0; k < active.length; k++) {
      db.execute(
        '''UPDATE goods_recipients
           SET sort_order = ?, updated_at = datetime('now')
           WHERE id = ? AND sort_order <> ?''',
        [k, active[k], k],
      );
    }
    db.execute('COMMIT');
  } catch (_) {
    try {
      db.execute('ROLLBACK');
    } catch (_) {}
    rethrow;
  }
}

/// Live goods per whom ('self' counts as 'me').
Map<String, int> whomUsage(Database db) {
  if (!_hasTable(db, 'goods')) return const {};
  return {
    for (final row in db.select(
      '''SELECT CASE WHEN for_whom = 'self' THEN 'me' ELSE for_whom END AS w,
                COUNT(*) AS n FROM goods WHERE soft_deleted = 0 GROUP BY w''',
    ))
      '${row['w']}': (row['n'] as num).toInt(),
  };
}
