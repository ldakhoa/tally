import Foundation
import TallyCore

/// Export/import codec compatible with the Tally Web JSON backup format (`version: 1`).
public struct TallyBackupDocument: Codable, Hashable, Sendable {
    public struct BackupTransaction: Codable, Hashable, Sendable {
        public var id: String
        public var date: String
        public var name: String
        public var category: String
        public var type: String
        public var amount: Int64
        public var note: String?
        public var source: String?
        public var memberID: String?
        public var memberName: String?
        /// Native-app extensions (absent in Tally Web backups).
        public var minuteOfDay: Int?
        public var planID: String?
        public var planPaymentIndex: Int?
        public var originalAmount: Int64?
        public var originalCurrency: String?
        public var exchangeRate: Double?
    }

    /// Installment/loan plan (native-app extension; Tally Web backups have no `plans` key).
    public struct BackupPlan: Codable, Hashable, Sendable {
        public var id: String
        public var name: String
        public var kind: String
        public var total: Int64
        public var months: Int
        public var firstPaymentDate: String
        public var category: String
        public var currency: String?
        public var memberID: String?
        public var memberName: String?
        public var note: String?
        public var monthlyPayment: Int64?
        public var principal: Int64?
        public var sourceTransactionID: String?
        public var lender: String?
        public var linkURL: String?
        public var settledDate: String?
        /// Leading payments already paid outside the plan (`InstallmentPlanRecord.alreadyPaidPaymentCount`).
        public var alreadyPaidPayments: Int?
        /// Payments the user deleted, so a restore does not book them again.
        public var deletedPaymentIndexes: [Int]?
    }

    public struct BackupGoal: Codable, Hashable, Sendable {
        public var id: String
        public var name: String
        public var icon: String
        public var target: Int64
        public var saved: Int64
    }

    public var version: Int
    public var currency: String
    public var transactions: [BackupTransaction]
    public var budgets: [String: Int64]
    public var goals: [BackupGoal]
    public var plans: [BackupPlan]?

    public init(
        version: Int = 1,
        currency: String,
        transactions: [BackupTransaction],
        budgets: [String: Int64],
        goals: [BackupGoal],
        plans: [BackupPlan]? = nil
    ) {
        self.version = version
        self.currency = currency
        self.transactions = transactions
        self.budgets = budgets
        self.goals = goals
        self.plans = plans
    }
}

public enum WebBackupCodec {
    public enum BackupError: Error, LocalizedError {
        case invalidFormat
        case unsupportedCurrency

        public var errorDescription: String? {
            switch self {
            case .invalidFormat: return "This file is not a valid Tally backup."
            case .unsupportedCurrency: return "Unsupported currency in backup file."
            }
        }
    }

