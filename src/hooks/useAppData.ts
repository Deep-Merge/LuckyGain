import {
  useCallback,
  useEffect,
  useMemo,
  useState,
  useSyncExternalStore,
} from "react";
import { addMonths, startOfMonth } from "date-fns";
import { getDbVersion, initDatabase, subscribeDb } from "@/lib/db/client";
import {
  cashflowSeries,
  countReviewIssues,
  createTransaction,
  dailySparkline,
  getDashboardSummary,
  getUserName,
  listAccounts,
  listCategories,
  listPeople,
  listTransactions,
  listTransactionsForMonth,
  softDeleteTransaction,
  spendingByPerson,
  topExpenseCategories,
  type NewTransactionInput,
} from "@/lib/db/queries";
import {
  getBudgetForMonth,
  getFreelanceBoard,
  getInsights,
  getProjectList,
  getSettingsSnapshot,
  listAttachments,
  setUsdCnyRate,
} from "@/lib/db/domain";
import {
  addFreelanceProject,
  addMilestone,
  setMilestoneReleased,
  deleteMilestone,
  deleteProject,
  reorderProjectMilestones,
  updateFreelanceProject,
  updateMilestone,
  upsertFreelanceHandIncome,
} from "@/lib/db/freelance";
import {
  addChuckChannelEntry,
  updateChuckChannelEntry,
  deleteChuckChannelEntry,
} from "@/lib/db/chuckChannel";
import {
  addPurseCash,
  addGood,
  deleteGood,
  deletePurseCashEntry,
  getPurseBoard,
  returnGood,
  setGoodArrived,
  setGoodEnabled,
  updateGood,
  updateGoodReturnFee,
  updatePurseCashEntry,
  upsertJackieMonthIncome,
  upsertChuckMonthIncome,
  type GoodsCategory,
  type GoodsForWhom,
} from "@/lib/db/purse";

/** Shared empty list so "no data yet" keeps a stable identity. */
const EMPTY: never[] = [];

function useDbVersion(): number {
  return useSyncExternalStore(subscribeDb, getDbVersion, () => 0);
}

