import { applySyncedCash, applySyncedGoods } from "@/lib/db/client";
import { mergeSyncedRecipients, recipientsForSync } from "@/lib/db/recipients";
import { readCashEntries, readSyncCatalog, readSyncRecords } from "./localGoods";
import { runGoodsSync, type SyncMessage, type SyncProgress } from "./protocol";

type SyncLink = {
  send: (message: SyncMessage) => Promise<void>;
  receive: () => Promise<SyncMessage>;
};

export async function syncConnectedPhone(
  link: SyncLink,
  onProgress?: (progress: SyncProgress) => void,
  lead = true,
) {
  return runGoodsSync({
    send: (message) => link.send(message),
    receive: () => link.receive(),
    lead,
    hello: { name: "computer", mtu: 23, recipients: recipientsForSync },
    onRecipients: mergeSyncedRecipients,
    catalog: readSyncCatalog,
    cash: readCashEntries,
    records: readSyncRecords,
    apply: async (records, peerIds) =>
      applySyncedGoods(
        records.map((record) => record.good),
        records.flatMap((record) => record.purse),
        peerIds,
      ),
    applyCash: applySyncedCash,
    onProgress,
  });
}
