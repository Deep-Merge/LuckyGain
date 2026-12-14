import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { describe, expect, it } from "vitest";
import type { Database, SqlJsStatic } from "sql.js";
import { dropGoodsWhomCheck } from "./client";
import { DEFAULT_RECIPIENTS, ensureRecipientsTable } from "./recipients";

const require = createRequire(import.meta.url);

async function openSql(): Promise<SqlJsStatic> {
  const initSqlJs = require("sql.js") as (config?: {
    wasmBinary?: Buffer;
  }) => Promise<SqlJsStatic>;
  const wasm = readFileSync(require.resolve("sql.js/dist/sql-wasm.wasm"));
  return initSqlJs({ wasmBinary: wasm });
}

/** The pre-change goods table: fixed for_whom CHECK, columns in legacy order. */
function legacySchema(db: Database) {
  db.run(`
    CREATE TABLE goods (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      price_cents INTEGER NOT NULL CHECK (price_cents >= 0),
      purchased_on TEXT NOT NULL,
      for_whom TEXT NOT NULL CHECK (for_whom IN ('me','jackie','family','chuck','self')),
      category TEXT NOT NULL DEFAULT 'other',
      url TEXT,
      notes TEXT,
      image_data_url TEXT,
      returned_on TEXT,
      soft_deleted INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      updated_at TEXT NOT NULL DEFAULT (datetime('now')),
      enabled INTEGER NOT NULL DEFAULT 1,
      comment TEXT,
      called_price_cents INTEGER,
      arrived INTEGER NOT NULL DEFAULT 1
    );
    CREATE TABLE purse_entries (
      id TEXT PRIMARY KEY,
      kind TEXT NOT NULL,
      amount_cents INTEGER NOT NULL,
      occurred_on TEXT NOT NULL,
      note TEXT,
      goods_id TEXT REFERENCES goods(id),
      soft_deleted INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      updated_at TEXT NOT NULL DEFAULT (datetime('now'))
    );
  `);
}

function allRows(db: Database, table: string) {
  const out = db.exec(`SELECT * FROM ${table} ORDER BY id`);
  if (!out[0]) return [];
  const { columns, values } = out[0];
  return values.map((v) =>
    Object.fromEntries(columns.map((c, i) => [c, v[i]])),
  );
}

describe("dropGoodsWhomCheck", () => {
  it("keeps every row and column and allows custom whoms", async () => {
    const SQL = await openSql();
    const db = new SQL.Database();
    legacySchema(db);
    db.run(
      `INSERT INTO goods (id, title, price_cents, purchased_on, for_whom, category,
         url, notes, image_data_url, returned_on, soft_deleted, created_at, updated_at,
         enabled, comment, called_price_cents, arrived)
       VALUES
       ('g1','Coat',12900,'2026-10-01','jackie','clothes','https://x','n1','data:image/png;base64,AAA',NULL,0,'2026-10-01 01:00:00','2026-10-02 02:00:00',1,'c1',9900,0),
       ('g2','Gift',5000,'2026-10-03','self','cash_gift',NULL,NULL,NULL,'2026-10-05',0,'2026-10-03 01:00:00','2026-10-05 02:00:00',0,NULL,NULL,1),
       ('g3','Old',100,'2026-09-01','chuck','other',NULL,NULL,NULL,NULL,1,'2026-09-01 01:00:00','2026-09-01 01:00:00',1,NULL,150,1)`,
    );
    db.run(
      `INSERT INTO purse_entries (id, kind, amount_cents, occurred_on, goods_id)
       VALUES ('e1','goods_debit',12900,'2026-10-01','g1')`,
    );
    const before = allRows(db, "goods");
    const beforeCols = db.exec("PRAGMA table_info(goods)")[0]!.values.length;

    expect(dropGoodsWhomCheck(db)).toBe(true);

    expect(allRows(db, "goods")).toEqual(before);
    expect(db.exec("PRAGMA table_info(goods)")[0]!.values.length).toBe(
      beforeCols,
    );
    expect(allRows(db, "purse_entries")).toHaveLength(1);
    // New whom ids are accepted now.
    db.run(
      `INSERT INTO goods (id, title, price_cents, purchased_on, for_whom)
       VALUES ('g4','Tea',800,'2026-11-01','mom')`,
    );
    // Idempotent.
    expect(dropGoodsWhomCheck(db)).toBe(false);
  });

  it("seeds the original four recipients without overwriting edits", async () => {
    const SQL = await openSql();
    const db = new SQL.Database();
    ensureRecipientsTable(db);
    db.run(`UPDATE goods_recipients SET label = 'Jackie W' WHERE id = 'jackie'`);
    ensureRecipientsTable(db);
    const rows = allRows(db, "goods_recipients");
    expect(rows.map((r) => r.id).sort()).toEqual(
      DEFAULT_RECIPIENTS.map((r) => r.id).sort(),
    );
    expect(rows.find((r) => r.id === "jackie")?.label).toBe("Jackie W");
  });
});

/**
 * Optional check against a real backup:
 *   LG_BACKUP=path/to/backup.sqlite npx vitest run recipients
 * Works on an in-memory copy; the file is never written.
 */
describe.runIf(Boolean(process.env.LG_BACKUP))("real backup migration", () => {
  it("preserves all goods and every other table", async () => {
    const SQL = await openSql();
    const db = new SQL.Database(readFileSync(process.env.LG_BACKUP!));
    // Same order as the app: older columns are added before the rebuild.
    const cols = new Set(
      (db.exec("PRAGMA table_info(goods)")[0]?.values ?? []).map((v) =>
        String(v[1]),
      ),
    );
    if (!cols.has("arrived")) {
      db.run(`ALTER TABLE goods ADD COLUMN arrived INTEGER NOT NULL DEFAULT 1`);
    }
    const tables = db
      .exec(
        `SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name`,
      )[0]!
      .values.map((v) => String(v[0]));
    // Order-independent fingerprint of every row in a table.
    const dump = (t: string) => {
      const out = db.exec(`SELECT * FROM "${t}"`)[0];
      if (!out) return "[]";
      // Sort keys: the rebuild may reorder columns, which is not a data change.
      const rows = out.values.map((v) =>
        JSON.stringify(
          Object.fromEntries(
            out.columns
              .map((c, i) => [c, v[i]] as const)
              .sort(([a], [b]) => a.localeCompare(b)),
          ),
        ),
      );
      return JSON.stringify(rows.sort());
    };
    const snapshot = Object.fromEntries(tables.map((t) => [t, dump(t)]));
    const goodsBefore = db.exec(`SELECT COUNT(*) FROM goods`)[0]!.values[0]![0];

    const rebuilt = dropGoodsWhomCheck(db);
    ensureRecipientsTable(db);

    for (const t of tables) {
      expect(dump(t), t).toBe(snapshot[t]);
    }
    const ddl = String(
      db.exec(
        `SELECT sql FROM sqlite_master WHERE type='table' AND name='goods'`,
      )[0]!.values[0]![0],
    );
    expect(ddl).not.toMatch(/for_whom[^,]*CHECK/i);
    console.log(
      `rebuilt=${rebuilt}; checked ${tables.length} tables identical; goods rows ${goodsBefore}`,
    );
  });
});
