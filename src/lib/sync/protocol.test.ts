import { describe, expect, it } from "vitest";
import {
  FrameDecoder,
  MessageInbox,
  encodeMessage,
  idsNeeded,
  runGoodsSync,
  type CatalogItem,
  type SyncMessage,
  type SyncRecord,
} from "./protocol";

describe("goods sync protocol", () => {
  it("splits and rejoins a message", () => {
    const bytes = encodeMessage({
      t: "need",
      ids: ["coat", "lamp"],
    });
    const decoder = new FrameDecoder();
    expect(decoder.push(bytes.slice(0, 3))).toEqual([]);
    expect(decoder.push(bytes.slice(3))).toEqual([
      { t: "need", ids: ["coat", "lamp"] },
    ]);
  });

  it("asks only for a newer remote good", () => {
    const local: CatalogItem[] = [
      { id: "coat", updatedAt: "2026-10-30 02:00:00", deleted: false },
      { id: "lamp", updatedAt: "2026-10-28 02:00:00", deleted: false },
    ];
    const remote: CatalogItem[] = [
      { id: "coat", updatedAt: "2026-10-29 02:00:00", deleted: false },
      { id: "hat", updatedAt: "2026-10-30 03:00:00", deleted: false },
      { id: "old", updatedAt: "2026-10-30 03:00:00", deleted: true },
    ];
    expect(idsNeeded(local, remote)).toEqual(["hat"]);
  });

  it("does not ask again for the same good under a different id", () => {
    const local: CatalogItem[] = [
      {
        id: "pc-socks",
        updatedAt: "2026-10-30 02:00:00",
        deleted: false,
        title: "socks",
        purchasedOn: "2026-10-01",
        priceCents: 200,
        forWhom: "jackie",
      },
    ];
    const remote: CatalogItem[] = [
      {
        id: "phone-socks",
        updatedAt: "2026-10-30 02:00:00",
        deleted: false,
        title: "socks",
        purchasedOn: "2026-10-01",
        priceCents: 200,
        forWhom: "jackie",
      },
    ];
    expect(idsNeeded(local, remote)).toEqual([]);
  });

  it("keeps two identical purchases as two goods", () => {
    const eyemask = (id: string): CatalogItem => ({
      id,
      updatedAt: "2026-08-09 03:37:00",
      deleted: false,
      title: "Eyemask",
      purchasedOn: "2026-06-18",
      priceCents: 19900,
      forWhom: "jackie",
    });
    // The phone has one; the computer has both. The phone must ask for the
    // second, not treat it as the same good under another id.
    expect(idsNeeded([eyemask("a")], [eyemask("a"), eyemask("b")])).toEqual([
      "b",
    ]);
    // And a lone twin pairs only once.
    expect(idsNeeded([eyemask("x")], [eyemask("a"), eyemask("b")])).toEqual([
      "b",
    ]);
  });

  it("does not ask for a good that is the same except the timestamp", () => {
    const local: CatalogItem[] = [
      {
        id: "swimsuit",
        updatedAt: "2026-10-01 00:00:00",
        deleted: false,
        snap: "same-body",
      },
    ];
    const remote: CatalogItem[] = [
      {
        id: "swimsuit",
        updatedAt: "2026-10-31 12:00:00",
        deleted: false,
        snap: "same-body",
      },
    ];
    expect(idsNeeded(local, remote)).toEqual([]);
  });

  it("lets the phone pull a live computer good over its own delete", () => {
    const local: CatalogItem[] = [
      { id: "coat", updatedAt: "2026-10-31 12:00:00", deleted: true },
    ];
    const remote: CatalogItem[] = [
      { id: "coat", updatedAt: "2026-10-01 00:00:00", deleted: false },
    ];
    expect(idsNeeded(local, remote)).toEqual([]);
    expect(idsNeeded(local, remote, { preferRemoteLive: true })).toEqual([
      "coat",
    ]);
  });

  it("exchanges the newer good in each direction", async () => {
    const link = couple();
    const coat = record("coat", "2026-10-30 04:00:00");
    const hat = record("hat", "2026-10-30 05:00:00");
    const [left, right] = await Promise.all([
      runGoodsSync({
        ...link.left,
        lead: true,
        hello: { name: "computer", mtu: 185 },
        catalog: () => [item(coat)],
        records: (ids) => (ids.includes("coat") ? [coat] : []),
        apply: async (records) => ({
          inserted: records.length,
          updated: 0,
          unchanged: 0,
          changes: records.map((record) => ({
            title: String(record.good.title ?? "Untitled"),
            action: "added" as const,
          })),
        }),
      }),
      runGoodsSync({
        ...link.right,
        lead: false,
        hello: { name: "phone", mtu: 185 },
        catalog: () => [item(hat)],
        records: (ids) => (ids.includes("hat") ? [hat] : []),
        apply: async (records) => ({
          inserted: records.length,
          updated: 0,
          unchanged: 0,
          changes: records.map((record) => ({
            title: String(record.good.title ?? "Untitled"),
            action: "added" as const,
          })),
        }),
      }),
    ]);
    expect(left.took.inserted).toBe(1);
    expect(right.took.inserted).toBe(1);
    expect(left.peer.inserted).toBe(1);
    expect(right.peer.inserted).toBe(1);
  });

  it("hands each side the other's for-whom list", async () => {
    const link = couple();
    const mom = { id: "mom", label: "Mom", color: "#C98A9A", sortOrder: 4, active: true, updatedAt: "2026-12-14 09:00:00" };
    const tom = { id: "tom", label: "Tom", color: "#8FA7C4", sortOrder: 5, active: true, updatedAt: "2026-12-14 10:00:00" };
    const heard: Record<string, string[]> = {};
    const side = (name: string, lead: boolean, mine: typeof mom) => ({
      ...(lead ? link.left : link.right),
      lead,
      hello: { name, mtu: 185, recipients: () => [mine] },
      onRecipients: (list: Array<{ id: string }>) => {
        heard[name] = list.map((r) => r.id);
      },
      catalog: () => [],
      records: () => [],
      apply: async () => ({ inserted: 0, updated: 0, unchanged: 0, changes: [] }),
    });
    await Promise.all([
      runGoodsSync(side("computer", true, mom)),
      runGoodsSync(side("phone", false, tom)),
    ]);
    expect(heard).toEqual({ computer: ["tom"], phone: ["mom"] });
  });
});

