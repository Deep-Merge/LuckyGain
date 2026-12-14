import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import {
  Check,
  Database,
  Eye,
  EyeOff,
  KeyRound,
  Lock,
  LockKeyhole,
  Repeat,
  ShieldCheck,
  ShieldAlert,
} from "lucide-react";
import {
  changePassword,
  hasPassword,
  setPassword,
} from "@/lib/auth";
import {
  downloadDatabaseBackup,
  mergeGoodsFromBackup,
  resetDatabase,
  restoreDatabaseFromBackup,
} from "@/lib/db/client";
import type { SettingsSnapshot } from "@/lib/db/domain";
import { Panel, PanelTitle, Pill } from "@/components/ui/primitives";
import { GoodsSyncPanel } from "@/components/settings/GoodsSyncPanel";
import { RecipientsPanel } from "@/components/settings/RecipientsPanel";
import { cn } from "@/lib/cn";

const btnPrimary =
  "pressable inline-flex h-10 items-center justify-center rounded-xl border border-[color-mix(in_srgb,var(--color-gold)_40%,transparent)] bg-[linear-gradient(180deg,color-mix(in_srgb,var(--color-gold-soft)_88%,white),color-mix(in_srgb,var(--color-gold-soft)_52%,white))] px-4 text-[12.5px] font-semibold text-[#7a5b1f] shadow-[inset_0_1px_0_rgb(255_255_255_/_0.75)] hover:border-[color-mix(in_srgb,var(--color-gold)_55%,transparent)] disabled:cursor-not-allowed disabled:opacity-45";

const btnSecondary =
  "pressable inline-flex h-10 items-center justify-center rounded-xl border border-[color-mix(in_srgb,var(--color-gold)_28%,#cfc5b4)] bg-[rgb(255_255_255_/_0.82)] px-4 text-[12.5px] font-semibold text-[#6b6358] hover:border-[color-mix(in_srgb,var(--color-gold)_42%,#cfc5b4)] hover:bg-white hover:text-[#3a3124] disabled:opacity-50";

const btnDanger =
  "pressable inline-flex h-10 items-center justify-center rounded-xl border border-coral/35 bg-coral-soft px-4 text-[12.5px] font-semibold text-coral hover:border-coral/50";

