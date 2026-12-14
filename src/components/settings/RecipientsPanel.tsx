import { useState, useSyncExternalStore, type FormEvent } from "react";
import { ArrowDown, ArrowUp, Check, Pencil, Plus, Trash2, Undo2, X } from "lucide-react";
import { getDbVersion, subscribeDb } from "@/lib/db/client";
import {
  DEFAULT_WHOM,
  addRecipient,
  listRecipients,
  moveRecipient,
  recipientUsage,
  removeRecipient,
  renameRecipient,
} from "@/lib/db/recipients";
import { Users } from "lucide-react";
import { Panel, PanelTitle } from "@/components/ui/primitives";
import { cn } from "@/lib/cn";

const iconBtn =
  "pressable inline-flex h-8 w-8 items-center justify-center rounded-lg text-muted hover:bg-ivory-deep hover:text-charcoal disabled:pointer-events-none disabled:opacity-30";

/** Settings → For whom: add, rename, reorder and remove goods recipients. */
export function RecipientsPanel() {
  // Re-read whenever the ledger changes.
  useSyncExternalStore(subscribeDb, getDbVersion, () => 0);
  const all = listRecipients();
  const usage = recipientUsage();
  const active = all.filter((r) => r.active);
  const removed = all.filter((r) => !r.active);

  const [newName, setNewName] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editName, setEditName] = useState("");
  const [confirmRemoveId, setConfirmRemoveId] = useState<string | null>(null);

  function attempt(fn: () => void): boolean {
    try {
      fn();
      setError(null);
      return true;
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not save");
      return false;
    }
  }

  function onAdd(e: FormEvent) {
    e.preventDefault();
    if (attempt(() => addRecipient(newName))) setNewName("");
  }

  function onRename(id: string) {
    if (attempt(() => renameRecipient(id, editName))) setEditingId(null);
  }

  return (
    <Panel>
      <PanelTitle title="For whom" icon={<Users className="h-4 w-4" />} />
      <p className="mb-3 text-[13px] leading-relaxed text-muted">
        People you tag goods for. Removing someone only hides them from the
        pickers — goods already tagged keep their name and totals.
      </p>

      <ul className="divide-y divide-line/70 rounded-xl border border-line/80 bg-white/60">
        {active.map((r, i) => {
          const count = usage.get(r.id) ?? 0;
          const editing = editingId === r.id;
          const confirming = confirmRemoveId === r.id;
          return (
            <li key={r.id} className="flex items-center gap-3 px-3 py-2">
              <span
                className="h-3 w-3 shrink-0 rounded-full"
                style={{ background: r.color }}
                aria-hidden
              />
              {editing ? (
                <form
                  className="flex min-w-0 flex-1 items-center gap-1.5"
                  onSubmit={(e) => {
                    e.preventDefault();
                    onRename(r.id);
                  }}
                >
                  <input
                    className="field h-8 min-w-0 flex-1"
                    value={editName}
                    autoFocus
                    maxLength={40}
                    onChange={(e) => setEditName(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === "Escape") setEditingId(null);
                    }}
                    aria-label={`New name for ${r.label}`}
                  />
                  <button type="submit" className={iconBtn} aria-label="Save name">
                    <Check className="h-4 w-4" />
                  </button>
                  <button
                    type="button"
                    className={iconBtn}
                    onClick={() => setEditingId(null)}
                    aria-label="Cancel rename"
                  >
                    <X className="h-4 w-4" />
                  </button>
                </form>
              ) : (
                <div className="min-w-0 flex-1">
                  <div className="truncate text-[13.5px] font-semibold text-charcoal">
                    {r.label}
                  </div>
                  <div className="text-[11px] text-muted">
                    {count} good{count === 1 ? "" : "s"}
                  </div>
                </div>
              )}

              {!editing && confirming ? (
                <div className="flex items-center gap-1.5">
                  <span className="text-[11.5px] text-muted">Remove?</span>
                  <button
                    type="button"
                    className="pressable h-7 rounded-lg border border-coral/35 bg-coral-soft px-2.5 text-[11.5px] font-semibold text-coral"
                    onClick={() => {
                      attempt(() => removeRecipient(r.id));
                      setConfirmRemoveId(null);
                    }}
                  >
                    Remove
                  </button>
                  <button
                    type="button"
                    className="pressable h-7 rounded-lg border border-line px-2.5 text-[11.5px] font-semibold text-muted"
                    onClick={() => setConfirmRemoveId(null)}
                  >
                    Keep
                  </button>
                </div>
              ) : !editing ? (
                <div className="flex items-center">
                  <button
                    type="button"
                    className={iconBtn}
                    disabled={i === 0}
                    onClick={() => attempt(() => moveRecipient(r.id, -1))}
                    aria-label={`Move ${r.label} up`}
                  >
                    <ArrowUp className="h-3.5 w-3.5" />
                  </button>
                  <button
                    type="button"
                    className={iconBtn}
                    disabled={i === active.length - 1}
                    onClick={() => attempt(() => moveRecipient(r.id, 1))}
                    aria-label={`Move ${r.label} down`}
                  >
                    <ArrowDown className="h-3.5 w-3.5" />
                  </button>
                  <button
                    type="button"
                    className={iconBtn}
                    onClick={() => {
                      setEditingId(r.id);
                      setEditName(r.label);
                      setConfirmRemoveId(null);
                    }}
                    aria-label={`Rename ${r.label}`}
                  >
                    <Pencil className="h-3.5 w-3.5" />
                  </button>
                  <button
                    type="button"
                    className={cn(iconBtn, "hover:bg-coral-soft hover:text-coral")}
                    disabled={r.id === DEFAULT_WHOM}
                    title={r.id === DEFAULT_WHOM ? "“Me” is always kept" : undefined}
                    onClick={() => {
                      setConfirmRemoveId(r.id);
                      setEditingId(null);
                    }}
                    aria-label={`Remove ${r.label}`}
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </button>
                </div>
              ) : null}
            </li>
          );
        })}
      </ul>

      <form onSubmit={onAdd} className="mt-3 flex flex-wrap items-center gap-2">
        <input
          className="field h-10 min-w-[200px] flex-1"
          placeholder="Add a person, e.g. Mom"
          value={newName}
          maxLength={40}
          onChange={(e) => {
            setNewName(e.target.value);
            setError(null);
          }}
          aria-label="New person name"
        />
        <button
          type="submit"
          disabled={!newName.trim()}
          className="pressable inline-flex h-10 items-center gap-1.5 rounded-xl border border-[color-mix(in_srgb,var(--color-gold)_40%,transparent)] bg-[linear-gradient(180deg,color-mix(in_srgb,var(--color-gold-soft)_88%,white),color-mix(in_srgb,var(--color-gold-soft)_52%,white))] px-4 text-[12.5px] font-semibold text-[#7a5b1f] disabled:cursor-not-allowed disabled:opacity-45"
        >
          <Plus className="h-4 w-4" />
          Add
        </button>
      </form>
      {error ? <p className="mt-2 text-[12px] text-coral">{error}</p> : null}

      {removed.length > 0 ? (
        <div className="mt-4">
          <div className="mb-1.5 text-[11px] font-semibold tracking-[0.06em] text-muted uppercase">
            Removed
          </div>
          <div className="flex flex-wrap gap-1.5">
            {removed.map((r) => {
              const count = usage.get(r.id) ?? 0;
              return (
                <button
                  key={r.id}
                  type="button"
                  onClick={() => attempt(() => addRecipient(r.label))}
                  className="pressable inline-flex items-center gap-1.5 rounded-full border border-line bg-white/70 px-2.5 py-1 text-[11.5px] font-semibold text-muted hover:text-charcoal"
                  title="Bring back"
                >
                  <Undo2 className="h-3 w-3" />
                  {r.label}
                  {count > 0 ? (
                    <span className="font-medium text-muted/80">· {count}</span>
                  ) : null}
                </button>
              );
            })}
          </div>
        </div>
      ) : null}
    </Panel>
  );
}
