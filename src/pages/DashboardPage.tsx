import { useMemo, useState, type CSSProperties, type ReactNode } from "react";
import { AnimatePresence } from "framer-motion";
import { Link } from "react-router-dom";
import { format, parse, subMonths } from "date-fns";
import { motion } from "framer-motion";
import {
  Area,
  AreaChart,
  CartesianGrid,
  Cell,
  Pie,
  PieChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import {
  ArrowDownRight,
  ArrowUpRight,
  ChevronDown,
  ShoppingBag,
  Sparkles,
} from "lucide-react";
import { greetingFor } from "@/lib/dates";
import { fromCents } from "@/lib/money";
import {
  GOODS_CATEGORY_LABEL,
  displayWhom,
  isTaggedPartnerIncomeNote,
  isReturnFeeEntry,
  isWalletGood,
  isGoodEnabled,
  type GoodItem,
  type GoodsCategory,
  type GoodsWhomOption,
  type PurseBoard,
  type PurseEntry,
  type PurseMonthCard,
} from "@/lib/db/purse";
import {
  recipientColor,
  recipientLabel,
  type GoodsRecipient,
} from "@/lib/db/recipients";
import type { FreelanceBoard } from "@/lib/db/freelance";
import { Money, Panel } from "@/components/ui/primitives";
import { Dropdown } from "@/components/ui/Dropdown";
import { LuxTabs } from "@/components/ui/LuxTabs";
import { cn } from "@/lib/cn";

const CHART_RANGES = ["1Y", "6M", "3M", "All"] as const;
type ChartRange = (typeof CHART_RANGES)[number];

type ChartSeries = {
  id: string;
  label: string;
  color: string;
  fillId: string;
};

const BASE_SERIES: ChartSeries[] = [
  { id: "walletIn", label: "Wallet in", color: "#3CB884", fillId: "dashInc" },
  { id: "goodsFees", label: "Goods + fees", color: "#E38874", fillId: "dashExp" },
];


const DONUT_COLORS = [
  "#C9A25A",
  "#3CB884",
  "#E38874",
  "#7EB892",
  "#C4A88A",
  "#B8B0A0",
];

function emptyMonth(month: string): PurseMonthCard {
  let label = month;
  try {
    label = format(parse(`${month}-01`, "yyyy-MM-dd", new Date()), "MMMM yyyy");
  } catch {
    /* keep */
  }
  return {
    month,
    label,
    incomeCents: 0,
    withdrawCents: 0,
    goodsSpendCents: 0,
    netCents: 0,
    goodsCount: 0,
    byWhom: [],
    goods: [],
    incomeEntries: [],
    cashEntries: [],
  };
}

function walletIncomeCents(month: PurseMonthCard): number {
  return month.incomeEntries
    .filter((e) => !isTaggedPartnerIncomeNote(e.note))
    .reduce((s, e) => s + e.amountCents, 0);
}

function walletGoodsCents(goods: GoodItem[]): number {
  return goods
    .filter((g) => isWalletGood(g) && isGoodEnabled(g))
    .reduce((s, g) => s + g.priceCents, 0);
}

function returnFeeCents(
  entries: PurseEntry[],
  predicate: (e: PurseEntry) => boolean,
): number {
  return entries
    .filter((e) => isReturnFeeEntry(e) && predicate(e))
    .reduce((s, e) => s + e.amountCents, 0);
}

function whomWalletSpendCents(
  goods: GoodItem[],
  whom: GoodsWhomOption,
): number {
  return goods
    .filter((g) => isWalletGood(g) && isGoodEnabled(g) && displayWhom(g) === whom)
    .reduce((s, g) => s + g.priceCents, 0);
}

/** Outside-wallet spend tagged to Me / Jackie / Family. */
function whomSelfSpendCents(
  goods: GoodItem[],
  whom: GoodsWhomOption,
): number {
  return goods
    .filter((g) => !isWalletGood(g) && isGoodEnabled(g) && displayWhom(g) === whom)
    .reduce((s, g) => s + g.priceCents, 0);
}

function monthMetrics(board: PurseBoard, month: string) {
  const card = board.months.find((m) => m.month === month) ?? emptyMonth(month);
  const disabledIds = new Set(
    board.goods.filter((g) => !isGoodEnabled(g)).map((g) => g.id),
  );
  const walletIn = walletIncomeCents(card);
  const goods = walletGoodsCents(
    card.goods.filter((g) => g.purchasedOn.startsWith(month)),
  );
  const fees = returnFeeCents(
    board.entries,
    (e) =>
      e.occurredOn.startsWith(month) &&
      !(e.goodsId && disabledIds.has(e.goodsId)),
  );
  const monthPurchases = card.goods.filter((g) =>
    g.purchasedOn.startsWith(month),
  );
  return {
    month,
    label: format(parse(`${month}-01`, "yyyy-MM-dd", new Date()), "MMM"),
    fullLabel: card.label,
    walletIn,
    goods,
    fees,
    /** Per-whom spend: wallet goods and outside-wallet (Self) goods. */
    whomSpend: Object.fromEntries(
      [...new Set(monthPurchases.map((g) => displayWhom(g)))].map((w) => [
        w,
        {
          wallet: whomWalletSpendCents(monthPurchases, w),
          self: whomSelfSpendCents(monthPurchases, w),
        },
      ]),
    ) as Record<string, { wallet: number; self: number }>,
    net: walletIn - goods - fees,
    goodsCount: card.goodsCount,
  };
}

function pctChange(current: number, prior: number): number | null {
  if (prior === 0) return current === 0 ? 0 : null;
  return ((current - prior) / Math.abs(prior)) * 100;
}

function formatDotDate(iso: string): string {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  if (!y || !m || !d) return iso;
  return `${m}.${d}`;
}

function Trend({
  value,
  vsLabel,
}: {
  value: number | null;
  vsLabel: string;
}) {
  if (value == null) {
    return <span className="text-[11.5px] text-muted">New vs {vsLabel}</span>;
  }
  if (Math.abs(value) < 0.05) {
    return <span className="text-[11.5px] text-muted">Flat vs {vsLabel}</span>;
  }
  const up = value >= 0;
  return (
    <span
      className={cn(
        "inline-flex items-center gap-0.5 text-[11.5px] font-semibold",
        up ? "text-emerald" : "text-coral",
      )}
    >
      {up ? (
        <ArrowUpRight className="h-3.5 w-3.5" />
      ) : (
        <ArrowDownRight className="h-3.5 w-3.5" />
      )}
      {Math.abs(value).toFixed(1)}%
      <span className="ml-1 font-medium text-muted">vs {vsLabel}</span>
    </span>
  );
}

const TOOLTIP_STYLE = {
  borderRadius: 12,
  border: "1px solid #EBE4D8",
  background: "rgba(255,252,248,0.97)",
  boxShadow: "0 12px 28px -16px rgba(60,46,22,0.35)",
  fontSize: 12,
  padding: "8px 12px",
} as const;

function usd(cents: number): string {
  return new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    maximumFractionDigits: 0,
  }).format(cents / 100);
}

