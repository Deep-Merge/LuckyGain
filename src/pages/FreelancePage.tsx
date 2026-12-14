import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { format, parse } from "date-fns";
import { Link, useSearchParams } from "react-router-dom";
import { AnimatePresence, motion } from "framer-motion";
import {
  CalendarDays,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Eye,
  EyeOff,
} from "lucide-react";
import type {
  FreelanceBoard,
  FreelanceMilestone,
  FreelanceMonthCard,
} from "@/lib/db/freelance";
import { Money, Panel } from "@/components/ui/primitives";
import { cn } from "@/lib/cn";

const MONTH_BUTTONS = [
  { num: 12, short: "Dec" },
  { num: 11, short: "Nov" },
  { num: 10, short: "Oct" },
  { num: 9, short: "Sep" },
  { num: 8, short: "Aug" },
  { num: 7, short: "Jul" },
  { num: 6, short: "Jun" },
  { num: 5, short: "May" },
  { num: 4, short: "Apr" },
  { num: 3, short: "Mar" },
  { num: 2, short: "Feb" },
  { num: 1, short: "Jan" },
] as const;

function monthKey(year: number, monthNum: number): string {
  return `${year}-${String(monthNum).padStart(2, "0")}`;
}

function monthKeyLabel(month: string): string {
  return format(parse(`${month}-01`, "yyyy-MM-dd", new Date()), "MMMM yyyy");
}

function emptyMonthCard(month: string): FreelanceMonthCard {
  return {
    month,
    label: monthKeyLabel(month),
    grossCents: 0,
    transferFeeCents: 0,
    accountFeeCents: 0,
    feeCents: 0,
    incomeCents: 0,
    releasedCount: 0,
    projectCount: 0,
    projects: [],
  };
}

function formatReleasedAt(value: string | null | undefined): string {
  if (!value) return "—";
  try {
    const d = parse(value.trim().slice(0, 10), "yyyy-MM-dd", new Date());
    if (!Number.isNaN(d.getTime())) return format(d, "MMM d");
  } catch {
    /* fall through */
  }
  return value.trim().slice(0, 10);
}

type ReleasedRow = FreelanceMilestone & {
  client_name: string;
  project_name: string;
  project_id: string;
};

function releasedRowsForMonth(month: FreelanceMonthCard): ReleasedRow[] {
  return month.projects
    .flatMap((project) =>
      project.milestones.map((ms) => ({
        ...ms,
        client_name: project.client_name,
        project_name: project.name,
        project_id: project.id,
      })),
    )
    .sort((a, b) => (b.released_at ?? "").localeCompare(a.released_at ?? ""));
}

function usdWhole(cents: number): string {
  return new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    maximumFractionDigits: 0,
  }).format(cents / 100);
}

