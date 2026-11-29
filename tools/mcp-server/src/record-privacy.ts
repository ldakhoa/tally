import type { BudgetLimitRecord, InstallmentPlanRecord, PlanPaymentContent, SavingsGoalRecord, TransactionRecord } from "./types.ts";

function paymentContent(content: PlanPaymentContent, deleted: boolean): PlanPaymentContent {
  const cleaned = { ...content, rawSourceText: null };
  return deleted ? { ...cleaned, name: "", note: "", amountMinor: 0, memberName: "", minuteOfDay: null } : cleaned;
}

export function privateTransaction(tx: TransactionRecord): TransactionRecord {
  // The original expense for a converted plan keeps its match fields for duplicate detection.
  const converted = tx.planID && tx.planPaymentIndex == null && !tx.id.startsWith(`${tx.planID}#`);
  const deleted = tx.isDeleted && !converted;
  const user = tx.paymentState?.user;
  const schedule = tx.paymentState?.schedule;
  const cleaned = {
    ...tx,
    rawSourceText: null,
    ...(tx.paymentState ? { paymentState: {
      user: user ? { ...user, content: paymentContent(user.content, deleted) } : null,
      schedule: schedule ? { ...schedule, content: paymentContent(schedule.content, deleted) } : null,
    } } : {}),
  };
  return deleted ? {
    ...cleaned, name: "", note: "", amountMinor: 0, memberName: "", minuteOfDay: null,
    originalAmountMinor: null, originalCurrencyCode: null, exchangeRate: null,
  } : cleaned;
}

export function privateBudget(budget: BudgetLimitRecord): BudgetLimitRecord {
  return budget.isDeleted ? { ...budget, limitMinor: 0 } : budget;
}

export function privateGoal(goal: SavingsGoalRecord): SavingsGoalRecord {
  return goal.isDeleted ? { ...goal, name: "", targetMinor: 0, savedMinor: 0 } : goal;
}

export function privatePlan(plan: InstallmentPlanRecord): InstallmentPlanRecord {
  return plan.isDeleted && plan.deletionRemovesPayments === true ? {
    ...plan, name: "", note: "", totalMinor: 0, memberName: "", monthlyPaymentMinor: null,
    principalMinor: null, lender: null, linkURL: null,
  } : plan;
}
