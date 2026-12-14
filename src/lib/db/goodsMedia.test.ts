import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { describe, expect, it } from "vitest";
import type { Database, SqlJsStatic } from "sql.js";
import {
  clearDuplicateTitlePhotos,
  restoreGoodsMedia,
  type GoodsMediaSnap,
} from "./goodsMedia";

const require = createRequire(import.meta.url);

async function openSql(): Promise<SqlJsStatic> {
  const initSqlJs = require("sql.js") as (config?: {
    wasmBinary?: Buffer;
  }) => Promise<SqlJsStatic>;
  const wasm = readFileSync(require.resolve("sql.js/dist/sql-wasm.wasm"));
  return initSqlJs({ wasmBinary: wasm });
}

function schema(db: Database) {
  db.run(`
    CREATE TABLE goods (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      price_cents INTEGER NOT NULL,
      purchased_on TEXT NOT NULL,
      url TEXT,
      image_data_url TEXT,
      soft_deleted INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
  `);
}

function imageOf(db: Database, id: string): string | null {
  const stmt = db.prepare(`SELECT image_data_url FROM goods WHERE id = ?`);
  stmt.bind([id]);
  stmt.step();
  const value = stmt.getAsObject().image_data_url;
  stmt.free();
  return typeof value === "string" && value.trim() ? value : null;
}

describe("goods photos", () => {
  it("keeps one Clothes Box photo and does not copy it by name", async () => {
    const SQL = await openSql();
    const db = new SQL.Database();
    schema(db);
    db.run(
      `INSERT INTO goods
        (id, title, price_cents, purchased_on, image_data_url, soft_deleted, created_at, updated_at)
       VALUES
        ('box-a', 'Clothes Box', 3164, '2026-10-03', 'data:boxes', 0, '2026-10-03 14:07:19', '2026-10-30 12:00:00'),
        ('box-b', 'Clothes Box', 7895, '2026-10-03', 'data:boxes', 0, '2026-10-03 14:07:32', '2026-10-03 14:07:32')`,
    );

    expect(clearDuplicateTitlePhotos(db)).toBe(1);
    expect(imageOf(db, "box-a")).toBe("data:boxes");
    expect(imageOf(db, "box-b")).toBeNull();

    const media: GoodsMediaSnap[] = [
      {
        id: "box-a",
        title: "Clothes Box",
        priceCents: 3164,
        purchasedOn: "2026-10-03",
        url: null,
        imageDataUrl: "data:boxes",
      },
      {
        id: "box-b",
        title: "Clothes Box",
        priceCents: 7895,
        purchasedOn: "2026-10-03",
        url: null,
        imageDataUrl: "data:boxes",
      },
    ];
    restoreGoodsMedia(db, media);
    expect(imageOf(db, "box-a")).toBe("data:boxes");
    expect(imageOf(db, "box-b")).toBeNull();

    db.run(`UPDATE goods SET image_data_url = NULL WHERE id = 'box-a'`);
    restoreGoodsMedia(db, media);
    expect(imageOf(db, "box-a")).toBeNull();

    db.close();
  });
});
