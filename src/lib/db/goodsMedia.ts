import type { Database } from "sql.js";

export type GoodsMediaSnap = {
  id?: string;
  title: string;
  priceCents: number;
  purchasedOn: string;
  url: string | null;
  imageDataUrl: string | null;
};

const IDB_NAME = "luckygain";
const MEDIA_STORE = "goods_media";
const MEDIA_VAULT_KEY = "vault";

function openMediaDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(IDB_NAME, 2);
    req.onupgradeneeded = () => {
      const database = req.result;
      if (!database.objectStoreNames.contains("sqlite")) {
        database.createObjectStore("sqlite");
      }
      if (!database.objectStoreNames.contains(MEDIA_STORE)) {
        database.createObjectStore(MEDIA_STORE);
      }
    };
    req.onsuccess = () => {
      const database = req.result;
      // Older browsers may have v1 without media store if upgrade missed.
      if (!database.objectStoreNames.contains(MEDIA_STORE)) {
        database.close();
        const bump = indexedDB.open(IDB_NAME, 2);
        bump.onupgradeneeded = () => {
          const d = bump.result;
          if (!d.objectStoreNames.contains(MEDIA_STORE)) {
            d.createObjectStore(MEDIA_STORE);
          }
        };
        bump.onsuccess = () => resolve(bump.result);
        bump.onerror = () =>
          reject(bump.error ?? new Error("IndexedDB media upgrade failed"));
        return;
      }
      resolve(database);
    };
    req.onerror = () =>
      reject(req.error ?? new Error("IndexedDB open failed"));
  });
}

export function normalizeGoodsTitle(title: string): string {
  return title
    .toLowerCase()
    .trim()
    .replace(/^j[_\s-]+/i, "")
    .replace(/^f[_\s-]+/i, "")
    .replace(/\s+/g, " ");
}

export function goodsMediaKeys(
  title: string,
  priceCents: number,
  purchasedOn: string,
  id?: string,
): string[] {
  const keys: string[] = [];
  const cleanId = id?.trim();
  if (cleanId) keys.push(`id:${cleanId}`);
  const t = normalizeGoodsTitle(title);
  const date = purchasedOn.trim();
  if (t && date) keys.push(`${t}|${priceCents}|${date}`);
  return keys;
}

function hasMedia(snap: GoodsMediaSnap): boolean {
  return Boolean(snap.url?.trim() || snap.imageDataUrl?.trim());
}

/** Pull photo/url rows from the live sqlite DB. */
export function snapshotGoodsMedia(db: Database): GoodsMediaSnap[] {
  const out: GoodsMediaSnap[] = [];
  const stmt = db.prepare(
    `SELECT id, title, price_cents, purchased_on, url, image_data_url
     FROM goods
     WHERE soft_deleted = 0
       AND (
         (url IS NOT NULL AND trim(url) != '')
         OR (image_data_url IS NOT NULL AND trim(image_data_url) != '')
       )`,
  );
  while (stmt.step()) {
    const row = stmt.getAsObject() as {
      id: string;
      title: string;
      price_cents: number;
      purchased_on: string;
      url: string | null;
      image_data_url: string | null;
    };
    out.push({
      id: row.id,
      title: row.title,
      priceCents: row.price_cents,
      purchasedOn: row.purchased_on,
      url: row.url,
      imageDataUrl: row.image_data_url,
    });
  }
  stmt.free();
  return out;
}

export function mergeMediaSnaps(
  ...lists: GoodsMediaSnap[][]
): GoodsMediaSnap[] {
  const map = new Map<string, GoodsMediaSnap>();
  for (const list of lists) {
    for (const snap of list) {
      if (!hasMedia(snap)) continue;
      const primary = goodsMediaKeys(
        snap.title,
        snap.priceCents,
        snap.purchasedOn,
        snap.id,
      )[0];
      if (!primary) continue;
      const prev = map.get(primary);
      if (!prev) {
        map.set(primary, { ...snap });
        continue;
      }
      map.set(primary, {
        ...prev,
        url: snap.url?.trim() || prev.url,
        imageDataUrl: snap.imageDataUrl?.trim() || prev.imageDataUrl,
      });
    }
  }
  return [...map.values()];
}