export function FreelancePage({ board }: { board: FreelanceBoard }) {
  const [searchParams] = useSearchParams();
  const focusProjectId = searchParams.get("project");
  const [year, setYear] = useState(() => new Date().getFullYear());
  const [pickerYear, setPickerYear] = useState(() => new Date().getFullYear());
  const [activeMonth, setActiveMonth] = useState(() =>
    monthKey(new Date().getFullYear(), new Date().getMonth() + 1),
  );
  const [showHiddenMonths, setShowHiddenMonths] = useState(false);
  const [periodOpen, setPeriodOpen] = useState(false);
  const pendingScrollRef = useRef<string | null>(null);
  const lastFocusRef = useRef<string | null>(null);
  const didInitScrollRef = useRef(false);
  const clickScrollLockRef = useRef(false);

  const currentMonthKey = useMemo(
    () => monthKey(new Date().getFullYear(), new Date().getMonth() + 1),
    [],
  );

  const yearBounds = useMemo(() => {
    const years = board.months.map((m) => Number(m.month.slice(0, 4)));
    const current = new Date().getFullYear();
    return {
      min: Math.min(current - 4, ...years, current),
      max: Math.max(current + 1, ...years, current),
    };
  }, [board.months]);

  const activityByMonth = useMemo(() => {
    const map = new Map<string, { count: number; netCents: number }>();
    for (const m of board.months) {
      map.set(m.month, {
        count: m.releasedCount,
        netCents: m.incomeCents,
      });
    }
    return map;
  }, [board.months]);

  /** Months with released work, oldest first — used by the ‹ › steppers. */
  const workMonths = useMemo(() => {
    const keys = new Set(
      board.months.filter((m) => m.releasedCount > 0).map((m) => m.month),
    );
    keys.add(currentMonthKey);
    return [...keys].sort();
  }, [board.months, currentMonthKey]);

  const yearMonths = useMemo(() => {
    return MONTH_BUTTONS.map((m) => {
      const key = monthKey(year, m.num);
      return (
        board.months.find((card) => card.month === key) ?? emptyMonthCard(key)
      );
    });
  }, [board.months, year]);

  const yearSummary = useMemo(() => {
    const worked = yearMonths.filter((m) => m.releasedCount > 0);
    const projectIds = new Set<string>();
    for (const m of worked) for (const p of m.projects) projectIds.add(p.id);
    const best = [...worked].sort((a, b) => b.incomeCents - a.incomeCents)[0];
    return {
      netCents: worked.reduce((s, m) => s + m.incomeCents, 0),
      grossCents: worked.reduce((s, m) => s + m.grossCents, 0),
      feeCents: worked.reduce(
        (s, m) => s + m.transferFeeCents + m.accountFeeCents,
        0,
      ),
      released: worked.reduce((s, m) => s + m.releasedCount, 0),
      projects: projectIds.size,
      activeMonths: worked.length,
      best: best ?? null,
    };
  }, [yearMonths]);

  const visibleMonths = useMemo(() => {
    if (showHiddenMonths) return yearMonths;
    return yearMonths.filter(
      (m) =>
        m.releasedCount > 0 ||
        m.month === currentMonthKey ||
        m.month === activeMonth,
    );
  }, [yearMonths, showHiddenMonths, currentMonthKey, activeMonth]);

  useLayoutEffect(() => {
    const now = new Date();
    const currentKey = monthKey(now.getFullYear(), now.getMonth() + 1);

    if (focusProjectId && lastFocusRef.current !== focusProjectId) {
      lastFocusRef.current = focusProjectId;
      didInitScrollRef.current = true;
      const host = board.months.find((m) =>
        m.projects.some((p) => p.id === focusProjectId),
      );
      if (!host) return;
      const y = Number(host.month.slice(0, 4));
      setYear(y);
      setActiveMonth(host.month);
      requestAnimationFrame(() => {
        document
          .getElementById(`freelance-month-${host.month}`)
          ?.scrollIntoView({ behavior: "instant", block: "start" });
      });
      return;
    }

    if (didInitScrollRef.current) return;
    didInitScrollRef.current = true;
    setYear(now.getFullYear());
    setActiveMonth(currentKey);
  }, [board.months, focusProjectId]);

  // Finish a scroll that had to wait for the month list to re-render.
  useEffect(() => {
    const key = pendingScrollRef.current;
    if (!key) return;
    const el = document.getElementById(`freelance-month-${key}`);
    if (!el) return;
    pendingScrollRef.current = null;
    clickScrollLockRef.current = true;
    requestAnimationFrame(() => {
      el.scrollIntoView({ behavior: "smooth", block: "start" });
      window.setTimeout(() => {
        clickScrollLockRef.current = false;
      }, 650);
    });
  }, [visibleMonths]);

  // Keep the month button in sync while scrolling the month panels
  useEffect(() => {
    const nodes = visibleMonths
      .map((m) => document.getElementById(`freelance-month-${m.month}`))
      .filter((el): el is HTMLElement => el != null);
    if (nodes.length === 0) return;

    const ratios = new Map<string, number>();

    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          const month = entry.target.id.replace("freelance-month-", "");
          ratios.set(month, entry.isIntersecting ? entry.intersectionRatio : 0);
        }
        if (clickScrollLockRef.current) return;

        let bestMonth: string | null = null;
        let bestScore = -1;
        for (const [month, ratio] of ratios) {
          if (ratio > bestScore) {
            bestScore = ratio;
            bestMonth = month;
          }
        }
        if (bestMonth && bestScore > 0) {
          setActiveMonth((current) =>
            current === bestMonth ? current : bestMonth!,
          );
        }
      },
      {
        root: null,
        rootMargin: "-12% 0px -55% 0px",
        threshold: [0, 0.15, 0.35, 0.55, 0.75, 1],
      },
    );

    for (const node of nodes) observer.observe(node);
    return () => observer.disconnect();
  }, [visibleMonths]);

  function goToMonth(key: string) {
    const y = Number(key.slice(0, 4));
    const hasWork = (activityByMonth.get(key)?.count ?? 0) > 0;
    const isPinned = key === currentMonthKey;
    const needsRender =
      y !== year || (!showHiddenMonths && !hasWork && !isPinned);
    if (y !== year) setYear(y);
    if (!showHiddenMonths && !hasWork && !isPinned) setShowHiddenMonths(true);
    setActiveMonth(key);
    if (needsRender) {
      pendingScrollRef.current = key;
      return;
    }
    clickScrollLockRef.current = true;
    document
      .getElementById(`freelance-month-${key}`)
      ?.scrollIntoView({ behavior: "smooth", block: "start" });
    window.setTimeout(() => {
      clickScrollLockRef.current = false;
    }, 650);
  }

  function stepMonth(delta: -1 | 1) {
    const list = workMonths;
    let idx = list.indexOf(activeMonth);
    if (idx === -1) {
      idx = list.findIndex((k) => k > activeMonth);
      if (idx === -1) idx = list.length;
      if (delta === 1) idx -= 1;
    }
    const next = list[idx + delta];
    if (next) goToMonth(next);
  }

  const canPrev = workMonths.some((k) => k < activeMonth);
  const canNext = workMonths.some((k) => k > activeMonth);

  return (
    <div className="mx-auto w-full max-w-[1180px] space-y-5">
      {/* Year income summary */}
      <section className="lux-hero grid gap-6 p-6 md:grid-cols-[1.1fr_1.6fr] md:items-end lg:p-7">
        <div className="min-w-0">
          <span className="lux-eyebrow">Freelance income · {year}</span>
          <div className="lux-figure mt-3 pb-1 text-[44px] tabular">
            <Money
              cents={yearSummary.netCents}
              className="!text-inherit !tracking-[-0.02em]"
            />
          </div>
          <p className="lux-sub mt-1.5 text-[12.5px]">
            {yearSummary.released} released · {yearSummary.projects} project
            {yearSummary.projects === 1 ? "" : "s"} · {yearSummary.activeMonths}{" "}
            active month
            {yearSummary.activeMonths === 1 ? "" : "s"}
          </p>
        </div>
        <div className="grid grid-cols-3 gap-4">
          <div className="lux-stat">
            <div className="lux-stat__label">Gross</div>
            <div className="lux-stat__value tabular">
              {usdWhole(yearSummary.grossCents)}
            </div>
          </div>
          <div className="lux-stat">
            <div className="lux-stat__label">Fees</div>
            <div className="lux-stat__value tabular">
              {usdWhole(yearSummary.feeCents)}
            </div>
          </div>
          <div className="lux-stat">
            <div className="lux-stat__label">Best month</div>
            <div className="lux-stat__value tabular">
              {yearSummary.best ? usdWhole(yearSummary.best.incomeCents) : "—"}
            </div>
            {yearSummary.best ? (
              <div className="lux-sub mt-0.5 text-[11px]">
                {format(
                  parse(
                    `${yearSummary.best.month}-01`,
                    "yyyy-MM-dd",
                    new Date(),
                  ),
                  "MMMM",
                )}
              </div>
            ) : null}
          </div>
        </div>
      </section>

      {/* Toolbar — month picker opens on demand, like Goods */}
      <div className="lux-sticky !mt-0">
        <div className="goods-activity-toolbar">
          <div className="goods-activity-toolbar__group">
            <span className="goods-activity-toolbar__label">Month</span>
            <div className="relative flex items-center gap-1">
              <button
                type="button"
                onClick={() => stepMonth(-1)}
                disabled={!canPrev}
                className="goods-period-step pressable"
                aria-label="Previous month with income"
              >
                <ChevronLeft className="h-3.5 w-3.5" />
              </button>
              <button
                type="button"
                onClick={() =>
                  setPeriodOpen((v) => {
                    if (!v) setPickerYear(year);
                    return !v;
                  })
                }
                className={cn(
                  "goods-period-btn pressable",
                  periodOpen && "goods-period-btn--open",
                )}
                aria-haspopup="dialog"
                aria-expanded={periodOpen}
              >
                <CalendarDays className="h-3.5 w-3.5 text-gold-dark" />
                <span className="tabular">{monthKeyLabel(activeMonth)}</span>
                <ChevronDown
                  className={cn(
                    "h-3.5 w-3.5 text-muted transition-transform duration-200",
                    periodOpen && "rotate-180",
                  )}
                />
              </button>
              <button
                type="button"
                onClick={() => stepMonth(1)}
                disabled={!canNext}
                className="goods-period-step pressable"
                aria-label="Next month with income"
              >
                <ChevronRight className="h-3.5 w-3.5" />
              </button>
              <FreelanceMonthPicker
                open={periodOpen}
                year={pickerYear}
                yearBounds={yearBounds}
                activeMonth={activeMonth}
                currentMonthKey={currentMonthKey}
                activityByMonth={activityByMonth}
                onYear={setPickerYear}
                onPick={(m) => {
                  setPeriodOpen(false);
                  goToMonth(m);
                }}
                onClose={() => setPeriodOpen(false)}
              />
            </div>
          </div>

          <div className="goods-activity-toolbar__group">
            <span className="text-[11.5px] text-muted">
              {visibleMonths.length} month
              {visibleMonths.length === 1 ? "" : "s"} shown
            </span>
            <button
              type="button"
              onClick={() => setShowHiddenMonths((v) => !v)}
              aria-pressed={showHiddenMonths}
              className={cn(
                "pressable inline-flex h-[1.875rem] items-center gap-1.5 rounded-[0.625rem] border px-2.5 text-[11.5px] font-semibold",
                showHiddenMonths
                  ? "border-emerald/30 bg-emerald-soft text-emerald"
                  : "border-line bg-white/80 text-muted hover:text-charcoal",
              )}
            >
              {showHiddenMonths ? (
                <EyeOff className="h-3.5 w-3.5" />
              ) : (
                <Eye className="h-3.5 w-3.5" />
              )}
              {showHiddenMonths ? "Hide empty months" : "Show empty months"}
            </button>
          </div>
        </div>
      </div>

      <div className="space-y-4">
        {visibleMonths.map((month) => (
          <div
            key={month.month}
            id={`freelance-month-${month.month}`}
            className="scroll-mt-28"
          >
            <MonthAccountingCard
              month={month}
              focusProjectId={focusProjectId}
              current={month.month === currentMonthKey}
            />
          </div>
        ))}
      </div>
    </div>
  );
}