export function SettingsPage({
  snapshot,
  onSaveUsdCnyRate,
  onPasswordChanged,
}: {
  snapshot: SettingsSnapshot;
  onSaveUsdCnyRate: (rate: number) => void;
  onPasswordChanged?: () => void;
}) {
  const [rateDraft, setRateDraft] = useState(String(snapshot.usdCnyRate));
  const [rateError, setRateError] = useState<string | null>(null);
  const [backupName, setBackupName] = useState<string | null>(null);
  const [restoreBusy, setRestoreBusy] = useState(false);
  const [mergeNote, setMergeNote] = useState<string | null>(null);
  const restoreInputRef = useRef<HTMLInputElement>(null);
  const mergeInputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    setRateDraft(String(snapshot.usdCnyRate));
    setRateError(null);
  }, [snapshot.usdCnyRate]);

  return (
    <div className="mx-auto grid w-full max-w-4xl gap-5">
      <PasswordPanel onPasswordChanged={onPasswordChanged} />

      <RecipientsPanel />

      <Panel>
        <PanelTitle title="Exchange rate" icon={<Repeat className="h-4 w-4" />} />
        <p className="mb-3 text-[13px] leading-relaxed text-muted">
          Used on Insights → Freelance to convert USD ↔ Yuan for in-hand
          amounts.
        </p>
        <div className="flex flex-wrap items-end gap-2">
          <label className="block">
            <span className="mb-1 block text-[11px] font-medium uppercase tracking-[0.06em] text-muted">
              1 USD = CNY
            </span>
            <input
              className="field h-10 w-[140px] tabular font-semibold"
              inputMode="decimal"
              value={rateDraft}
              onChange={(e) => {
                setRateDraft(e.target.value);
                setRateError(null);
              }}
            />
          </label>
          <button
            type="button"
            className={btnPrimary}
            onClick={() => {
              const n = Number(rateDraft);
              if (!Number.isFinite(n) || n <= 0) {
                setRateError("Enter a positive rate");
                return;
              }
              onSaveUsdCnyRate(n);
            }}
          >
            Save rate
          </button>
          <Pill tone="neutral">Current {snapshot.usdCnyRate}</Pill>
        </div>
        {rateError ? (
          <p className="mt-2 text-[12.5px] text-coral">{rateError}</p>
        ) : null}
      </Panel>

      <GoodsSyncPanel />

      <Panel>
        <PanelTitle title="Backup & data" icon={<Database className="h-4 w-4" />} />
        <p className="mb-4 text-[13px] leading-relaxed text-muted">
          Download a{" "}
          <code className="rounded bg-ivory-deep px-1.5 py-0.5 text-[12px]">
            .sqlite
          </code>{" "}
          snapshot anytime — choose the folder when you save. Restore replaces
          the ledger on this computer. Merge goods brings a phone backup in
          beside the projects already here: a good is copied when the phone
          copy is newer, including its photo and wallet lines.
        </p>
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            className={btnPrimary}
            onClick={() => {
              void (async () => {
                try {
                  const saved = await downloadDatabaseBackup();
                  if (!saved) return;
                  setBackupName(saved);
                  setMergeNote(null);
                } catch (e) {
                  window.alert(
                    e instanceof Error ? e.message : "Could not create backup",
                  );
                }
              })();
            }}
          >
            Download database backup
          </button>
          <button
            type="button"
            disabled={restoreBusy}
            className={btnSecondary}
            onClick={() => restoreInputRef.current?.click()}
          >
            {restoreBusy ? "Restoring…" : "Restore from backup"}
          </button>
          <button
            type="button"
            disabled={restoreBusy}
            className={btnSecondary}
            onClick={() => mergeInputRef.current?.click()}
          >
            {restoreBusy ? "Working…" : "Merge goods"}
          </button>
          <input
            ref={restoreInputRef}
            type="file"
            accept=".sqlite,application/x-sqlite3,application/octet-stream"
            className="hidden"
            onChange={async (e) => {
              const file = e.target.files?.[0];
              e.target.value = "";
              if (!file) return;
              if (
                !window.confirm(
                  `Replace all local LuckyGain data with “${file.name}”? This cannot be undone.`,
                )
              ) {
                return;
              }
              setRestoreBusy(true);
              try {
                await restoreDatabaseFromBackup(file);
                window.location.reload();
              } catch (err) {
                window.alert(
                  err instanceof Error
                    ? err.message
                    : "Could not restore backup",
                );
                setRestoreBusy(false);
              }
            }}
          />
          <input
            ref={mergeInputRef}
            type="file"
            accept=".sqlite,application/x-sqlite3,application/octet-stream"
            className="hidden"
            onChange={async (e) => {
              const file = e.target.files?.[0];
              e.target.value = "";
              if (!file) return;
              if (
                !window.confirm(
                  `Merge goods from “${file.name}” into this computer? Projects, clients, and milestones stay. A good is updated when the phone copy is newer.`,
                )
              ) {
                return;
              }
              setRestoreBusy(true);
              setMergeNote(null);
              try {
                const result = await mergeGoodsFromBackup(file);
                const added =
                  result.inserted === 1 ? "1 added" : `${result.inserted} added`;
                const updated =
                  result.updated === 1
                    ? "1 updated"
                    : `${result.updated} updated`;
                const current =
                  result.unchanged === 1
                    ? "1 already current"
                    : `${result.unchanged} already current`;
                setMergeNote(
                  `Goods merged. ${updated}, ${added}, ${current}. Projects on this computer were left in place.`,
                );
                setRestoreBusy(false);
              } catch (err) {
                window.alert(
                  err instanceof Error ? err.message : "Could not merge goods",
                );
                setRestoreBusy(false);
              }
            }}
          />
          <button
            type="button"
            className={btnDanger}
            onClick={() => {
              if (window.confirm("Reset all LuckyGain local data and reload?")) {
                resetDatabase();
                window.location.reload();
              }
            }}
          >
            Reset local database
          </button>
        </div>
        {mergeNote ? (
          <p className="mt-3 text-[12.5px] text-emerald">{mergeNote}</p>
        ) : null}
        {backupName ? (
          <p className="mt-3 text-[12.5px] text-emerald">
            Saved to{" "}
            <code className="rounded bg-ivory-deep px-1.5 py-0.5 text-[12px]">
              {backupName}
            </code>
          </p>
        ) : null}
      </Panel>
    </div>
  );
}

