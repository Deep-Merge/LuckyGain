import 'package:sqlite3/sqlite3.dart';

import '../money.dart';

/// A "for whom" choice on goods. The list is managed on the computer
/// (Settings → For whom) and arrives on the phone with each sync.
class WhomOption {
  const WhomOption({
    required this.id,
    required this.label,
    this.color = '#B8A07E',
    this.sortOrder = 0,
    this.active = true,
  });

  final String id;
  final String label;
  final String color;
  final int sortOrder;
  final bool active;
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
      '''SELECT id, label, color, sort_order, active FROM goods_recipients
         ORDER BY active DESC, sort_order ASC, created_at ASC''',
    ))
      WhomOption(
        id: '${row['id']}',
        label: '${row['label']}',
        color: '${row['color'] ?? '#B8A07E'}',
        sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
        active: (row['active'] as num?)?.toInt() != 0,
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

/// Replace the phone's list with the computer's (sent in the sync hello).
void saveSyncedRecipients(Database db, List<dynamic> incoming) {
  ensureRecipientsTable(db);
  db.execute('BEGIN');
  try {
    for (final raw in incoming) {
      if (raw is! Map) continue;
      final id = '${raw['id'] ?? ''}'.trim();
      final label = '${raw['label'] ?? ''}'.trim();
      if (id.isEmpty || label.isEmpty || id == 'self') continue;
      db.execute(
        '''INSERT INTO goods_recipients (id, label, color, sort_order, active)
           VALUES (?, ?, ?, ?, ?)
           ON CONFLICT(id) DO UPDATE SET
             label = excluded.label, color = excluded.color,
             sort_order = excluded.sort_order, active = excluded.active,
             updated_at = datetime('now')''',
        [
          id,
          label,
          '${raw['color'] ?? '#B8A07E'}',
          (raw['sortOrder'] as num?)?.toInt() ?? 0,
          raw['active'] == false ? 0 : 1,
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