/** Re-apply saved photos/URLs onto goods after a reseed. */
export function restoreGoodsMedia(
  db: Database,
  media: GoodsMediaSnap[],
): number {
  if (media.length === 0) return 0;

  const byKey = new Map<string, GoodsMediaSnap>();
  for (const snap of media) {
    for (const key of goodsMediaKeys(
      snap.title,
      snap.priceCents,
      snap.purchasedOn,
      snap.id,
    )) {
      if (!byKey.has(key)) byKey.set(key, snap);
    }
  }

  let restored = 0;
  const stmt = db.prepare(
    `SELECT id, title, price_cents, purchased_on, url, image_data_url
     FROM goods WHERE soft_deleted = 0`,
  );
  const updates: Array<{
    id: string;
    url: string | null;
    imageDataUrl: string | null;
  }> = [];

  const liveIds = new Set<string>();
  const idScan = db.prepare(`SELECT id FROM goods WHERE soft_deleted = 0`);
  while (idScan.step()) {
    const id = idScan.getAsObject().id;
    if (typeof id === "string" && id.trim()) liveIds.add(id.trim());
  }
  idScan.free();

  const photoOwner = new Map<string, string>();
  const pending: Array<{
    id: string;
    title: string;
    price_cents: number;
    purchased_on: string;
    url: string | null;
    image_data_url: string | null;
  }> = [];
  while (stmt.step()) {
    const row = stmt.getAsObject() as {
      id: string;
      title: string;
      price_cents: number;
      purchased_on: string;
      url: string | null;
      image_data_url: string | null;
    };
    pending.push(row);
    const owned = row.image_data_url?.trim();
    if (!owned) continue;
    const claim = `${normalizeGoodsTitle(row.title)}\n${owned}`;
    if (!photoOwner.has(claim)) photoOwner.set(claim, row.id);
  }

  for (const row of pending) {
    let snap: GoodsMediaSnap | undefined;
    for (const key of goodsMediaKeys(
      row.title,
      row.price_cents,
      row.purchased_on,
      row.id,
    )) {
      snap = byKey.get(key);
      if (snap) break;
    }
    if (!snap) continue;

    const snapId = snap.id?.trim() ?? "";
    const sameGood = snapId === row.id;
    const photoBelongsToAnotherGood =
      Boolean(snapId) && !sameGood && liveIds.has(snapId);
    // A removed photo stays removed. The backup may only fill a photo onto a
    // recreated good, never back onto the one the user already cleared.
    const candidate =
      sameGood || photoBelongsToAnotherGood
        ? ""
        : snap.imageDataUrl?.trim() || "";
    const claim = candidate
      ? `${normalizeGoodsTitle(row.title)}\n${candidate}`
      : "";
    const owner = claim ? photoOwner.get(claim) : undefined;
    const blocked = Boolean(owner && owner !== row.id);
    const nextUrl = row.url?.trim() || snap.url?.trim() || null;
    const nextImg = blocked
      ? row.image_data_url?.trim() || null
      : row.image_data_url?.trim() || candidate || null;
    if (nextImg && claim && !photoOwner.has(claim)) {
      photoOwner.set(claim, row.id);
    }
    if (
      nextUrl === (row.url ?? null) &&
      nextImg === (row.image_data_url ?? null)
    ) {
      continue;
    }
    if (!nextUrl && !nextImg) continue;
    updates.push({ id: row.id, url: nextUrl, imageDataUrl: nextImg });
  }
  stmt.free();

  for (const u of updates) {
    db.run(
      `UPDATE goods
       SET url = ?, image_data_url = ?
       WHERE id = ?`,
      [u.url, u.imageDataUrl, u.id],
    );
    restored += 1;
  }
  return restored;
}

/**
 * A photo belongs to the good it was saved on. Another purchase with the
 * same name must not keep a copied copy of that picture.
 * The newest save keeps the photo.
 */