function passwordStrength(pw: string): { score: number; label: string } {
  const v = pw.trim();
  if (!v) return { score: 0, label: "" };
  let score = 0;
  if (v.length >= 4) score += 1;
  if (v.length >= 8) score += 1;
  if (/[A-Z]/.test(v) && /[a-z]/.test(v)) score += 1;
  if (/\d/.test(v) && /[^A-Za-z0-9]/.test(v)) score += 1;
  else if (/\d/.test(v) || /[^A-Za-z0-9]/.test(v)) score += 0.5;
  const s = Math.min(4, Math.max(1, Math.round(score)));
  return { score: s, label: ["", "Weak", "Fair", "Good", "Strong"][s] };
}

const STRENGTH_COLOR = ["", "#E38874", "#D9A441", "#8BBF6A", "#3CB884"];

function SecretField({
  value,
  onChange,
  placeholder,
  autoComplete,
  icon,
  trailing,
}: {
  value: string;
  onChange: (v: string) => void;
  placeholder: string;
  autoComplete: string;
  icon: ReactNode;
  trailing?: ReactNode;
}) {
  const [show, setShow] = useState(false);
  return (
    <div className="lux-field">
      {icon}
      <input
        type={show ? "text" : "password"}
        autoComplete={autoComplete}
        placeholder={placeholder}
        className="field"
        value={value}
        onChange={(e) => onChange(e.target.value)}
        required
      />
      {trailing ? (
        <span className="pointer-events-none absolute right-11 text-emerald">
          {trailing}
        </span>
      ) : null}
      <button
        type="button"
        className="lux-field__action"
        onClick={() => setShow((v) => !v)}
        aria-label={show ? "Hide password" : "Show password"}
        tabIndex={-1}
      >
        {show ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
      </button>
    </div>
  );
}

function PasswordPanel({
  onPasswordChanged,
}: {
  onPasswordChanged?: () => void;
}) {
  const [secured, setSecured] = useState(() => hasPassword());
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [confirm, setConfirm] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [okMsg, setOkMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const strength = passwordStrength(next);
  const matches = confirm.length > 0 && next.trim() === confirm.trim();
  const mismatch = confirm.length > 0 && !matches;

  function clearNotes() {
    setError(null);
    setOkMsg(null);
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    clearNotes();
    try {
      if (next.trim().length < 4) {
        setError("Password must be at least 4 characters");
        return;
      }
      if (next.trim() !== confirm.trim()) {
        setError("New passwords do not match");
        return;
      }
      if (secured) {
        await changePassword(current, next);
        setOkMsg("Password updated");
      } else {
        await setPassword(next);
        setSecured(true);
        setOkMsg("Password saved — use Log out to lock this tab");
      }
      setCurrent("");
      setNext("");
      setConfirm("");
      onPasswordChanged?.();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not save password");
    } finally {
      setBusy(false);
    }
  }

  return (
    <Panel className="!p-0 overflow-hidden">
      <div className="grid md:grid-cols-[17rem_1fr]">
        {/* Status side */}
        <div className="lux-vault m-3 flex flex-col justify-between gap-6 md:mr-0">
          <div>
            <span className="lux-vault__ring">
              {secured ? (
                <ShieldCheck className="h-6 w-6" strokeWidth={1.6} />
              ) : (
                <ShieldAlert className="h-6 w-6" strokeWidth={1.6} />
              )}
            </span>
            <div className="lux-eyebrow mt-5">Ledger security</div>
            <div className="mt-1.5 font-display text-[22px] font-semibold tracking-tight text-[#f6efe0]">
              {secured ? "Protected" : "Not protected"}
            </div>
            <p className="lux-sub mt-2 text-[12px] leading-relaxed">
              {secured
                ? "LuckyGain asks for your password when it opens. Log out from the sidebar to lock it now."
                : "Anyone who opens this computer can see your ledger. Set a password to lock it."}
            </p>
          </div>
          <div className="flex items-center gap-2 text-[11px] text-[#e9cf95]">
            <Lock className="h-3.5 w-3.5" />
            Stored only on this device
          </div>
        </div>

        {/* Form side */}
        <form onSubmit={submit} className="flex flex-col gap-4 p-6 md:p-7">
          <div>
            <h2 className="font-display text-[19px] font-semibold tracking-tight text-charcoal">
              {secured ? "Change password" : "Set a password"}
            </h2>
            <p className="mt-1 text-[12.5px] text-muted">
              At least 4 characters. A longer phrase is safer.
            </p>
          </div>

          {secured ? (
            <label className="block">
              <span className="mb-1.5 block text-[10.5px] font-semibold tracking-[0.12em] text-muted uppercase">
                Current password
              </span>
              <SecretField
                value={current}
                onChange={(v) => {
                  setCurrent(v);
                  clearNotes();
                }}
                placeholder="Your current password"
                autoComplete="current-password"
                icon={<KeyRound />}
              />
            </label>
          ) : null}

          <div className="grid gap-4 sm:grid-cols-2">
            <label className="block">
              <span className="mb-1.5 block text-[10.5px] font-semibold tracking-[0.12em] text-muted uppercase">
                {secured ? "New password" : "Password"}
              </span>
              <SecretField
                value={next}
                onChange={(v) => {
                  setNext(v);
                  clearNotes();
                }}
                placeholder="New password"
                autoComplete="new-password"
                icon={<LockKeyhole />}
              />
            </label>
            <label className="block">
              <span className="mb-1.5 block text-[10.5px] font-semibold tracking-[0.12em] text-muted uppercase">
                Confirm
              </span>
              <SecretField
                value={confirm}
                onChange={(v) => {
                  setConfirm(v);
                  clearNotes();
                }}
                placeholder="Type it again"
                autoComplete="new-password"
                icon={<LockKeyhole />}
                trailing={matches ? <Check className="h-4 w-4" /> : null}
              />
            </label>
          </div>

          <div className="flex items-center gap-3">
            <div className="lux-strength flex-1" aria-hidden>
              {[1, 2, 3, 4].map((n) => (
                <span
                  key={n}
                  style={
                    strength.score >= n
                      ? { background: STRENGTH_COLOR[strength.score] }
                      : undefined
                  }
                />
              ))}
            </div>
            <span
              className="w-14 text-right text-[11px] font-semibold"
              style={{ color: STRENGTH_COLOR[strength.score] || undefined }}
            >
              {strength.label || " "}
            </span>
          </div>

          {mismatch ? (
            <p className="-mt-1 text-[12px] text-coral">
              Passwords don’t match yet
            </p>
          ) : null}
          {error ? <p className="text-[12.5px] text-coral">{error}</p> : null}
          {okMsg ? (
            <p className="inline-flex items-center gap-1.5 text-[12.5px] font-medium text-emerald">
              <Check className="h-4 w-4" /> {okMsg}
            </p>
          ) : null}

          <div className="flex items-center justify-end gap-3 border-t border-line/70 pt-4">
            <button
              type="submit"
              disabled={busy || next.trim().length < 4 || !matches}
              className={cn("lux-btn-gold pressable")}
            >
              <ShieldCheck className="h-4 w-4" />
              {busy
                ? "Saving…"
                : secured
                  ? "Update password"
                  : "Protect my ledger"}
            </button>
          </div>
        </form>
      </div>
    </Panel>
  );
}
