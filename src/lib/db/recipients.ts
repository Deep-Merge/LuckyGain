import type { Database } from "sql.js";
import { uid } from "../dates";
import { exec, execOne, run, withTransaction } from "./client";

/** A "for whom" choice on goods. Managed in Settings. */
export interface GoodsRecipient {
  /** Stored in goods.for_whom. Never changes once created. */
  id: string;
  label: string;
  color: string;
  sortOrder: number;
  /** false = removed from pickers; goods that use it keep their label. */
  active: boolean;
}

/** The original fixed list — ids match existing goods.for_whom values. */
export const DEFAULT_RECIPIENTS: ReadonlyArray<
  Pick<GoodsRecipient, "id" | "label" | "color">
> = [
  { id: "me", label: "Me", color: "#D4B06A" },
  { id: "jackie", label: "Jackie", color: "#7EB892" },
  { id: "family", label: "Family", color: "#C4A88A" },
  { id: "chuck", label: "Chuck", color: "#8FA7C4" },
];

/** Fallback whom; cannot be removed. Legacy for_whom 'self' displays as this. */
export const DEFAULT_WHOM = "me";

const PALETTE = [
  "#D4B06A",
  "#7EB892",
  "#C4A88A",
  "#8FA7C4",
  "#C98A9A",
  "#9C8FC4",
  "#6FB3B0",
  "#D49A6A",
  "#A3B86C",
  "#B8A07E",
];

const RESERVED_IDS = new Set(["self", "all", ""]);

export function ensureRecipientsTable(database: Database): void {
  database.run(`
    CREATE TABLE IF NOT EXISTS goods_recipients (
      id TEXT PRIMARY KEY,
      label TEXT NOT NULL,
      color TEXT NOT NULL DEFAULT '#B8A07E',
      sort_order INTEGER NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      updated_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
  `);
  // Seed the original four only when missing (never overwrite user edits).
  DEFAULT_RECIPIENTS.forEach((r, i) => {
    database.run(
      `INSERT OR IGNORE INTO goods_recipients (id, label, color, sort_order, active)
       VALUES (?, ?, ?, ?, 1)`,
      [r.id, r.label, r.color, i],
    );
  });
}

type RecipientRow = {
  id: string;
  label: string;
  color: string;
  sort_order: number;
  active: number;
};

function titleCase(id: string): string {
  if (!id) return "—";
  return id[0]!.toUpperCase() + id.slice(1);
}

/**
 * All recipients, active first by sort order. Whom values found on goods
 * but missing from the table (e.g. from an old backup) are included as
 * inactive entries so their labels always resolve.
 */
export function listRecipients(): GoodsRecipient[] {
  const rows = exec<RecipientRow>(
    `SELECT id, label, color, sort_order, active
     FROM goods_recipients
     ORDER BY active DESC, sort_order ASC, created_at ASC`,
  );
  const list: GoodsRecipient[] = rows.map((r) => ({
    id: r.id,
    label: r.label,
    color: r.color,
    sortOrder: r.sort_order,
    active: r.active !== 0,
  }));
  const known = new Set(list.map((r) => r.id));
  const orphans = exec<{ w: string }>(
    `SELECT DISTINCT for_whom AS w FROM goods WHERE soft_deleted = 0`,
  );
  for (const { w } of orphans) {
    if (!w || w === "self" || known.has(w)) continue;
    known.add(w);
    list.push({
      id: w,
      label: titleCase(w),
      color: PALETTE[list.length % PALETTE.length]!,
      sortOrder: 9999,
      active: false,
    });
  }
  return list;
}

export function recipientLabel(
  recipients: ReadonlyArray<GoodsRecipient>,
  id: string,
): string {
  const key = id === "self" ? DEFAULT_WHOM : id;
  return recipients.find((r) => r.id === key)?.label ?? titleCase(key);
}

export function recipientColor(
  recipients: ReadonlyArray<GoodsRecipient>,
  id: string,
): string {
  const key = id === "self" ? DEFAULT_WHOM : id;
  const hit = recipients.find((r) => r.id === key);
  if (hit) return hit.color;
  return PALETTE[Math.abs(hashCode(key)) % PALETTE.length]!;
}

function hashCode(s: string): number {
  let h = 0;
  for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0;
  return h;
}

function slugFor(label: string): string {
  return label
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 32);
}

function cleanLabel(label: string): string {
  const v = label.replace(/\s+/g, " ").trim();
  if (!v) throw new Error("Enter a name");
  if (v.length > 40) throw new Error("Name is too long (max 40)");
  return v;
}

/** Add a new whom, or bring back a removed one with the same name. */
export function addRecipient(labelInput: string): GoodsRecipient {
  const label = cleanLabel(labelInput);
  const all = listRecipients();
  const sameName = all.find(
    (r) => r.label.toLowerCase() === label.toLowerCase(),
  );
  if (sameName?.active) throw new Error(`"${label}" already exists`);
  const nextOrder =
    Math.max(-1, ...all.filter((r) => r.active).map((r) => r.sortOrder)) + 1;

  if (sameName) {
    run(
      `INSERT INTO goods_recipients (id, label, color, sort_order, active)
       VALUES (?, ?, ?, ?, 1)
       ON CONFLICT(id) DO UPDATE SET
         active = 1, label = excluded.label, sort_order = excluded.sort_order,
         updated_at = datetime('now')`,
      [sameName.id, label, sameName.color, nextOrder],
    );
    return { ...sameName, label, active: true, sortOrder: nextOrder };
  }

  const ids = new Set(all.map((r) => r.id));
  let id = slugFor(label);
  if (!id || RESERVED_IDS.has(id) || ids.has(id)) {
    const base = id && !RESERVED_IDS.has(id) ? id : "w";
    id = `${base}_${uid().slice(0, 6)}`;
  }
  const color = PALETTE[all.length % PALETTE.length]!;
  run(
    `INSERT INTO goods_recipients (id, label, color, sort_order, active)
     VALUES (?, ?, ?, ?, 1)`,
    [id, label, color, nextOrder],
  );
  return { id, label, color, sortOrder: nextOrder, active: true };
}