function FreelanceMonthPicker({
  open,
  year,
  yearBounds,
  activeMonth,
  currentMonthKey,
  activityByMonth,
  onYear,
  onPick,
  onClose,
}: {
  open: boolean;
  year: number;
  yearBounds: { min: number; max: number };
  activeMonth: string;
  currentMonthKey: string;
  activityByMonth: Map<string, { count: number; netCents: number }>;
  onYear: (year: number) => void;
  onPick: (month: string) => void;
  onClose: () => void;
}) {
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    function onDown(e: MouseEvent) {
      const toggle = ref.current?.parentElement;
      if (toggle?.contains(e.target as Node)) return;
      onClose();
    }
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") onClose();
    }
    document.addEventListener("mousedown", onDown);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onDown);
      document.removeEventListener("keydown", onKey);
    };
  }, [open, onClose]);

  const yearNet = [...MONTH_BUTTONS].reduce(
    (s, m) => s + (activityByMonth.get(monthKey(year, m.num))?.netCents ?? 0),
    0,
  );

  return (
    <AnimatePresence>
      {open ? (
        <motion.div
          ref={ref}
          role="dialog"
          aria-label="Choose month"
          initial={{ opacity: 0, y: -6, scale: 0.98 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: -6, scale: 0.98 }}
          transition={{ duration: 0.18, ease: [0.22, 1, 0.36, 1] }}
          className="goods-period-pop !w-[20rem]"
        >
          <div className="mb-1 flex items-center justify-between">
            <button
              type="button"
              onClick={() => onYear(Math.max(yearBounds.min, year - 1))}
              disabled={year <= yearBounds.min}
              className="goods-period-step pressable"
              aria-label="Previous year"
            >
              <ChevronLeft className="h-3.5 w-3.5" />
            </button>
            <div className="font-display text-[16px] font-semibold tracking-tight text-charcoal tabular">
              {year}
            </div>
            <button
              type="button"
              onClick={() => onYear(Math.min(yearBounds.max, year + 1))}
              disabled={year >= yearBounds.max}
              className="goods-period-step pressable"
              aria-label="Next year"
            >
              <ChevronRight className="h-3.5 w-3.5" />
            </button>
          </div>
          <div className="mb-2.5 text-center text-[11px] text-muted">
            Year net{" "}
            <Money cents={yearNet} className="font-semibold text-emerald" />
          </div>
          <div className="grid grid-cols-3 gap-1.5">
            {[...MONTH_BUTTONS].reverse().map(({ num, short }) => {
              const key = monthKey(year, num);
              const meta = activityByMonth.get(key);
              const count = meta?.count ?? 0;
              const active = key === activeMonth;
              const isCurrent = key === currentMonthKey;
              return (
                <button
                  key={key}
                  type="button"
                  onClick={() => onPick(key)}
                  className={cn(
                    "goods-period-cell pressable",
                    active && "goods-period-cell--active",
                    count === 0 && "goods-period-cell--empty",
                  )}
                  aria-pressed={active}
                >
                  <span className="flex items-center gap-1 text-[12.5px] font-semibold tracking-tight">
                    {short}
                    {isCurrent ? (
                      <span
                        className="h-1.5 w-1.5 rounded-full bg-gold"
                        title="This month"
                      />
                    ) : null}
                  </span>
                  {count > 0 ? (
                    <>
                      <Money
                        cents={meta?.netCents ?? 0}
                        className="text-[11px] font-semibold tabular text-emerald"
                      />
                      <span className="text-[10px] tabular text-muted">
                        {count} released
                      </span>
                    </>
                  ) : (
                    <span className="text-[10.5px] text-muted">—</span>
                  )}
                </button>
              );
            })}
          </div>
        </motion.div>
      ) : null}
    </AnimatePresence>
  );
}

