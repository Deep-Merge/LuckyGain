import {
  readWifiInfo,
  readWifiToken,
  WifiSyncLink,
  type WifiInfo,
} from "./wifiLink";
import type { SyncCounts, SyncProgress } from "./protocol";
import { syncConnectedPhone } from "./syncSession";

export type SyncReport = { took: SyncCounts; peer: SyncCounts };

type Listener = () => void;

class WifiHost {
  info: WifiInfo | null = null;
  phone = false;
  error: string | null = null;
  pendingUrl: string | null = null;
  link: WifiSyncLink | null = null;
  /** Sync runs here, at app level, so the phone is answered on any page. */
  syncing = false;
  progress: SyncProgress | null = null;
  report: SyncReport | null = null;
  syncError: string | null = null;

  private listeners = new Set<Listener>();
  private stopped = true;
  private retry = 0;

  subscribe(listener: Listener) {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  start() {
    if (!this.stopped) return;
    this.stopped = false;
    void this.open();
  }

  stop() {
    this.stopped = true;
    window.clearTimeout(this.retry);
    this.link?.close();
    this.link = null;
    this.phone = false;
  }

  clearReport() {
    this.report = null;
    this.emit();
  }

  async sync(lead = true) {
    const link = this.link;
    if (!link || this.syncing) return;
    this.syncing = true;
    this.syncError = null;
    this.report = null;
    this.progress = {
      phase: "compare",
      title: "Comparing goods",
      detail: "Looking for newer copies",
      value: 0.08,
    };
    this.emit();
    try {
      this.report = await syncConnectedPhone(
        link,
        (progress) => {
          this.progress = progress;
          this.emit();
        },
        lead,
      );
    } catch (caught) {
      const message =
        caught instanceof Error ? caught.message : "Could not sync goods.";
      this.syncError = message;
      // Let the phone stop waiting too.
      void link.send({ t: "error", message }).catch(() => {});
    } finally {
      this.syncing = false;
      this.progress = null;
      link.forgetPending();
      this.emit();
    }
  }

  clearPending() {
    this.pendingUrl = null;
    this.emit();
  }

  private emit() {
    for (const listener of this.listeners) listener();
  }

  private async open() {
    try {
      const token = await readWifiToken();
      if (token === null) {
        // Plain browser tab (e.g. the dev server): never compete with the app.
        this.error = "Wi-Fi sync runs in the LuckyGain desktop app.";
        this.emit();
        return;
      }
      const next = await readWifiInfo();
      if (this.stopped) return;
      this.info = next;
      this.error = null;
      this.emit();
      const socket = await WifiSyncLink.connect(token);
      if (this.stopped) {
        socket.close();
        return;
      }
      this.link = socket;
      socket.onInbound = () => void this.sync(false);
      socket.onWake = () => void this.sync(true);
      socket.onPeer = (connected) => {
        if (this.stopped) return;
        this.phone = connected;
        this.emit();
      };
      socket.onOpenUrl = (url) => {
        if (this.stopped) return;
        this.pendingUrl = url;
        this.emit();
        const opened = window.open(url, "_blank", "noopener,noreferrer");
        if (opened) {
          this.pendingUrl = null;
          this.emit();
        }
      };
      socket.onDead = () => {
        if (this.stopped) return;
        this.link = null;
        this.phone = false;
        if (socket.replaced) {
          this.error = "Wi-Fi sync is open in another LuckyGain window.";
          this.emit();
          return;
        }
        this.emit();
        this.retry = window.setTimeout(() => void this.open(), 1200);
      };
    } catch (caught) {
      if (this.stopped) return;
      this.error =
        caught instanceof Error ? caught.message : "Could not open Wi-Fi sync.";
      this.emit();
      this.retry = window.setTimeout(() => void this.open(), 1500);
    }
  }
}

export const wifiHost = new WifiHost();