export function clearDuplicateTitlePhotos(db: Database): number {
  const stmt = db.prepare(
    `SELECT id, title, image_data_url, created_at, updated_at
     FROM goods
     WHERE soft_deleted = 0
       AND image_data_url IS NOT NULL
       AND trim(image_data_url) != ''`,
  );
  const rows: Array<{
    id: string;
    title: string;
    image: string;
    createdAt: string;
    updatedAt: string;
  }> = [];
  while (stmt.step()) {
    const row = stmt.getAsObject() as {
      id: string;
      title: string;
      image_data_url: string;
      created_at: string | null;
      updated_at: string | null;
    };
    const id = row.id?.trim();
    const image = row.image_data_url?.trim();
    if (!id || !image) continue;
    rows.push({
      id,
      title: row.title ?? "",
      image,
      createdAt: row.created_at ?? "",
      updatedAt: row.updated_at ?? "",
    });
  }
  stmt.free();

  const groups = new Map<string, typeof rows>();
  for (const row of rows) {
    const key = `${normalizeGoodsTitle(row.title)}\n${row.image}`;
    const list = groups.get(key);
    if (list) list.push(row);
    else groups.set(key, [row]);
  }

  const clear: string[] = [];
  for (const list of groups.values()) {
    if (list.length < 2) continue;
    const [keeper, ...rest] = [...list].sort((a, b) => {
      const byUpdated = b.updatedAt.localeCompare(a.updatedAt);
      if (byUpdated !== 0) return byUpdated;
      const byCreated = b.createdAt.localeCompare(a.createdAt);
      if (byCreated !== 0) return byCreated;
      return a.id.localeCompare(b.id);
    });
    void keeper;
    for (const row of rest) clear.push(row.id);
  }

  for (const id of clear) {
    db.run(`UPDATE goods SET image_data_url = NULL WHERE id = ?`, [id]);
  }
  return clear.length;
}

/** Drop a vault photo that was copied onto a different good with the same name. */
export function stripCopiedTitlePhotos(
  snaps: GoodsMediaSnap[],
  owners: GoodsMediaSnap[],
): GoodsMediaSnap[] {
  const ownerByPhoto = new Map<string, string>();
  for (const row of owners) {
    const image = row.imageDataUrl?.trim();
    const id = row.id?.trim();
    if (!image || !id) continue;
    ownerByPhoto.set(`${normalizeGoodsTitle(row.title)}\n${image}`, id);
  }
  const kept: GoodsMediaSnap[] = [];
  for (const snap of snaps) {
    const image = snap.imageDataUrl?.trim();
    const id = snap.id?.trim();
    if (!image || !id) {
      if (hasMedia(snap)) kept.push(snap);
      continue;
    }
    const owner = ownerByPhoto.get(`${normalizeGoodsTitle(snap.title)}\n${image}`);
    if (owner && owner !== id) {
      const stripped = { ...snap, imageDataUrl: null };
      if (hasMedia(stripped)) kept.push(stripped);
      continue;
    }
    kept.push(snap);
  }
  return kept;
}

export async function loadGoodsMediaVault(): Promise<GoodsMediaSnap[]> {
  const database = await openMediaDb();
  try {
    return await new Promise((resolve, reject) => {
      const tx = database.transaction(MEDIA_STORE, "readonly");
      const req = tx.objectStore(MEDIA_STORE).get(MEDIA_VAULT_KEY);
      req.onsuccess = () => {
        const value = req.result;
        resolve(Array.isArray(value) ? (value as GoodsMediaSnap[]) : []);
      };
      req.onerror = () =>
        reject(req.error ?? new Error("IndexedDB media read failed"));
    });
  } finally {
    database.close();
  }
}

export async function saveGoodsMediaVault(
  media: GoodsMediaSnap[],
): Promise<void> {
  const merged = mergeMediaSnaps(media);
  const database = await openMediaDb();
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = database.transaction(MEDIA_STORE, "readwrite");
      tx.objectStore(MEDIA_STORE).put(merged, MEDIA_VAULT_KEY);
      tx.oncomplete = () => resolve();
      tx.onerror = () =>
        reject(tx.error ?? new Error("IndexedDB media write failed"));
    });
  } finally {
    database.close();
  }
}