export function useAppData() {
  const [ready, setReady] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [monthAnchor, setMonthAnchor] = useState(() =>
    startOfMonth(new Date()),
  );
  const version = useDbVersion();

  useEffect(() => {
    let cancelled = false;
    initDatabase()
      .then(() => {
        if (!cancelled) setReady(true);
      })
      .catch((err: unknown) => {
        if (!cancelled) {
          setError(
            err instanceof Error ? err.message : "Failed to open database",
          );
        }
      });
    return () => {
      cancelled = true;
    };
  }, []);

  // Every query runs once per database change (or month change) — not on
  // every render. Route changes re-render App, and re-querying here used to
  // block the main thread right as each page started animating in. Stable
  // object identities also let the pages' own useMemo caches survive.
  const snapshot = useMemo(() => {
    if (!ready) return null;
    void version;
    return {
      summary: getDashboardSummary(monthAnchor),
      accounts: listAccounts(),
      people: listPeople(),
      transactions: listTransactions(80),
      monthTransactions: listTransactionsForMonth(monthAnchor),
      expenseCategories: listCategories("expense"),
      incomeCategories: listCategories("income"),
      personSpend: spendingByPerson(monthAnchor),
      cashflow: cashflowSeries(monthAnchor),
      reviewCount: countReviewIssues(),
      userName: getUserName(),
      incomeSpark: dailySparkline(monthAnchor, ["income"]),
      expenseSpark: dailySparkline(monthAnchor, ["expense", "fee"]),
      topCategories: topExpenseCategories(monthAnchor),
      budget: getBudgetForMonth(monthAnchor),
      freelance: getFreelanceBoard(),
      projects: getProjectList(),
      insights: getInsights(monthAnchor),
      purse: getPurseBoard(),
      attachments: listAttachments(),
      settings: getSettingsSnapshot(),
    };
  }, [ready, version, monthAnchor]);

  const summary = snapshot?.summary ?? null;
  const accounts = snapshot?.accounts ?? EMPTY;
  const people = snapshot?.people ?? EMPTY;
  const transactions = snapshot?.transactions ?? EMPTY;
  const monthTransactions = snapshot?.monthTransactions ?? EMPTY;
  const expenseCategories = snapshot?.expenseCategories ?? EMPTY;
  const incomeCategories = snapshot?.incomeCategories ?? EMPTY;
  const personSpend = snapshot?.personSpend ?? EMPTY;
  const cashflow = snapshot?.cashflow ?? EMPTY;
  const reviewCount = snapshot?.reviewCount ?? 0;
  const userName = snapshot?.userName ?? "Peter";
  const incomeSpark = snapshot?.incomeSpark ?? EMPTY;
  const expenseSpark = snapshot?.expenseSpark ?? EMPTY;
  const topCategories = snapshot?.topCategories ?? EMPTY;
  const budget = snapshot?.budget ?? null;
  const freelance = snapshot?.freelance ?? null;
  const projects = snapshot?.projects ?? EMPTY;
  const insights = snapshot?.insights ?? null;
  const purse = snapshot?.purse ?? null;
  const attachments = snapshot?.attachments ?? EMPTY;
  const settings = snapshot?.settings ?? null;

  const addTransaction = useCallback((input: NewTransactionInput) => {
    createTransaction(input);
  }, []);

  const removeTransaction = useCallback((id: string) => {
    softDeleteTransaction(id);
  }, []);

  const shiftMonth = useCallback((delta: number) => {
    setMonthAnchor((current) => startOfMonth(addMonths(current, delta)));
  }, []);

  const handleAddProject = useCallback(
    (input: {
      month?: string;
      clientName: string;
      projectName: string;
      description?: string;
      startDate?: string | null;
      finishDate?: string | null;
      projectType: "Kareem" | "Greg" | "Binance";
    }) => {
      addFreelanceProject(input);
    },
    [],
  );

  const handleAddMilestone = useCallback(
    (input: {
      projectId: string;
      month: string;
      title?: string;
      amountYuan: number;
      transferFeePercent: number;
      accountFeePercent: number;
      feeCompound?: boolean;
    }) => {
      addMilestone(input);
    },
    [],
  );

  const handleToggleReleased = useCallback(
    (id: string, released: boolean, releasedAt?: string | null) => {
      return setMilestoneReleased(id, released, releasedAt);
    },
    [],
  );

  const handleDeleteProject = useCallback((projectId: string) => {
    deleteProject(projectId);
  }, []);

  const handleDeleteMilestone = useCallback((id: string) => {
    deleteMilestone(id);
  }, []);

  const handleReorderMilestones = useCallback(
    (projectId: string, orderedIds: string[]) => {
      reorderProjectMilestones(projectId, orderedIds);
    },
    [],
  );

  const handleUpdateProject = useCallback(
    (input: {
      projectId: string;
      clientName: string;
      projectName: string;
      description?: string;
      startDate?: string | null;
      finishDate?: string | null;
      projectType?: "Kareem" | "Greg" | "Binance";
    }) => {
      updateFreelanceProject(input);
    },
    [],
  );

  const handleUpdateMilestone = useCallback(
    (input: {
      id: string;
      title?: string;
      amountYuan: number;
      transferFeePercent: number;
      accountFeePercent: number;
      feeCompound?: boolean;
      workMonth?: string;
      releasedAt?: string | null;
    }) => {
      updateMilestone(input);
    },
    [],
  );

  const handleUpsertFreelanceHand = useCallback(
    (input: {
      month: string;
      usdAmount: number;
      yuanAmount: number;
      keepAmount?: number;
      notes?: string;
    }) => {
      upsertFreelanceHandIncome(input);
    },
    [],
  );

  const handleUpsertJackieIncome = useCallback(
    (input: { month: string; amountYuan: number }) => {
      upsertJackieMonthIncome(input);
    },
    [],
  );

  const handleUpsertChuckIncome = useCallback(
    (input: { month: string; amountYuan: number }) => {
      upsertChuckMonthIncome(input);
    },
    [],
  );

  const handleAddChuckChannel = useCallback(
    (input: {
      occurredOn: string;
      givenUsd: number;
      realIncomeUsd: number;
      note?: string;
    }) => {
      addChuckChannelEntry(input);
    },
    [],
  );

  const handleUpdateChuckChannel = useCallback(
    (input: {
      id: string;
      occurredOn: string;
      givenUsd: number;
      realIncomeUsd: number;
      note?: string | null;
    }) => {
      updateChuckChannelEntry(input);
    },
    [],
  );

  const handleDeleteChuckChannel = useCallback((id: string) => {
    deleteChuckChannelEntry(id);
  }, []);

  const handleSetUsdCnyRate = useCallback((rate: number) => {
    setUsdCnyRate(rate);
  }, []);

  const handleAddPurseCash = useCallback(
    (input: {
      kind: "deposit" | "withdraw";
      amountYuan: number;
      occurredOn?: string;
      note?: string;
    }) => {
      addPurseCash(input);
    },
    [],
  );

  const handleUpdatePurseCash = useCallback(
    (input: {
      id: string;
      amountYuan: number;
      occurredOn: string;
      note?: string | null;
    }) => {
      updatePurseCashEntry(input);
    },
    [],
  );

  const handleDeletePurseCash = useCallback((id: string) => {
    deletePurseCashEntry(id);
  }, []);

  const handleAddGood = useCallback(
    (input: {
      title: string;
      priceYuan: number;
      purchasedOn?: string;
      forWhom: GoodsForWhom;
      category: GoodsCategory;
      url?: string | null;
      notes?: string | null;
      imageDataUrl?: string | null;
      enabled?: boolean;
      arrived?: boolean;
      comment?: string | null;
      calledPriceYuan?: number | null;
    }) => {
      addGood(input);
    },
    [],
  );

  const handleUpdateGood = useCallback(
    (input: {
      id: string;
      title: string;
      priceYuan: number;
      purchasedOn: string;
      forWhom: GoodsForWhom;
      category: GoodsCategory;
      url?: string | null;
      notes?: string | null;
      imageDataUrl?: string | null;
      enabled?: boolean;
      arrived?: boolean;
      comment?: string | null;
      calledPriceYuan?: number | null;
    }) => {
      updateGood(input);
    },
    [],
  );

  const handleDeleteGood = useCallback((id: string) => {
    deleteGood(id);
  }, []);

  const handleReturnGood = useCallback(
    (input: { id: string; feeYuan: number; returnedOn?: string }) => {
      returnGood(input);
    },
    [],
  );

  const handleUpdateReturnFee = useCallback(
    (input: { id: string; feeYuan: number; returnedOn?: string }) => {
      updateGoodReturnFee(input);
    },
    [],
  );

  const handleSetGoodEnabled = useCallback((id: string, enabled: boolean) => {
    setGoodEnabled(id, enabled);
  }, []);

  const handleSetGoodArrived = useCallback((id: string, arrived: boolean) => {
    setGoodArrived(id, arrived);
  }, []);

  return {
    ready,
    error,
    monthAnchor,
    shiftMonth,
    summary,
    accounts,
    people,
    transactions,
    monthTransactions,
    expenseCategories,
    incomeCategories,
    personSpend,
    cashflow,
    reviewCount,
    userName,
    incomeSpark,
    expenseSpark,
    topCategories,
    budget,
    freelance,
    projects,
    insights,
    purse,
    attachments,
    settings,
    addTransaction,
    removeTransaction,
    handleAddProject,
    handleAddMilestone,
    handleToggleReleased,
    handleDeleteProject,
    handleDeleteMilestone,
    handleReorderMilestones,
    handleUpdateProject,
    handleUpdateMilestone,
    handleUpsertFreelanceHand,
    handleUpsertJackieIncome,
    handleUpsertChuckIncome,
    handleAddChuckChannel,
    handleUpdateChuckChannel,
    handleDeleteChuckChannel,
    handleSetUsdCnyRate,
    handleAddPurseCash,
    handleUpdatePurseCash,
    handleDeletePurseCash,
    handleAddGood,
    handleUpdateGood,
    handleDeleteGood,
    handleReturnGood,
    handleUpdateReturnFee,
    handleSetGoodEnabled,
    handleSetGoodArrived,
  };
}
