import { exec } from "@/lib/db/client";
import { goodsSnap, type CatalogItem, type SyncRecord } from "./protocol";

type GoodRow = Record<string, unknown> & {
  id?: unknown;
  updated_at?: unknown;
  soft_deleted?: unknown;
  title?: unknown;
  purchased_on?: unknown;
  price_cents?: unknown;
  for_whom?: unknown;
  category?: unknown;
  url?: unknown;
  notes?: unknown;
  returned_on?: unknown;
  enabled?: unknown;
  comment?: unknown;
  called_price_cents?: unknown;
  image_data_url?: unknown;
};

export function readSyncCatalog(): CatalogItem[] {
  const rows = exec<GoodRow>(
    `SELECT id, title, price_cents, purchased_on, for_whom, updated_at, soft_deleted,
            category, url, notes, returned_on, enabled, comment, called_price_cents,
            arrived, image_data_url
     FROM goods`,
  );
  return rows.flatMap((row) => {
    const id = text(row.id);
    if (!id) return [];
    const price = row.price_cents;
    const called = row.called_price_cents;
    const deleted = row.soft_deleted === 1;
    return [
      {
        id,
        updatedAt: text(row.updated_at),
        deleted,
        title: text(row.title),
        purchasedOn: text(row.purchased_on),
        priceCents: typeof price === "number" ? price : Number(price ?? 0),
        forWhom: text(row.for_whom),
        snap: goodsSnap({
          title: text(row.title),
          purchasedOn: text(row.purchased_on),
          priceCents: typeof price === "number" ? price : Number(price ?? 0),
          forWhom: text(row.for_whom),
          deleted,
          category: text(row.category),
          url: text(row.url),
          notes: text(row.notes),
          returnedOn: text(row.returned_on),
          enabled: row.enabled === 0 || row.enabled === false ? 0 : 1,
          comment: text(row.comment),
          calledPriceCents:
            called == null ? null : typeof called === "number" ? called : Number(called),
          arrived: row.arrived === 0 || row.arrived === false ? 0 : 1,
          imageDataUrl: text(row.image_data_url),
        }),
      },
    ];
  });
}

export function readSyncRecords(ids: string[]): SyncRecord[] {
  const records: SyncRecord[] = [];
  for (const id of ids) {
    const good = exec<GoodRow>("SELECT * FROM goods WHERE id = ?", [id])[0];
    if (!good) continue;
    const purse = exec<Record<string, unknown>>(
      "SELECT * FROM purse_entries WHERE goods_id = ?",
      [id],
    );
    records.push({ good, purse });
  }
  return records;
}

export function readCashEntries(): Array<Record<string, unknown>> {
  return exec<Record<string, unknown>>(
    "SELECT * FROM purse_entries WHERE IFNULL(goods_id, '') = ''",
  );
}

function text(value: unknown): string {
  if (typeof value === "string") return value.trim();
  if (typeof value === "number") return String(value);
  return "";
}
