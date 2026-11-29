import Foundation

extension TransactionRecord {
    /// Remove forwarded alert text, including copies inside installment payment revisions.
    public var withoutSourceText: TransactionRecord {
        var record = self
        record.rawSourceText = nil
        record.paymentState?.user?.content.rawSourceText = nil
        record.paymentState?.schedule?.content.rawSourceText = nil
        return record
    }

    public var privacyFiltered: TransactionRecord {
        var record = withoutSourceText
        guard isDeleted, !isConvertedPlanSource else { return record }
        record.name = ""
        record.note = ""
        record.amountMinor = 0
        record.memberName = ""
        record.minuteOfDay = nil
        record.originalAmountMinor = nil
        record.originalCurrencyCode = nil
        record.exchangeRate = nil
        record.paymentState?.user?.content.eraseFinancialDetails()
        record.paymentState?.schedule?.content.eraseFinancialDetails()
        return record
    }
}

extension PlanPaymentContent {
    fileprivate mutating func eraseFinancialDetails() {
        name = ""
        amountMinor = 0
        note = ""
        memberName = ""
        minuteOfDay = nil
    }
}

extension BudgetLimitRecord {
    public var privacyFiltered: BudgetLimitRecord {
        var record = self
        if isDeleted { record.limitMinor = 0 }
        return record
    }
}

extension SavingsGoalRecord {
    public var privacyFiltered: SavingsGoalRecord {
        var record = self
        if isDeleted {
            record.name = ""
            record.targetMinor = 0
            record.savedMinor = 0
        }
        return record
    }
}

extension InstallmentPlanRecord {
    public var privacyFiltered: InstallmentPlanRecord {
        var record = self
        guard isDeleted, deletionRemovesPayments == true else { return record }
        record.name = ""
        record.totalMinor = 0
        record.memberName = ""
        record.note = ""
        record.monthlyPaymentMinor = nil
        record.principalMinor = nil
        record.lender = nil
        record.linkURL = nil
        return record
    }
}