function item(record: SyncRecord): CatalogItem {
  return {
    id: String(record.good.id),
    updatedAt: String(record.good.updated_at),
    deleted: record.good.soft_deleted === 1,
  };
}

function record(id: string, updatedAt: string): SyncRecord {
  return {
    good: {
      id,
      title: id,
      updated_at: updatedAt,
      soft_deleted: 0,
    },
    purse: [],
  };
}

function couple() {
  const leftInbox = new MessageInbox();
  const rightInbox = new MessageInbox();
  return {
    left: {
      send: async (message: SyncMessage) => rightInbox.push(message),
      receive: () => leftInbox.next(),
    },
    right: {
      send: async (message: SyncMessage) => leftInbox.push(message),
      receive: () => rightInbox.next(),
    },
  };
}

describe("MessageInbox", () => {
  it("gives up after the timeout and keeps later messages", async () => {
    const inbox = new MessageInbox();
    await expect(inbox.next(20)).rejects.toThrow(/stopped answering/);
    inbox.push({ t: "need", ids: [] });
    await expect(inbox.next(20)).resolves.toEqual({ t: "need", ids: [] });
  });

  it("drops a stray error and recovers after reset", async () => {
    const inbox = new MessageInbox();
    inbox.push({ t: "error", message: "old" });
    inbox.fail(new Error("gone"));
    await expect(inbox.next()).rejects.toThrow("gone");
    inbox.reset();
    inbox.push({ t: "batch" });
    await expect(inbox.next()).resolves.toEqual({ t: "batch" });
  });
});
