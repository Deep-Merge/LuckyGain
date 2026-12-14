import { useEffect, useRef, useState, type ReactNode } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { Check, ChevronDown } from "lucide-react";
import { cn } from "@/lib/cn";

export type DropdownOption<T extends string> = {
  value: T;
  label: string;
  /** Optional colour dot (e.g. a person's colour). */
  color?: string;
  hint?: ReactNode;
};

/** Compact combo box in the app's "project-sort" style. */
export function Dropdown<T extends string>({
  label,
  value,
  options,
  onChange,
  ariaLabel,
  minWidth = "9.5rem",
  align = "left",
}: {
  label?: string;
  value: T;
  options: DropdownOption<T>[];
  onChange: (value: T) => void;
  ariaLabel: string;
  minWidth?: string;
  align?: "left" | "right";
}) {
  const [open, setOpen] = useState(false);
  const rootRef = useRef<HTMLDivElement>(null);
  const current = options.find((o) => o.value === value) ?? options[0];

  useEffect(() => {
    if (!open) return;
    function onPointerDown(e: MouseEvent) {
      if (!rootRef.current?.contains(e.target as Node)) setOpen(false);
    }
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") setOpen(false);
    }
    window.addEventListener("mousedown", onPointerDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("mousedown", onPointerDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [open]);

  return (
    <div ref={rootRef} className="project-sort relative">
      <button
        type="button"
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-label={ariaLabel}
        onClick={() => setOpen((v) => !v)}
        style={{ minWidth }}
        className={cn(
          "project-sort__trigger !w-auto",
          open && "project-sort__trigger--open",
        )}
      >
        <span className="project-sort__label">
          {label ? (
            <>
              <span className="text-muted">{label}</span>
              <span className="project-sort__dot">·</span>
            </>
          ) : null}
          {current?.color ? (
            <span
              className="h-2 w-2 shrink-0 rounded-full"
              style={{ background: current.color }}
              aria-hidden
            />
          ) : null}
          <span className="truncate">{current?.label ?? "—"}</span>
        </span>
        <ChevronDown
          className={cn(
            "project-sort__chevron h-3.5 w-3.5 shrink-0",
            open && "project-sort__chevron--open",
          )}
          strokeWidth={2}
        />
      </button>
      <AnimatePresence>
        {open ? (
          <motion.ul
            role="listbox"
            aria-label={ariaLabel}
            initial={{ opacity: 0, y: -4 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, y: -3 }}
            transition={{ duration: 0.16, ease: "easeOut" }}
            style={{ minWidth }}
            className={cn(
              "project-sort__menu max-h-[320px] overflow-y-auto",
              align === "right" && "!right-0 !left-auto",
            )}
          >
            {options.map((o) => {
              const active = o.value === value;
              return (
                <li key={o.value} role="none">
                  <button
                    type="button"
                    role="option"
                    aria-selected={active}
                    onClick={() => {
                      onChange(o.value);
                      setOpen(false);
                    }}
                    className={cn(
                      "project-sort__option",
                      active && "project-sort__option--active",
                    )}
                  >
                    <span className="flex min-w-0 items-center gap-2">
                      {o.color ? (
                        <span
                          className="h-2 w-2 shrink-0 rounded-full"
                          style={{ background: o.color }}
                          aria-hidden
                        />
                      ) : null}
                      <span className="truncate">{o.label}</span>
                      {o.hint ? (
                        <span className="text-[11px] font-medium text-muted">
                          {o.hint}
                        </span>
                      ) : null}
                    </span>
                    {active ? (
                      <Check
                        className="h-3.5 w-3.5 shrink-0 text-emerald"
                        strokeWidth={2.4}
                      />
                    ) : (
                      <span className="h-3.5 w-3.5 shrink-0" />
                    )}
                  </button>
                </li>
              );
            })}
          </motion.ul>
        ) : null}
      </AnimatePresence>
    </div>
  );
}