function MonthAccountingCard({
  month,
  focusProjectId,
  current,
}: {
  month: FreelanceMonthCard;
  focusProjectId?: string | null;
  current?: boolean;
}) {
  const rows = useMemo(() => releasedRowsForMonth(month), [month]);

  if (rows.length === 0) {
    return (
      <div className="flex items-center justify-between gap-3 rounded-2xl border border-dashed border-line bg-white/45 px-5 py-4">
        <div className="flex items-baseline gap-2.5">
          <h3 className="font-display text-[16px] font-semibold tracking-tight text-charcoal/80">
            {month.label}
          </h3>
          {current ? (
            <span className="rounded-full bg-gold-soft px-1.5 py-0.5 text-[9.5px] font-semibold tracking-wide text-gold-dark uppercase">
              Now
            </span>
          ) : null}
        </div>
        <span className="text-[12px] text-muted">No released income yet</span>
      </div>
    );
  }

  return (
    <Panel className="!overflow-hidden !p-0">
      <div className="px-6 pt-5 pb-4">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <div>
            <div className="flex items-baseline gap-2.5">
              <h3 className="font-display text-[19px] font-semibold tracking-tight text-charcoal">
                {month.label}
              </h3>
              {current ? (
                <span className="rounded-full bg-gold-soft px-1.5 py-0.5 text-[9.5px] font-semibold tracking-wide text-gold-dark uppercase">
                  Now
                </span>
              ) : null}
            </div>
            <p className="mt-0.5 text-[12px] text-muted">
              {month.releasedCount} released
              {month.projectCount > 0
                ? ` · ${month.projectCount} project${month.projectCount === 1 ? "" : "s"}`
                : ""}
            </p>
          </div>
          <div className="text-right">
            <div className="text-[10px] font-semibold tracking-[0.12em] text-muted uppercase">
              Net income
            </div>
            <Money
              cents={month.incomeCents}
              tone="income"
              className="font-display text-[26px] font-semibold"
            />
          </div>
        </div>

        <div className="mt-4 flex flex-wrap gap-x-8 gap-y-2 border-t border-line/70 pt-3.5">
          <Stat
            label="Gross"
            cents={month.grossCents}
            className="text-charcoal"
          />
          <Stat
            label="Transfer fee"
            cents={month.transferFeeCents}
            className="text-muted"
          />
          <Stat
            label="Account fee"
            cents={month.accountFeeCents}
            className="text-muted"
          />
        </div>
      </div>

      <div className="px-3 pb-3">
        <div className="overflow-x-auto rounded-xl bg-ivory-deep/35">
          <div className="min-w-[640px]">
            <div className="grid grid-cols-[4.75rem_minmax(0,1.45fr)_minmax(0,0.7fr)_5.75rem_5.25rem_5.75rem] items-center gap-x-3 border-b border-line/70 px-3 py-2 text-[10px] font-semibold tracking-[0.1em] text-muted uppercase">
              <span>Date</span>
              <span>Project</span>
              <span>Milestone</span>
              <span className="text-right">Gross</span>
              <span className="text-right">Fees</span>
              <span className="text-right">Net</span>
            </div>
            <ul className="divide-y divide-line/55">
              {rows.map((row) => {
                const focused = focusProjectId === row.project_id;
                return (
                  <li key={row.id}>
                    <Link
                      to={`/projects?project=${encodeURIComponent(row.project_id)}&milestone=${encodeURIComponent(row.id)}`}
                      id={`freelance-project-${row.project_id}-${month.month}`}
                      className={cn(
                        "grid grid-cols-[4.75rem_minmax(0,1.45fr)_minmax(0,0.7fr)_5.75rem_5.25rem_5.75rem] items-center gap-x-3 rounded-lg px-3 py-2.5 transition-colors duration-200 ease-[cubic-bezier(0.22,1,0.36,1)]",
                        "hover:bg-white focus-visible:bg-white",
                        focused && "bg-gold-soft/35",
                      )}
                    >
                      <div className="text-[12px] font-medium tabular tracking-tight text-muted">
                        {formatReleasedAt(row.released_at)}
                      </div>
                      <div className="min-w-0 truncate text-[12.5px] leading-snug">
                        <span className="font-semibold text-charcoal">
                          {row.client_name}
                        </span>
                        <span className="text-muted"> · </span>
                        <span className="text-charcoal/75">
                          {row.project_name}
                        </span>
                      </div>
                      <div className="min-w-0 truncate text-[12.5px] leading-snug text-charcoal/70">
                        {row.title || "Milestone"}
                      </div>
                      <div className="text-right">
                        <Money
                          cents={row.gross_cents}
                          className="text-[12px] font-medium tabular text-charcoal"
                        />
                      </div>
                      <div className="text-right">
                        <Money
                          cents={row.fee_cents}
                          className="text-[12px] font-medium tabular text-muted"
                        />
                      </div>
                      <div className="text-right">
                        <Money
                          cents={row.net_cents}
                          className="text-[12.5px] font-semibold tabular text-emerald"
                        />
                      </div>
                    </Link>
                  </li>
                );
              })}
            </ul>
          </div>
        </div>
      </div>
    </Panel>
  );
}

function Stat({
  label,
  cents,
  className,
}: {
  label: string;
  cents: number;
  className?: string;
}) {
  return (
    <div>
      <div className="text-[10px] font-semibold tracking-[0.1em] text-muted uppercase">
        {label}
      </div>
      <Money
        cents={cents}
        className={cn(
          "mt-0.5 block text-[14px] font-semibold tabular",
          className,
        )}
      />
    </div>
  );
}
