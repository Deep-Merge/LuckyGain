import 'package:flutter_test/flutter_test.dart';
import 'package:luckygain_mobile/db/recipients.dart';
import 'package:luckygain_mobile/money.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('drops the whom CHECK, keeps rows, and syncs labels', () {
    final db = sqlite3.openInMemory();
    db.execute('''
      CREATE TABLE goods (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        price_cents INTEGER NOT NULL,
        purchased_on TEXT NOT NULL,
        for_whom TEXT NOT NULL CHECK (for_whom IN ('me','jackie','family','chuck','self')),
        category TEXT NOT NULL DEFAULT 'other',
        comment TEXT,
        called_price_cents INTEGER,
        soft_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        updated_at TEXT NOT NULL DEFAULT (datetime('now'))
      )
    ''');
    db.execute(
      "INSERT INTO goods (id, title, price_cents, purchased_on, for_whom, comment, called_price_cents) "
      "VALUES ('g1','Coat',12900,'2026-10-01','jackie','hi',9900)",
    );
    final before = db.select('SELECT * FROM goods').first;

    dropGoodsWhomCheck(db);
    ensureRecipientsTable(db);

    final after = db.select('SELECT * FROM goods').first;
    for (final key in before.keys) {
      expect(after[key], before[key], reason: key);
    }
    db.execute(
      "INSERT INTO goods (id, title, price_cents, purchased_on, for_whom) "
      "VALUES ('g2','Tea',800,'2026-11-01','mom')",
    );

    saveSyncedRecipients(db, [
      {'id': 'me', 'label': 'Me', 'sortOrder': 0, 'active': true},
      {'id': 'mom', 'label': 'Mom', 'sortOrder': 1, 'active': true},
      {'id': 'chuck', 'label': 'Chuck', 'sortOrder': 2, 'active': false},
    ]);
    final options = loadWhomOptions(db);
    expect(options.where((o) => o.active).map((o) => o.id),
        containsAll(['me', 'mom']));
    expect(options.firstWhere((o) => o.id == 'chuck').active, isFalse);
    whomLabelOverrides
      ..clear()
      ..addAll({for (final o in options) o.id: o.label});
    expect(whomLabel('mom'), 'Mom');
    db.close();
  });
}