export function DashboardPage({
  userName,
  purse,
  freelance,
  pendingCents = 0,
}: {
  userName: string;
  monthAnchor?: Date;
  purse: PurseBoard;
  freelance?: FreelanceBoard | null;
  /** Unreleased milestone net still in the pipeline. */
  pendingCents?: number;
}) {
  const [range, setRange] = useState<ChartRange>("1Y");
  const [compareWhom, setCompareWhom] = useState<string>("none");
  const [ledgerOpen, setLedgerOpen] = useState(false);
  const recipients: GoodsRecipient[] = purse.recipients;
  const now = new Date();
  const currentMonth = format(now, "yyyy-MM");
  const priorMonth = format(subMonths(now, 1), "yyyy-MM");
  const year = now.getFullYear();

  /* ── Freelance income (the hero) ─────────────────────────── */
  const income = useMemo(() => {
    const anchor = parse(`${currentMonth}-01`, "yyyy-MM-dd", new Date());
    const months = freelance?.months ?? [];
    const byKey = new Map(months.map((m) => [m.month, m]));
    const yearMonths = months.filter((m) => m.month.startsWith(`${year}-`));
    const lastYear = months.filter((m) => m.month.startsWith(`${year - 1}-`));
    const yearNet = yearMonths.reduce((s, m) => s + m.incomeCents, 0);
    const lastYearNet = lastYear.reduce((s, m) => s + m.incomeCents, 0);
    const released = yearMonths.reduce((s, m) => s + m.releasedCount, 0);
    const best = [...yearMonths].sort((a, b) => b.incomeCents - a.incomeCents)[0];
    const trail: Array<{ key: string; month: string; net: number }> = [];
    for (let i = 11; i >= 0; i--) {
      const key = format(subMonths(anchor, i), "yyyy-MM");
      trail.push({
        key,
        month: format(parse(`${key}-01`, "yyyy-MM-dd", new Date()), "MMM"),
        net: fromCents(byKey.get(key)?.incomeCents ?? 0),
      });
    }
    return {
      yearNet,
      lastYearNet,
      released,
      best: best && best.incomeCents > 0 ? best : null,
      thisMonth: byKey.get(currentMonth)?.incomeCents ?? 0,
      allTime: freelance?.totals.releasedNetCents ?? 0,
      trail,
    };
  }, [freelance, year, currentMonth]);

  /* ── Wallet + goods ──────────────────────────────────────── */
  const allMonthKeys = useMemo(() => {
    const keys = new Set<string>();
    for (const m of purse.months) keys.add(m.month);
    for (const e of purse.entries) {
      if (e.kind === "deposit" || isReturnFeeEntry(e)) {
        keys.add(e.occurredOn.slice(0, 7));
      }
    }
    for (const g of purse.goods) keys.add(g.purchasedOn.slice(0, 7));
    keys.add(currentMonth);
    return [...keys].sort((a, b) => a.localeCompare(b));
  }, [purse, currentMonth]);

  const series = useMemo(
    () => allMonthKeys.map((m) => monthMetrics(purse, m)),
    [allMonthKeys, purse],
  );

  const chartSeries = useMemo(() => {
    if (range === "All") return series;
    const n = range === "1Y" ? 12 : range === "6M" ? 6 : 3;
    return series.slice(-n);
  }, [range, series]);

  const current = monthMetrics(purse, currentMonth);
  const prior = monthMetrics(purse, priorMonth);

  const statusClosing = useMemo(() => {
    const disabledIds = new Set(
      purse.goods.filter((g) => !isGoodEnabled(g)).map((g) => g.id),
    );
    const priorWalletIn = purse.entries
      .filter(
        (e) =>
          e.kind === "deposit" &&
          e.occurredOn.slice(0, 7) < currentMonth &&
          !isTaggedPartnerIncomeNote(e.note) &&
          !(e.goodsId && disabledIds.has(e.goodsId)),
      )
      .reduce((s, e) => s + e.amountCents, 0);
    const priorGoods = walletGoodsCents(
      purse.goods.filter((g) => g.purchasedOn.slice(0, 7) < currentMonth),
    );
    const priorFees = returnFeeCents(
      purse.entries,
      (e) =>
        e.occurredOn.slice(0, 7) < currentMonth &&
        !(e.goodsId && disabledIds.has(e.goodsId)),
    );
    return priorWalletIn - priorGoods - priorFees + current.net;
  }, [purse, currentMonth, current.net]);

  const whomRows = useMemo(() => {
    const map = new Map<
      GoodsWhomOption,
      { spendCents: number; count: number }
    >();
    for (const r of recipients) {
      if (r.active) map.set(r.id, { spendCents: 0, count: 0 });
    }
    for (const g of purse.goods) {
      if (!isGoodEnabled(g)) continue;
      const whom = displayWhom(g);
      let slot = map.get(whom);
      if (!slot) {
        slot = { spendCents: 0, count: 0 };
        map.set(whom, slot);
      }
      slot.spendCents += g.priceCents;
      slot.count += 1;
    }
    return [...map.entries()]
      .map(([whom, v]) => ({ whom, ...v }))
      .sort((a, b) => b.spendCents - a.spendCents);
  }, [purse.goods, recipients]);

  const categorySpend = useMemo(() => {
    const map = new Map<GoodsCategory, number>();
    for (const g of purse.goods) {
      if (!isGoodEnabled(g)) continue;
      map.set(g.category, (map.get(g.category) ?? 0) + g.priceCents);
    }
    const rows = [...map.entries()]
      .map(([id, cents]) => ({
        id,
        name: GOODS_CATEGORY_LABEL[id],
        cents,
        value: fromCents(cents),
      }))
      .sort((a, b) => b.cents - a.cents);
    const total = rows.reduce((s, r) => s + r.cents, 0);
    return { rows, total };
  }, [purse.goods]);

  const recentGoods = useMemo(
    () =>
      [...purse.goods]
        .sort((a, b) =>
          `${b.purchasedOn}T${b.createdAt}`.localeCompare(
            `${a.purchasedOn}T${a.createdAt}`,
          ),
        )
        .slice(0, 5),
    [purse.goods],
  );

  const compareRecipient =
    compareWhom === "none"
      ? null
      : (recipients.find((r) => r.id === compareWhom) ?? null);

  const chartSeriesList: ChartSeries[] = [
    ...BASE_SERIES,
    ...(compareRecipient
      ? [
          {
            id: "whom",
            label: compareRecipient.label,
            color: compareRecipient.color,
            fillId: "dashWhom",
          },
        ]
      : []),
  ];

  const chartData = chartSeries.map((m) => {
    const spend = compareRecipient ? m.whomSpend[compareRecipient.id] : null;
    return {
      month: m.label,
      key: m.month,
      walletIn: fromCents(m.walletIn),
      goodsFees: fromCents(m.goods + m.fees),
      whom: fromCents((spend?.wallet ?? 0) + (spend?.self ?? 0)),
    };
  });

  const whomTotal = whomRows.reduce((s, r) => s + r.spendCents, 0);
  const yoy =
    income.lastYearNet > 0
      ? ((income.yearNet - income.lastYearNet) / income.lastYearNet) * 100
      : null;

  return (
    <div className="space-y-6">
      <motion.div
        initial={{ opacity: 0, y: 8 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.28 }}
        className="flex flex-wrap items-end justify-between gap-3"
      >
        <div>
          <p className="text-[12px] font-medium tracking-wide text-gold-dark">
            {greetingFor(userName)}
          </p>
          <h2 className="mt-1 font-display text-[30px] leading-[1.12] font-semibold tracking-tight text-charcoal text-balance">
            Your fortune, at a glance.
          </h2>
        </div>
        <Link
          to="/goods"
          className="pressable inline-flex h-9 items-center gap-1.5 rounded-[10px] border border-line bg-panel px-3 text-[12.5px] font-semibold text-charcoal transition hover:border-gold/40"
        >
          <ShoppingBag className="h-3.5 w-3.5 text-gold-dark" />
          Open Goods
          <ArrowUpRight className="h-3.5 w-3.5 text-gold-dark" />
        </Link>
      </motion.div>

      {/* Income hero */}
      <section className="lux-hero grid gap-6 p-7 lg:grid-cols-[1.15fr_1fr] lg:p-8">
        <div className="flex min-w-0 flex-col">
          <div className="flex flex-wrap items-center gap-2.5">
            <span className="lux-eyebrow">Freelance income · {year}</span>
            {yoy != null ? (
              <span className="lux-chip">
                {yoy >= 0 ? (
                  <ArrowUpRight className="h-3 w-3 text-[#8fe0b9]" />
                ) : (
                  <ArrowDownRight className="h-3 w-3 text-[#f3a08d]" />
                )}
                {Math.abs(yoy).toFixed(0)}% vs {year - 1}
              </span>
            ) : null}
          </div>
          <div className="lux-figure mt-4 pb-1 text-[54px] tabular">
            {usd(income.yearNet)}
          </div>
          <p className="lux-sub mt-2 text-[13px]">
            Net after fees · {income.released} milestone
            {income.released === 1 ? "" : "s"} released this year
          </p>

          <div className="mt-auto grid grid-cols-3 gap-4 pt-8">
            <div className="lux-stat">
              <div className="lux-stat__label">{format(now, "MMMM")}</div>
              <div className="lux-stat__value tabular">
                {usd(income.thisMonth)}
              </div>
              <div className="lux-sub mt-0.5 text-[11px]">This month</div>
            </div>
            <div className="lux-stat">
              <div className="lux-stat__label">Best month</div>
              <div className="lux-stat__value tabular">
                {income.best ? usd(income.best.incomeCents) : "—"}
              </div>
              {income.best ? (
                <div className="lux-sub mt-0.5 text-[11px]">
                  {format(
                    parse(`${income.best.month}-01`, "yyyy-MM-dd", new Date()),
                    "MMMM",
                  )}
                </div>
              ) : null}
            </div>
            <div className="lux-stat">
              <div className="lux-stat__label">Pipeline</div>
              <div className="lux-stat__value tabular">{usd(pendingCents)}</div>
              <div className="lux-sub mt-0.5 text-[11px]">Not released yet</div>
            </div>
          </div>
        </div>

        <div className="flex min-h-[230px] flex-col">
          <div className="flex items-center justify-between">
            <span className="lux-eyebrow">Last 12 months</span>
            <Link
              to="/freelance"
              className="inline-flex items-center gap-1 text-[11.5px] font-semibold text-[#e9cf95] transition-colors hover:text-[#fff3d6]"
            >
              Freelance board <ArrowUpRight className="h-3.5 w-3.5" />
            </Link>
          </div>
          <div className="mt-3 min-h-0 flex-1">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart
                data={income.trail}
                margin={{ top: 8, right: 4, bottom: 0, left: 4 }}
              >
                <defs>
                  <linearGradient id="heroGold" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="0%" stopColor="#E9C983" stopOpacity={0.5} />
                    <stop offset="100%" stopColor="#E9C983" stopOpacity={0} />
                  </linearGradient>
                </defs>
                <XAxis
                  dataKey="month"
                  tick={{ fill: "rgba(246,239,224,0.45)", fontSize: 10.5 }}
                  axisLine={false}
                  tickLine={false}
                  interval={1}
                  padding={{ left: 12, right: 12 }}
                />
                <YAxis hide />
                <Tooltip
                  cursor={{ stroke: "rgba(233,201,131,0.35)" }}
                  contentStyle={{
                    ...TOOLTIP_STYLE,
                    background: "rgba(16,41,31,0.96)",
                    border: "1px solid rgba(214,178,104,0.35)",
                    color: "#f6efe0",
                  }}
                  labelStyle={{ color: "rgba(246,239,224,0.6)" }}
                  itemStyle={{ color: "#f1d9a2" }}
                  formatter={(v) => [
                    typeof v === "number" ? usd(v * 100) : v,
                    "Net",
                  ]}
                />
                <Area
                  isAnimationActive={false}
                  type="monotone"
                  dataKey="net"
                  stroke="#E9C983"
                  strokeWidth={2.2}
                  fill="url(#heroGold)"
                  dot={false}
                  activeDot={{ r: 4, fill: "#fff3d6", stroke: "#c9a25a" }}
                />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </div>
      </section>

      {/* Wallet at a glance */}
      <div className="grid gap-4 md:grid-cols-3">
        <StatCard
          label="Wallet balance"
          cents={statusClosing}
          accent="#C19A55"
          hint={
            <span className="text-[11.5px] text-muted">Running total · Yuan</span>
          }
          tone={statusClosing >= 0 ? "default" : "expense"}
        />
        <StatCard
          label={`Wallet in · ${format(now, "MMM")}`}
          cents={current.walletIn}
          accent="#3CB884"
          tone="income"
          hint={
            <Trend
              value={pctChange(current.walletIn, prior.walletIn)}
              vsLabel={prior.label}
            />
          }
        />
        <StatCard
          label={`Goods spend · ${format(now, "MMM")}`}
          cents={current.goods + current.fees}
          accent="#E38874"
          hint={
            <Trend
              value={pctChange(current.goods, prior.goods)}
              vsLabel={prior.label}
            />
          }
        />
      </div>

      {/* Chart + by whom */}
      <div className="grid gap-6 xl:grid-cols-[1.6fr_1fr]">
        <Panel className="!p-6">
          <div className="mb-5 flex flex-wrap items-start justify-between gap-3">
            <div>
              <h3 className="font-display text-[17px] font-semibold text-charcoal">
                Cash flow
              </h3>
              <div className="mt-1.5 flex flex-wrap items-center gap-3 text-[11.5px] text-muted">
                {chartSeriesList.map((s) => (
                  <span key={s.id} className="inline-flex items-center gap-1.5">
                    <span
                      className="h-[3px] w-3.5 rounded-full"
                      style={{ background: s.color }}
                    />
                    {s.label}
                  </span>
                ))}
              </div>
            </div>
            <div className="flex items-center gap-2">
              <Dropdown<string>
                ariaLabel="Compare a person"
                value={compareWhom}
                minWidth="8.5rem"
                align="right"
                onChange={setCompareWhom}
                options={[
                  { value: "none", label: "No person" },
                  ...recipients
                    .filter((r) => r.active)
                    .map((r) => ({ value: r.id, label: r.label, color: r.color })),
                ]}
              />
              <LuxTabs
                size="sm"
                ariaLabel="Chart range"
                value={range}
                onChange={setRange}
                options={CHART_RANGES.map((r) => ({ id: r, label: r }))}
              />
            </div>
          </div>

          <div className="h-[270px]">
            {chartData.length === 0 ? (
              <p className="flex h-full items-center justify-center text-[13px] text-muted">
                No month data yet.
              </p>
            ) : (
              <ResponsiveContainer width="100%" height="100%">
                <AreaChart data={chartData} margin={{ left: -6, right: 6 }}>
                  <defs>
                    {chartSeriesList.map((s) => (
                      <linearGradient
                        key={s.fillId}
                        id={s.fillId}
                        x1="0"
                        y1="0"
                        x2="0"
                        y2="1"
                      >
                        <stop offset="0%" stopColor={s.color} stopOpacity={0.26} />
                        <stop offset="100%" stopColor={s.color} stopOpacity={0} />
                      </linearGradient>
                    ))}
                  </defs>
                  <CartesianGrid
                    stroke="#EFE9DE"
                    strokeDasharray="2 6"
                    vertical={false}
                  />
                  <XAxis
                    dataKey="month"
                    tick={{ fill: "#9A968A", fontSize: 11 }}
                    axisLine={false}
                    tickLine={false}
                    dy={6}
                  />
                  <YAxis
                    tick={{ fill: "#9A968A", fontSize: 11 }}
                    axisLine={false}
                    tickLine={false}
                    width={48}
                    tickFormatter={(v: number) =>
                      v >= 1000
                        ? `¥${(v / 1000).toFixed(v % 1000 ? 1 : 0)}k`
                        : `¥${v}`
                    }
                  />
                  <Tooltip
                    cursor={{ stroke: "#D9CDB5", strokeDasharray: "3 4" }}
                    contentStyle={TOOLTIP_STYLE}
                    formatter={(value, name) => {
                      const label =
                        chartSeriesList.find((s) => s.id === name)?.label ??
                        name;
                      return typeof value === "number"
                        ? [`¥${value.toFixed(2)}`, label]
                        : [value, label];
                    }}
                  />
                  {chartSeriesList.map((s) => (
                    <Area
                      isAnimationActive={false}
                      key={s.id}
                      type="monotone"
                      dataKey={s.id}
                      name={s.id}
                      stroke={s.color}
                      fill={`url(#${s.fillId})`}
                      strokeWidth={2.2}
                      dot={false}
                      activeDot={{ r: 4, strokeWidth: 2, stroke: "#fff" }}
                    />
                  ))}
                </AreaChart>
              </ResponsiveContainer>
            )}
          </div>
        </Panel>

        <Panel className="!p-6">
          <div className="mb-5 flex items-baseline justify-between gap-2">
            <h3 className="font-display text-[17px] font-semibold text-charcoal">
              By whom
            </h3>
            <span className="text-[11.5px] text-muted">All-time goods</span>
          </div>
          <div className="space-y-4">
            {whomRows.map((row) => {
              const max = Math.max(whomRows[0]?.spendCents ?? 1, 1);
              const color = recipientColor(recipients, row.whom);
              const pct =
                whomTotal > 0 ? (row.spendCents / whomTotal) * 100 : 0;
              return (
                <div key={row.whom}>
                  <div className="mb-1.5 flex items-baseline justify-between gap-2">
                    <span className="inline-flex items-center gap-2 text-[13px] font-semibold text-charcoal">
                      <span
                        className="h-2 w-2 rounded-full"
                        style={{ background: color }}
                      />
                      {recipientLabel(recipients, row.whom)}
                      <span className="text-[11px] font-medium text-muted">
                        {pct.toFixed(0)}%
                      </span>
                    </span>
                    <Money
                      currency="CNY"
                      cents={row.spendCents}
                      className="text-[13.5px] font-semibold text-charcoal"
                    />
                  </div>
                  <div className="lg-progress lg-progress--sm">
                    <div
                      className="lg-progress__fill"
                      style={
                        {
                          width: `${(row.spendCents / max) * 100}%`,
                          "--lg-progress-from": color,
                          "--lg-progress-mid": `color-mix(in srgb, ${color} 82%, white)`,
                          "--lg-progress-to": `color-mix(in srgb, ${color} 72%, #3a3124)`,
                        } as CSSProperties
                      }
                    />
                  </div>
                </div>
              );
            })}
            <div className="flex items-baseline justify-between border-t border-line/80 pt-4">
              <span className="text-[11px] font-semibold tracking-[0.12em] text-muted uppercase">
                Total
              </span>
              <Money
                currency="CNY"
                cents={whomTotal}
                className="font-display text-[18px] font-semibold text-charcoal"
              />
            </div>
          </div>
        </Panel>
      </div>

      {/* Recent + spending donut */}
      <div className="grid gap-6 xl:grid-cols-[1.35fr_1fr]">
        <Panel className="!p-6">
          <div className="mb-2 flex items-center justify-between">
            <h3 className="font-display text-[17px] font-semibold text-charcoal">
              Recent goods
            </h3>
            <Link
              to="/goods"
              className="inline-flex items-center gap-1 text-[12px] font-semibold text-gold-dark hover:underline"
            >
              View all <ArrowUpRight className="h-3.5 w-3.5" />
            </Link>
          </div>
          {recentGoods.length === 0 ? (
            <p className="py-8 text-center text-[13px] text-muted">
              No purchases yet.
            </p>
          ) : (
            <ul className="divide-y divide-line/60">
              {recentGoods.map((g) => {
                const outside = !isWalletGood(g);
                const color = recipientColor(recipients, displayWhom(g));
                return (
                  <li
                    key={g.id}
                    className="flex items-center justify-between gap-3 py-3"
                  >
                    <div className="flex min-w-0 items-center gap-3">
                      <span
                        className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl font-display text-[13px] font-semibold"
                        style={{
                          background: `color-mix(in srgb, ${color} 15%, white)`,
                          color: `color-mix(in srgb, ${color} 70%, #2a2418)`,
                        }}
                      >
                        {g.title.trim().charAt(0).toUpperCase() || "·"}
                      </span>
                      <div className="min-w-0">
                        <div className="truncate text-[13.5px] font-semibold text-charcoal">
                          {g.title}
                        </div>
                        <div className="text-[11.5px] text-muted">
                          {GOODS_CATEGORY_LABEL[g.category]} ·{" "}
                          {recipientLabel(recipients, displayWhom(g))}
                          {outside ? " · Self" : ""} ·{" "}
                          {formatDotDate(g.purchasedOn)}
                        </div>
                      </div>
                    </div>
                    <Money
                      currency="CNY"
                      cents={-g.priceCents}
                      signed
                      className={cn(
                        "shrink-0 text-[13.5px] font-semibold",
                        outside ? "text-muted" : "text-coral",
                      )}
                    />
                  </li>
                );
              })}
            </ul>
          )}
        </Panel>

        <Panel className="!p-6">
          <div className="mb-3 flex items-baseline justify-between gap-2">
            <h3 className="font-display text-[17px] font-semibold text-charcoal">
              Where it goes
            </h3>
            <span className="text-[11.5px] text-muted">By category</span>
          </div>
          {categorySpend.rows.length === 0 ? (
            <p className="py-10 text-center text-[13px] text-muted">
              No category spend yet.
            </p>
          ) : (
            <div className="flex flex-col items-center gap-5 sm:flex-row">
              <div className="relative h-[176px] w-[176px] shrink-0">
                <ResponsiveContainer width="100%" height="100%">
                  <PieChart>
                    <Pie
                      isAnimationActive={false}
                      data={categorySpend.rows.slice(0, 6)}
                      dataKey="value"
                      nameKey="name"
                      innerRadius={62}
                      outerRadius={80}
                      paddingAngle={2.5}
                      cornerRadius={4}
                      stroke="none"
                    >
                      {categorySpend.rows.slice(0, 6).map((row, i) => (
                        <Cell
                          key={row.id}
                          fill={DONUT_COLORS[i % DONUT_COLORS.length]}
                        />
                      ))}
                    </Pie>
                    <Tooltip
                      formatter={(value) =>
                        typeof value === "number"
                          ? [`¥${value.toFixed(2)}`, "Spend"]
                          : [value, "Spend"]
                      }
                      contentStyle={TOOLTIP_STYLE}
                    />
                  </PieChart>
                </ResponsiveContainer>
                <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center">
                  <div className="text-[10px] font-semibold tracking-[0.14em] text-muted uppercase">
                    Total
                  </div>
                  <Money
                    currency="CNY"
                    cents={categorySpend.total}
                    className="font-display text-[16px] font-semibold text-charcoal"
                  />
                </div>
              </div>
              <div className="w-full min-w-0 flex-1 space-y-2.5">
                {categorySpend.rows.slice(0, 5).map((row, i) => {
                  const pct =
                    categorySpend.total > 0
                      ? (row.cents / categorySpend.total) * 100
                      : 0;
                  return (
                    <div
                      key={row.id}
                      className="flex items-center justify-between gap-2 text-[12.5px]"
                    >
                      <span className="inline-flex min-w-0 items-center gap-2 text-charcoal">
                        <span
                          className="h-2 w-2 shrink-0 rounded-full"
                          style={{
                            background: DONUT_COLORS[i % DONUT_COLORS.length],
                          }}
                        />
                        <span className="truncate font-medium">{row.name}</span>
                        <span className="text-muted">{pct.toFixed(0)}%</span>
                      </span>
                      <Money
                        currency="CNY"
                        cents={row.cents}
                        className="shrink-0 text-[12.5px] font-semibold text-charcoal"
                      />
                    </div>
                  );
                })}
              </div>
            </div>
          )}
        </Panel>
      </div>

      {/* Monthly ledger — folded away until needed */}
      <Panel className="!overflow-hidden !p-0">
        <button
          type="button"
          onClick={() => setLedgerOpen((v) => !v)}
          aria-expanded={ledgerOpen}
          className="flex w-full items-center justify-between gap-3 px-6 py-4 text-left transition-colors hover:bg-ivory-deep/40"
        >
          <span>
            <span className="block font-display text-[17px] font-semibold text-charcoal">
              Monthly ledger
            </span>
            <span className="mt-0.5 block text-[12px] text-muted">
              Wallet in · goods · fees · net for every month
            </span>
          </span>
          <span className="inline-flex items-center gap-1.5 text-[12px] font-semibold text-gold-dark">
            {ledgerOpen ? "Hide" : "Show"}
            <ChevronDown
              className={cn(
                "h-4 w-4 transition-transform duration-300",
                ledgerOpen && "rotate-180",
              )}
            />
          </span>
        </button>
        <AnimatePresence initial={false}>
          {ledgerOpen ? (
            <motion.div
              initial={{ height: 0, opacity: 0 }}
              animate={{ height: "auto", opacity: 1 }}
              exit={{ height: 0, opacity: 0 }}
              transition={{ duration: 0.3, ease: [0.22, 1, 0.36, 1] }}
              className="overflow-hidden"
            >
              <div className="overflow-x-auto border-t border-line">
                <table className="w-full min-w-[640px] text-left">
                  <thead>
                    <tr className="border-b border-line bg-ivory-deep/50 text-[10.5px] font-semibold tracking-[0.1em] text-muted uppercase">
                      <th className="px-6 py-2.5 font-semibold">Month</th>
                      <th className="px-4 py-2.5 text-right font-semibold">In</th>
                      <th className="px-4 py-2.5 text-right font-semibold">
                        Goods
                      </th>
                      <th className="px-4 py-2.5 text-right font-semibold">
                        Fees
                      </th>
                      <th className="px-6 py-2.5 text-right font-semibold">Net</th>
                    </tr>
                  </thead>
                  <tbody>
                    {[...series].reverse().map((m) => (
                      <tr
                        key={m.month}
                        className="border-b border-line/60 last:border-0"
                      >
                        <td className="px-6 py-3 text-[13px] font-semibold text-charcoal">
                          {m.fullLabel}
                          {m.month === currentMonth ? (
                            <span className="ml-2 rounded-full bg-gold-soft px-1.5 py-0.5 text-[9.5px] font-semibold tracking-wide text-gold-dark uppercase">
                              Now
                            </span>
                          ) : null}
                        </td>
                        <td className="px-4 py-3 text-right">
                          <Money
                            currency="CNY"
                            cents={m.walletIn}
                            className="text-[13px] font-semibold text-emerald"
                          />
                        </td>
                        <td className="px-4 py-3 text-right">
                          <Money
                            currency="CNY"
                            cents={m.goods}
                            className="text-[13px] font-semibold text-charcoal"
                          />
                        </td>
                        <td className="px-4 py-3 text-right">
                          <Money
                            currency="CNY"
                            cents={m.fees}
                            className="text-[13px] font-semibold text-muted"
                          />
                        </td>
                        <td className="px-6 py-3 text-right">
                          <Money
                            currency="CNY"
                            cents={m.net}
                            signed
                            className={cn(
                              "text-[13px] font-semibold",
                              m.net >= 0 ? "text-emerald" : "text-coral",
                            )}
                          />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </motion.div>
          ) : null}
        </AnimatePresence>
      </Panel>

      <p className="flex items-center justify-center gap-1.5 pb-2 text-[10.5px] font-semibold tracking-[0.22em] text-gold-dark/60 uppercase">
        <Sparkles className="h-3 w-3" /> Make your luck
      </p>
    </div>
  );
}

function StatCard({
  label,
  cents,
  hint,
  accent,
  tone = "default",
}: {
  label: string;
  cents: number;
  hint: ReactNode;
  accent: string;
  tone?: "default" | "income" | "expense";
}) {
  return (
    <div className="lux-card">
      <span className="lux-card__accent" style={{ background: accent }} />
      <div className="lux-card__label">{label}</div>
      <Money
        currency="CNY"
        cents={cents}
        tone={tone}
        className={cn(
          "mt-2.5 block font-display text-[27px] font-semibold tracking-tight",
          tone === "default" && "text-charcoal",
        )}
      />
      <div className="mt-1.5">{hint}</div>
    </div>
  );
}
