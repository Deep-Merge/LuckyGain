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

  test('phone edits survive sync; newer computer edits win', () {
    final db = sqlite3.openInMemory();
    ensureRecipientsTable(db);
    db.execute("UPDATE goods_recipients SET updated_at = '2026-12-01 00:00:00'");

    final added = addWhom(db, 'Aunt May');
    expect(added.id, 'aunt_may');
    expect(() => addWhom(db, 'aunt may'), throwsFormatException);
    renameWhom(db, 'jackie', 'Jacqueline');
    db.execute(
      "UPDATE goods_recipients SET updated_at = '2026-12-10 00:00:00' WHERE id = 'jackie'",
    );
    removeWhom(db, 'chuck');
    expect(() => removeWhom(db, 'me'), throwsFormatException);

    // Computer: older Jackie edit (ignored), newer Family edit (wins), new Tom.
    saveSyncedRecipients(db, [
      {'id': 'jackie', 'label': 'Jackie', 'active': true, 'updatedAt': '2026-12-05 00:00:00'},
      {'id': 'family', 'label': 'Home', 'active': true, 'updatedAt': '2026-12-12 00:00:00'},
      {'id': 'tom', 'label': 'Tom', 'sortOrder': 9, 'active': true, 'updatedAt': '2026-12-12 00:00:00'},
      {'id': 'me', 'label': 'Me', 'active': false, 'updatedAt': '2026-12-30 00:00:00'},
    ]);
    final byId = {for (final o in loadWhomOptions(db)) o.id: o};
    expect(byId['jackie']!.label, 'Jacqueline');
    expect(byId['family']!.label, 'Home');
    expect(byId['tom']!.active, isTrue);
    expect(byId['chuck']!.active, isFalse);
    expect(byId['me']!.active, isTrue);
    expect(byId['aunt_may']!.active, isTrue);

    final sent = recipientsForSync(db);
    expect(sent.firstWhere((r) => r['id'] == 'jackie')['updatedAt'],
        '2026-12-10 00:00:00');

    final order = [for (final o in loadWhomOptions(db)) if (o.active) o.id];
    moveWhom(db, order[1], -1);
    final after = [for (final o in loadWhomOptions(db)) if (o.active) o.id];
    expect(after.first, order[1]);
    db.close();
  });
}