    public static func encode(
        currency: CurrencyCode,
        transactions: [TransactionRecord],
        budgets: [BudgetLimitRecord],
        goals: [SavingsGoalRecord],
        plans: [InstallmentPlanRecord] = []
    ) throws -> Data {
        let activeTx = transactions.filter { !$0.isDeleted }.map { tx in
            TallyBackupDocument.BackupTransaction(
                id: tx.id,
                date: tx.dayKey,
                name: tx.name,
                category: tx.category.rawValue,
                type: tx.type.rawValue,
                amount: tx.amountMinor,
                note: tx.note.isEmpty ? nil : tx.note,
                source: tx.source == .manual ? nil : tx.source.rawValue,
                memberID: tx.memberID,
                memberName: tx.memberName.isEmpty ? nil : tx.memberName,
                minuteOfDay: tx.minuteOfDay,
                planID: tx.planID,
                planPaymentIndex: tx.planPaymentIndex,
                originalAmount: tx.originalAmountMinor,
                originalCurrency: tx.originalCurrencyCode,
                exchangeRate: tx.exchangeRate
            )
        }
        var budgetMap: [String: Int64] = [:]
        for b in budgets where !b.isDeleted {
            budgetMap[b.id] = b.limitMinor
        }
        let activeGoals = goals.filter { !$0.isDeleted }.map { g in
            TallyBackupDocument.BackupGoal(
                id: g.id,
                name: g.name,
                icon: g.icon.rawValue,
                target: g.targetMinor,
                saved: g.savedMinor
            )
        }
        // Indexes are kept regardless of the current schedule length, so a deletion survives
        // shortening and later re-extending the term.
        var userDeletedPayments: [String: Set<Int>] = [:]
        for tx in transactions where tx.isUserDeletedPlanPayment {
            guard let planID = tx.planID, let index = tx.planPaymentIndex else { continue }
            userDeletedPayments[planID, default: []].insert(index)
        }
        let activePlans = plans.filter { !$0.isDeleted }.map { p in
            TallyBackupDocument.BackupPlan(
                id: p.id,
                name: p.name,
                kind: p.kind.rawValue,
                total: p.totalMinor,
                months: p.months,
                firstPaymentDate: p.firstPaymentDayKey,
                category: p.category.rawValue,
                currency: p.currency.rawValue,
                memberID: p.memberID,
                memberName: p.memberName.isEmpty ? nil : p.memberName,
                note: p.note.isEmpty ? nil : p.note,
                monthlyPayment: p.monthlyPaymentMinor,
                principal: p.principalMinor,
                sourceTransactionID: p.sourceTransactionID,
                lender: p.lender,
                linkURL: p.linkURL,
                settledDate: p.settledDayKey,
                alreadyPaidPayments: p.alreadyPaidPaymentCount,
                deletedPaymentIndexes: userDeletedPayments[p.id].map { $0.sorted() }
            )
        }
        let doc = TallyBackupDocument(
            version: 1,
            currency: currency.rawValue,
            transactions: activeTx,
            budgets: budgetMap,
            goals: activeGoals,
            plans: activePlans.isEmpty ? nil : activePlans
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(doc)
    }

    public static func decode(_ data: Data) throws -> (
        currency: CurrencyCode,
        transactions: [TransactionRecord],
        budgets: [BudgetLimitRecord],
        goals: [SavingsGoalRecord],
        plans: [InstallmentPlanRecord]
    ) {
        let doc: TallyBackupDocument
        do {
            doc = try JSONDecoder().decode(TallyBackupDocument.self, from: data)
        } catch {
            throw BackupError.invalidFormat
        }
        guard doc.version == 1 else { throw BackupError.invalidFormat }
        guard let currency = CurrencyCode(rawValue: doc.currency) else { throw BackupError.unsupportedCurrency }

        let now = Date()
        var transactions: [TransactionRecord] = doc.transactions.compactMap { item in
            guard let type = TransactionType(rawValue: item.type),
                  let category = CategoryID(rawValue: item.category),
                  DateKey.date(fromDayKey: item.date) != nil,
                  item.amount > 0
            else { return nil }
            let source = item.source.flatMap(TransactionSource.init(rawValue:)) ?? .imported
            let origCurrency = item.originalCurrency.flatMap(CurrencyCode.normalizeCode)
            let origAmount = (origCurrency != nil && (item.originalAmount ?? 0) > 0) ? item.originalAmount : nil
            let origRate = (origAmount != nil && (item.exchangeRate ?? 0) > 0 && item.exchangeRate?.isFinite == true) ? item.exchangeRate : nil
            return TransactionRecord(
                id: item.id,
                name: item.name,
                amountMinor: item.amount,
                type: type,
                category: category,
                dayKey: item.date,
                minuteOfDay: item.minuteOfDay.flatMap { (0..<1440).contains($0) ? $0 : nil },
                createdAt: DateKey.date(fromDayKey: item.date) ?? now,
                note: item.note ?? "",
                source: source,
                memberID: item.memberID ?? HouseholdMember.defaultMeID,
                memberName: item.memberName ?? "",
                needsReview: false,
                updatedAt: now,
                planID: item.planID,
                planPaymentIndex: item.planPaymentIndex,
                originalAmountMinor: origAmount,
                originalCurrencyCode: origAmount != nil ? origCurrency : nil,
                exchangeRate: origRate
            )
        }

        let budgets: [BudgetLimitRecord] = doc.budgets.compactMap { key, limit in
            let parts = key.split(separator: "/")
            guard parts.count == 2,
                  let category = CategoryID(rawValue: String(parts[1])),
                  limit > 0
            else { return nil }
            return BudgetLimitRecord(monthKey: String(parts[0]), category: category, limitMinor: limit, updatedAt: now)
        }

        let goals: [SavingsGoalRecord] = doc.goals.compactMap { item in
            guard item.target > 0, item.saved >= 0 else { return nil }
            let icon = GoalIcon(rawValue: item.icon) ?? .target
            return SavingsGoalRecord(
                id: item.id,
                name: item.name,
                icon: icon,
                targetMinor: item.target,
                savedMinor: item.saved,
                updatedAt: now
            )
        }

        var plans: [InstallmentPlanRecord] = []
        let liveIDs = Set(transactions.map(\.id))
        for item in doc.plans ?? [] {
            // Cheap bounds first so absurd values never reach schedule building.
            guard let kind = InstallmentKind(rawValue: item.kind),
                  let category = CategoryID(rawValue: item.category),
                  DateKey.date(fromDayKey: item.firstPaymentDate) != nil,
                  (1...InstallmentPlanRecord.maxMonths).contains(item.months),
                  item.total > 0
            else { continue }
            let plan = InstallmentPlanRecord(
                id: item.id,
                name: item.name,
                kind: kind,
                totalMinor: item.total,
                months: item.months,
                firstPaymentDayKey: item.firstPaymentDate,
                category: category,
                memberID: item.memberID ?? HouseholdMember.defaultMeID,
                memberName: item.memberName ?? "",
                note: item.note ?? "",
                currency: item.currency.flatMap(CurrencyCode.init(rawValue:)) ?? currency,
                monthlyPaymentMinor: item.monthlyPayment,
                principalMinor: item.principal,
                sourceTransactionID: item.sourceTransactionID,
                lender: item.lender,
                linkURL: item.linkURL,
                settledDayKey: item.settledDate.flatMap { DateKey.date(fromDayKey: $0) != nil ? $0 : nil },
                alreadyPaidPaymentCount: item.alreadyPaidPayments.map { min(max(0, $0), item.months) },
                createdAt: now,
                updatedAt: now
            )
            guard plan.hasValidTerms else { continue }
            plans.append(plan)
            // Restore user-deleted payments as tombstones so they are not booked again, including
            // indexes beyond the current (shortened) term.
            let scheduleByIndex = Dictionary(plan.fullSchedule.map { ($0.index, $0) }, uniquingKeysWith: { first, _ in first })
            for index in Set(item.deletedPaymentIndexes ?? []).sorted() {
                guard let dayKey = plan.paymentDayKey(index: index) else { continue }
                let payment = scheduleByIndex[index]
                    ?? InstallmentPayment(planID: plan.id, index: index, dayKey: dayKey, amountMinor: 0)
                guard !liveIDs.contains(payment.transactionID) else { continue }
                var tomb = plan.paymentTransaction(for: payment)
                tomb.isDeleted = true
                transactions.append(tomb.recordingUserWrite(at: now))
            }
        }
        // Live plan payments: booked by their plan's schedule when they match it, otherwise
        // explicit user writes (see `PlanPaymentLedger.importedPayment`).
        let plansByID = Dictionary(plans.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        transactions = transactions.map { tx in
            guard tx.isPlanPayment, tx.paymentState == nil, let planID = tx.planID else { return tx }
            return PlanPaymentLedger.importedPayment(tx, plan: plansByID[planID])
        }

        return (currency, transactions, budgets, goals, plans)
    }
}

public enum SampleBudgetData {
    public static func make(
        monthKey: String = DateKey.monthKey(from: Date()),
        currency: CurrencyCode = .sgd,
        language: AppLanguage = .english,
        myName: String = "Khoa",
        partnerName: String = "Wife"
    ) -> (transactions: [TransactionRecord], budgets: [BudgetLimitRecord], goals: [SavingsGoalRecord]) {
        func amt(_ sgd: Double) -> Int64 {
            let value: Double
            if currency == .vnd {
                value = (sgd * 18_500.0).rounded()
            } else if currency == .sgd {
                value = sgd
            } else {
                value = ExchangeRateTable.fallback.convert(sgd, from: "SGD", to: currency)?.convertedMajor ?? sgd
            }
            return currency.toStorageMinor(max(1, value))
        }
        let resolvedLang = language.resolved
        let me = HouseholdMember.defaultMeID
        let partner = HouseholdMember.defaultPartnerID
        let todayDay = min(28, DateKey.dayOfMonth(fromDayKey: DateKey.dayKey(from: Date())))

        let rows: [(Int, String, String, String, CategoryID, TransactionType, Double, String, String, TransactionSource)] = [
            (todayDay, "Ya Kun Kaya Toast", "Ya Kun Kaya Toast", "亚坤咖椰吐司", .food, .expense, 7.80, me, myName, .applePay),
            (max(1, todayDay - 1), "Đi siêu thị FairPrice", "FairPrice groceries", "FairPrice 超市购物", .food, .expense, 94.50, partner, partnerName, .bankEmail),
            (max(1, todayDay - 2), "SimplyGo MRT & Bus", "SimplyGo MRT & Bus", "地铁公交 SimplyGo", .transport, .expense, 28.40, me, myName, .applePay),
            (max(1, todayDay - 3), "SP Group Điện & Nước", "SP Group utilities", "SP Group 水电费", .bills, .expense, 168.00, partner, partnerName, .bankEmail),
            (max(1, todayDay - 4), "Ăn tối cùng bạn bè", "Dinner with friends", "和朋友聚餐", .food, .expense, 86.20, me, myName, .applePay),
            (max(1, todayDay - 5), "Đồ gia dụng Shopee SG", "Shopee household items", "Shopee 日用品", .shopping, .expense, 112.00, partner, partnerName, .bankNotification),
            (3, "Tiền thuê nhà", "Monthly rent", "每月房租", .housing, .expense, 2_800.00, me, myName, .bankEmail),
            (2, "Lương tháng", "Monthly salary", "月薪", .salary, .income, 6_500.00, me, myName, .bankEmail),
            (2, "Lương tháng (Vợ)", "Salary (Partner)", "月薪（伴侣）", .salary, .income, 4_200.00, partner, partnerName, .manual),
        ]

        let transactions = rows.enumerated().map { idx, r in
            let day = String(format: "%@-%02d", monthKey, min(DateKey.daysInMonth(monthKey), r.0))
            let title: String
            switch resolvedLang {
            case .vietnamese: title = r.1
            case .english: title = r.2
            case .chinese: title = r.3
            }
            return TransactionRecord(
                id: "sample-tx-\(idx)",
                name: title,
                amountMinor: amt(r.6),
                type: r.5,
                category: r.4,
                dayKey: day,
                createdAt: DateKey.date(fromDayKey: day) ?? Date(),
                source: r.9,
                memberID: r.7,
                memberName: r.8,
                needsReview: idx == 0
            )
        }

        let budgets: [BudgetLimitRecord] = [
            BudgetLimitRecord(monthKey: monthKey, category: .housing, limitMinor: amt(2_800)),
            BudgetLimitRecord(monthKey: monthKey, category: .food, limitMinor: amt(1_200)),
            BudgetLimitRecord(monthKey: monthKey, category: .transport, limitMinor: amt(300)),
            BudgetLimitRecord(monthKey: monthKey, category: .shopping, limitMinor: amt(500)),
            BudgetLimitRecord(monthKey: monthKey, category: .bills, limitMinor: amt(300)),
        ]

        let goals: [SavingsGoalRecord] = [
            SavingsGoalRecord(id: "sample-goal-1", name: L10n.text(language, en: "Emergency fund", vi: "Quỹ dự phòng", zh: "应急基金"), icon: .shield, targetMinor: amt(20_000), savedMinor: amt(13_500)),
            SavingsGoalRecord(id: "sample-goal-2", name: L10n.text(language, en: "Japan trip", vi: "Du lịch Nhật Bản", zh: "日本旅行"), icon: .plane, targetMinor: amt(5_000), savedMinor: amt(2_100)),
            SavingsGoalRecord(id: "sample-goal-3", name: L10n.text(language, en: "Family fund", vi: "Quỹ gia đình", zh: "家庭基金"), icon: .heart, targetMinor: amt(10_000), savedMinor: amt(4_500)),
        ]

        return (transactions, budgets, goals)
    }
}
