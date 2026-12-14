import { useLayoutEffect, useRef, useState } from "react";
import { cn } from "@/lib/cn";

/**
 * Segmented tabs with a gold pill that slides to the active option.
 * The pill is positioned with a plain CSS transform (GPU only) instead of a
 * framer-motion layout animation, which measured the whole page on every
 * render and stalled route transitions.
 */
export function LuxTabs<T extends string>({
  value,
  options,
  onChange,
  ariaLabel,
  size = "md",
  className,
}: {
  value: T;
  options: ReadonlyArray<{ id: T; label: string }>;
  onChange: (value: T) => void;
  ariaLabel: string;
  size?: "sm" | "md";
  className?: string;
}) {
  const btnRefs = useRef(new Map<T, HTMLButtonElement>());
  const [pill, setPill] = useState<{ x: number; w: number } | null>(null);
  const [animate, setAnimate] = useState(false);

  // Re-measure only when the selection or the set of labels changes.
  // Callers often pass a fresh options array each render; depending on it
  // forced a whole-page layout in the middle of every page mount.
  const labelsKey = options.map((o) => `${o.id}:${o.label}`).join("|");
  useLayoutEffect(() => {
    const el = btnRefs.current.get(value);
    if (!el) return;
    const next = { x: el.offsetLeft, w: el.offsetWidth };
    setPill((prev) =>
      prev && prev.x === next.x && prev.w === next.w ? prev : next,
    );
  }, [value, labelsKey]);

  // First placement snaps; later changes slide.
  useLayoutEffect(() => {
    if (pill && !animate) {
      const id = requestAnimationFrame(() => setAnimate(true));
      return () => cancelAnimationFrame(id);
    }
  }, [pill, animate]);

  return (
    <div
      role="tablist"
      aria-label={ariaLabel}
      className={cn("lux-tabs", size === "sm" && "lux-tabs--sm", className)}
    >
      {pill ? (
        <span
          aria-hidden
          className={cn("lux-tabs__pill", animate && "lux-tabs__pill--slide")}
          style={{
            width: pill.w,
            transform: `translateX(${pill.x}px)`,
          }}
        />
      ) : null}
      {options.map((o) => (
        <button
          key={o.id}
          ref={(el) => {
            if (el) btnRefs.current.set(o.id, el);
            else btnRefs.current.delete(o.id);
          }}
          type="button"
          role="tab"
          aria-selected={o.id === value}
          onClick={() => onChange(o.id)}
          className="lux-tabs__btn"
        >
          {o.label}
        </button>
      ))}
    </div>
  );
}
