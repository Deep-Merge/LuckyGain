import 'package:sqlite3/sqlite3.dart';

const _goodsFields = [
  'title',
  'price_cents',
  'purchased_on',
  'for_whom',
  'category',
  'url',
  'notes',
  'image_data_url',
  'returned_on',
  'enabled',
  'comment',
  'called_price_cents',
  'arrived',
  'soft_deleted',
  'created_at',
  'updated_at',
];

const _purseFields = [
  'id',
  'kind',
  'amount_cents',
  'occurred_on',
  'note',
  'goods_id',
  'soft_deleted',
  'created_at',
  'updated_at',
];

class SyncChange {
  const SyncChange({required this.title, required this.action});

  final String title;
  final String action;
}

class SyncCounts {
  const SyncCounts({
    required this.inserted,
    required this.updated,
    required this.unchanged,
    this.changes = const [],
  });

  final int inserted;
  final int updated;
  final int unchanged;
  final List<SyncChange> changes;
}

List<Map<String, dynamic>> syncCatalog(Database db) {
  final rows = db.select(
    '''
    SELECT id, title, price_cents, purchased_on, for_whom, updated_at, soft_deleted,
           category, url, notes, returned_on, enabled, comment, called_price_cents,
           arrived, image_data_url
    FROM goods
    ''',
  );
  return [
    for (final row in rows)
      if ('${row['id'] ?? ''}'.trim().isNotEmpty)
        {
          'id': '${row['id']}'.trim(),
          'updatedAt': '${row['updated_at'] ?? ''}',
          'deleted': row['soft_deleted'] == 1,
          'title': '${row['title'] ?? ''}',
          'purchasedOn': '${row['purchased_on'] ?? ''}',
          'priceCents': row['price_cents'] ?? 0,
          'forWhom': '${row['for_whom'] ?? ''}',
          'snap': _snap(row),
        },
  ];
}

List<Map<String, dynamic>> syncCash(Database db) {
  if (db
      .select(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='purse_entries' LIMIT 1",
      )
      .isEmpty) {
    return const [];
  }
  final rows = db.select(
    "SELECT * FROM purse_entries WHERE IFNULL(goods_id, '') = ''",
  );
  return [for (final row in rows) _plain(row)];
}

void applyIncomingCash(
  Database db,
  List<Map<String, dynamic>> entries, {
  bool replace = false,
}) {
  if (entries.isEmpty && !replace) return;
  db.execute('BEGIN');
  try {
    for (final raw in entries) {
      final row = Map<String, dynamic>.from(raw);
      final goodsId = '${row['goods_id'] ?? ''}'.trim();
      if (goodsId.isNotEmpty) continue;
      final id = '${row['id'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      final current = db.select(
        'SELECT updated_at FROM purse_entries WHERE id = ?',
        [id],
      );
      final incomingAt = '${row['updated_at'] ?? ''}';
      if (current.isEmpty) {
        final twin = db.select(
          '''
          SELECT id FROM purse_entries
          WHERE IFNULL(goods_id, '') = ''
            AND kind = ?
            AND amount_cents = ?
            AND occurred_on = ?
            AND IFNULL(note, '') = ?
            AND IFNULL(soft_deleted, 0) = 0
          LIMIT 1
          ''',
          [row['kind'], row['amount_cents'] ?? 0, row['occurred_on'], row['note'] ?? ''],
        );
        if (twin.isNotEmpty) continue;
        _insert(db, 'purse_entries', _purseFields, {...row, 'id': id, 'goods_id': null});
        continue;
      }
      if (incomingAt.compareTo('${current.first['updated_at'] ?? ''}') <= 0) {
        continue;
      }
      final names = [
        for (final field in _purseFields)
          if (field != 'id' && row.containsKey(field)) field,
      ];
      if (names.isEmpty) continue;
      db.execute(
        'UPDATE purse_entries SET ${names.map((name) => '$name = ?').join(', ')} WHERE id = ?',
        [for (final name in names) name == 'goods_id' ? null : row[name], id],
      );
    }
    db.execute('COMMIT');
  } catch (error) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

List<Map<String, dynamic>> syncRecords(Database db, List<String> ids) {
  final records = <Map<String, dynamic>>[];
  for (final id in ids) {
    final goods = db.select('SELECT * FROM goods WHERE id = ?', [id]);
    if (goods.isEmpty) continue;
    final purse = db.select(
      'SELECT * FROM purse_entries WHERE goods_id = ?',
      [id],
    );
    records.add({
      'good': _plain(goods.first),
      'purse': [for (final row in purse) _plain(row)],
    });
  }
  return records;
}