export function renameRecipient(id: string, labelInput: string): void {
  const label = cleanLabel(labelInput);
  const clash = execOne<{ id: string }>(
    `SELECT id FROM goods_recipients
     WHERE lower(label) = lower(?) AND id <> ? AND active = 1`,
    [label, id],
  );
  if (clash) throw new Error(`"${label}" already exists`);
  run(
    `INSERT INTO goods_recipients (id, label, sort_order, active)
     VALUES (?, ?, 9999, 1)
     ON CONFLICT(id) DO UPDATE SET label = excluded.label,
       updated_at = datetime('now')`,
    [id, label],
  );
}

/**
 * Remove from pickers. Goods already tagged keep their whom and label —
 * nothing in the ledger is changed or deleted.
 */
export function removeRecipient(id: string): void {
  if (id === DEFAULT_WHOM) throw new Error("“Me” cannot be removed");
  run(
    `UPDATE goods_recipients SET active = 0, updated_at = datetime('now')
     WHERE id = ?`,
    [id],
  );
}

export function moveRecipient(id: string, direction: -1 | 1): void {
  const active = listRecipients().filter((r) => r.active);
  const i = active.findIndex((r) => r.id === id);
  const j = i + direction;
  if (i < 0 || j < 0 || j >= active.length) return;
  const order = active.map((r) => r.id);
  [order[i], order[j]] = [order[j]!, order[i]!];
  withTransaction(() => {
    order.forEach((rid, idx) => {
      run(
        `UPDATE goods_recipients SET sort_order = ?, updated_at = datetime('now')
         WHERE id = ? AND sort_order <> ?`,
        [idx, rid, idx],
      );
    });
  });
}

/** Count of live goods per whom (for Settings). */
export function recipientUsage(): Map<string, number> {
  const rows = exec<{ w: string; n: number }>(
    `SELECT CASE WHEN for_whom = 'self' THEN 'me' ELSE for_whom END AS w,
            COUNT(*) AS n
     FROM goods WHERE soft_deleted = 0 GROUP BY w`,
  );
  return new Map(rows.map((r) => [r.w, r.n]));
}

/** For sync: this computer's stored list, with edit times for merging. */
export function recipientsForSync(): Array<{
  id: string;
  label: string;
  color: string;
  sortOrder: number;
  active: boolean;
  updatedAt: string;
}> {
  return exec<RecipientRow & { updated_at: string }>(
    `SELECT id, label, color, sort_order, active, updated_at
     FROM goods_recipients ORDER BY sort_order ASC`,
  ).map((r) => ({
    id: r.id,
    label: r.label,
    color: r.color,
    sortOrder: r.sort_order,
    active: r.active !== 0,
    updatedAt: r.updated_at ?? "",
  }));
}

/**
 * Merge the phone's list. A person is added when new here, and updated
 * when the phone's edit is newer. Older phone apps send no edit time;
 * then only people missing here are added.
 */
export function mergeSyncedRecipients(
  incoming: ReadonlyArray<{
    id?: unknown;
    label?: unknown;
    color?: unknown;
    sortOrder?: unknown;
    active?: unknown;
    updatedAt?: unknown;
  }>,
): void {
  const local = new Map(
    exec<{ id: string; updated_at: string }>(
      `SELECT id, updated_at FROM goods_recipients`,
    ).map((r) => [r.id, r.updated_at ?? ""]),
  );
  withTransaction(() => {
    for (const raw of incoming) {
      if (!raw || typeof raw !== "object") continue;
      const id = typeof raw.id === "string" ? raw.id.trim() : "";
      const label = typeof raw.label === "string" ? raw.label.trim() : "";
      if (!id || !label || RESERVED_IDS.has(id) || label.length > 40) continue;
      const stamp = typeof raw.updatedAt === "string" ? raw.updatedAt.trim() : "";
      const mine = local.get(id);
      if (mine !== undefined && (!stamp || stamp <= mine)) continue;
      const color =
        typeof raw.color === "string" && /^#[0-9a-f]{6}$/i.test(raw.color)
          ? raw.color
          : "#B8A07E";
      const order =
        typeof raw.sortOrder === "number" && Number.isFinite(raw.sortOrder)
          ? Math.trunc(raw.sortOrder)
          : 0;
      const active = raw.active === false && id !== DEFAULT_WHOM ? 0 : 1;
      run(
        `INSERT INTO goods_recipients (id, label, color, sort_order, active, updated_at)
         VALUES (?, ?, ?, ?, ?, COALESCE(?, datetime('now')))
         ON CONFLICT(id) DO UPDATE SET
           label = excluded.label, color = excluded.color,
           sort_order = excluded.sort_order, active = excluded.active,
           updated_at = excluded.updated_at`,
        [id, label, color, order, active, stamp || null],
      );
    }
  });
}
