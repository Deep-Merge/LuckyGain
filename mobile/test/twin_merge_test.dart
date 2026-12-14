import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luckygain_mobile/sync/goods_merge.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('a second identical purchase is added, not merged into the first', () {
    final db = sqlite3.openInMemory();
    db.execute(File('assets/db/schema.sql').readAsStringSync());
    Map<String, dynamic> eyemask(String id, String at) => {
          'id': id,
          'title': 'Eyemask',
          'price_cents': 19900,
          'purchased_on': '2026-06-18',
          'for_whom': 'jackie',
          'enabled': 1,
          'arrived': 1,
          'soft_deleted': 0,
          'created_at': '2026-08-09 02:51:24',
          'updated_at': at,
        };
    applyIncomingGoods(db, [
      {'good': eyemask('a', '2026-08-09 03:37:08'), 'purse': const []},
    ]);
    final took = applyIncomingGoods(
      db,
      [
        {'good': eyemask('b', '2026-08-09 03:37:23'), 'purse': const []},
      ],
      peerIds: {'a', 'b'},
    );
    expect(took.inserted, 1);
    final ids = [for (final r in db.select('SELECT id FROM goods ORDER BY id')) r['id']];
    expect(ids, ['a', 'b']);
    db.close();
  });
}