SyncCounts applyIncomingGoods(
  Database db,
  List<Map<String, dynamic>> records, {
  Set<String> peerIds = const {},
}) {
  // Goods the computer also has by id are never twins; identical purchases
  // stay separate goods.
  final notTwins = <String>{
    ...peerIds,
    for (final record in records)
      '${(record['good'] as Map?)?['id'] ?? ''}'.trim(),
  };
  var inserted = 0;
  var updated = 0;
  var unchanged = 0;
  final changes = <SyncChange>[];
  db.execute('BEGIN');
  try {
    for (final record in records) {
      final good = Map<String, dynamic>.from(record['good'] as Map);
      final id = '${good['id'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      var current = db.select('SELECT * FROM goods WHERE id = ?', [id]);
      if (current.isEmpty) {
        final twinId = _findTwin(db, good, notTwins);
        if (twinId != null) {
          notTwins.add(twinId);
          current = db.select('SELECT * FROM goods WHERE id = ?', [twinId]);
        }
      }
      final purse = [
        for (final row in (record['purse'] as List? ?? const []))
          Map<String, dynamic>.from(row as Map),
      ];
      if (current.isEmpty) {
        if (good['soft_deleted'] == 1) {
          unchanged += 1;
          continue;
        }
        _insert(db, 'goods', ['id', ..._goodsFields], {...good, 'id': id});
        _replacePurse(db, id, purse);
        inserted += 1;
        changes.add(SyncChange(title: _goodTitle(good), action: 'added'));
        continue;
      }
      final keepId = '${current.first['id'] ?? id}'.trim();
      final incomingAt = '${good['updated_at'] ?? ''}';
      final localAt = '${current.first['updated_at'] ?? ''}';
      if (incomingAt.compareTo(localAt) > 0) {
        if (_sameGood(current.first, good)) {
          unchanged += 1;
          continue;
        }
        _update(db, good, keepId);
        _replacePurse(db, keepId, purse);
        updated += 1;
        changes.add(SyncChange(title: _goodTitle(good), action: 'updated'));
      } else {
        unchanged += 1;
      }
    }
    db.execute('COMMIT');
  } catch (error) {
    db.execute('ROLLBACK');
    rethrow;
  }
  return SyncCounts(
    inserted: inserted,
    updated: updated,
    unchanged: unchanged,
    changes: changes,
  );
}

String _snap(Map<String, Object?> row) {
  final enabled = row['enabled'] == 0 || row['enabled'] == false ? '0' : '1';
  final arrived = row['arrived'] == 0 || row['arrived'] == false ? '0' : '1';
  return [
    '${row['title'] ?? ''}'.trim().toLowerCase(),
    '${row['purchased_on'] ?? ''}'.trim(),
    '${row['price_cents'] ?? ''}',
    '${row['for_whom'] ?? ''}'.trim().toLowerCase(),
    row['soft_deleted'] == 1 ? '1' : '0',
    '${row['category'] ?? ''}'.trim(),
    '${row['url'] ?? ''}'.trim(),
    '${row['notes'] ?? ''}'.trim(),
    '${row['returned_on'] ?? ''}'.trim(),
    enabled,
    '${row['comment'] ?? ''}'.trim(),
    '${row['called_price_cents'] ?? ''}',
    arrived,
    _photoMark(row['image_data_url']),
  ].join('\t');
}

String _photoMark(Object? image) {
  final value = '${image ?? ''}'.trim();
  if (value.isEmpty) return '';
  var hash = 2166136261;
  for (final unit in value.codeUnits) {
    hash = (hash ^ unit) & 0xFFFFFFFF;
    hash = (hash * 16777619) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16);
}

bool _sameGood(Map<String, Object?> local, Map<String, dynamic> incoming) {
  const keys = [
    'title',
    'price_cents',
    'purchased_on',
    'for_whom',
    'category',
    'url',
    'notes',
    'returned_on',
    'enabled',
    'comment',
    'called_price_cents',
    'arrived',
    'soft_deleted',
    'image_data_url',
  ];
  for (final key in keys) {
    if (_norm(local[key]) != _norm(incoming[key])) return false;
  }
  return true;
}

String _norm(Object? value) {
  if (value == null) return '';
  if (value is bool) return value ? '1' : '0';
  return '$value'.trim();
}

String _goodTitle(Map<String, dynamic> good) {
  final title = '${good['title'] ?? ''}'.trim();
  return title.isEmpty ? 'Untitled' : title;
}

/// The same good saved here under another id, skipping [notTwins].
String? _findTwin(
  Database db,
  Map<String, dynamic> good,
  Set<String> notTwins,
) {
  final title = '${good['title'] ?? ''}'.trim();
  final purchasedOn = '${good['purchased_on'] ?? ''}'.trim();
  if (title.isEmpty || purchasedOn.isEmpty) return null;
  final rows = db.select(
    '''
    SELECT id FROM goods
    WHERE lower(trim(title)) = lower(?)
      AND purchased_on = ?
      AND price_cents = ?
      AND lower(trim(for_whom)) = lower(?)
    ORDER BY created_at, id
    ''',
    [
      title,
      purchasedOn,
      good['price_cents'] ?? 0,
      '${good['for_whom'] ?? ''}'.trim(),
    ],
  );
  for (final row in rows) {
    final id = '${row['id']}';
    if (!notTwins.contains(id)) return id;
  }
  return null;
}

Map<String, dynamic> _plain(Map<String, Object?> row) {
  return {for (final entry in row.entries) entry.key: entry.value};
}

void _insert(
  Database db,
  String table,
  List<String> fields,
  Map<String, dynamic> row,
) {
  final names = [for (final field in fields) if (row.containsKey(field)) field];
  if (names.isEmpty) return;
  db.execute(
    'INSERT INTO $table (${names.join(', ')}) VALUES (${List.filled(names.length, '?').join(', ')})',
    [for (final name in names) row[name]],
  );
}

void _update(Database db, Map<String, dynamic> good, String id) {
  final names = [
    for (final field in _goodsFields)
      if (good.containsKey(field)) field,
  ];
  if (names.isEmpty) return;
  db.execute(
    'UPDATE goods SET ${names.map((name) => '$name = ?').join(', ')} WHERE id = ?',
    [for (final name in names) good[name], id],
  );
}

void _replacePurse(Database db, String goodsId, List<Map<String, dynamic>> rows) {
  if (rows.isEmpty) return;
  db.execute('DELETE FROM purse_entries WHERE goods_id = ?', [goodsId]);
  for (final row in rows) {
    var id = row['id'] as String? ?? '';
    if (id.isEmpty) continue;
    final taken = db.select('SELECT id FROM purse_entries WHERE id = ?', [id]);
    if (taken.isNotEmpty) id = '${id}_m';
    _insert(db, 'purse_entries', _purseFields, {...row, 'id': id, 'goods_id': goodsId});
  }
}
