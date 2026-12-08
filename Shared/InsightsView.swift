import SwiftUI
import SwiftData
import Charts
import MoneyIQCore

struct InsightsView: View {
    let authManager: AuthManager
    let settings: AppSettingsStore
    let notifications: NotificationScheduler
    let lockManager: AppLockManager

    @Query(sort: \ExpenseTransaction.date) private var transactions: [ExpenseTransaction]
    @Query(sort: \Budget.createdAt, order: .reverse) private var budgets: [Budget]

    /// The month currently being viewed — defaults to the current month,
    /// but every section below re-derives from this instead of `.now`, so
    /// navigating to a past month re-slices the whole screen for it.
    @State private var selectedMonth: Date = Calendar.current.startOfMonth(for: .now)

    @State private var showingIncomeEditor = false
    @State private var showingAllCategories = false

    private var calendar: Calendar { .current }

    private var currencyCode: String {
        authManager.currentAccount?.preferredCurrencyCode ?? "USD"
    }

    private var isCurrentMonth: Bool {
        calendar.startOfMonth(for: selectedMonth) == calendar.startOfMonth(for: .now)
    }

    private var canGoToNextMonth: Bool { !isCurrentMonth }

    private var availableMonths: [Date] {
        let currentMonth = calendar.startOfMonth(for: .now)
        let recent = (0..<12).compactMap { calendar.date(byAdding: .month, value: -$0, to: currentMonth) }
        let recorded = transactions.map { calendar.startOfMonth(for: $0.date) }
            .filter { $0 <= currentMonth }
        return Set(recent + recorded + [selectedMonth]).sorted(by: >)
    }

    private var monthlyTotals: [InsightsEngine.MonthlyTotal] {
        InsightsEngine.monthlyTotals(transactions: transactions)
    }

    private var yearlyTotals: [InsightsEngine.YearlyTotal] {
        InsightsEngine.yearlyTotals(transactions: transactions)
    }

    private var yearChange: InsightsEngine.YearOverYearChange {
        InsightsEngine.yearOverYearChange(transactions: transactions, forYearContaining: selectedMonth)
    }

    private var categoryShares: [InsightsEngine.CategoryShare] {
        InsightsEngine.categoryShares(transactions: transactions, forMonthContaining: selectedMonth)
    }

    private var monthTotalSpend: Decimal {
        categoryShares.reduce(Decimal(0)) { $0 + $1.total }
    }

    private var monthChange: InsightsEngine.MonthOverMonthChange {
        InsightsEngine.monthOverMonthChange(transactions: transactions, forMonthContaining: selectedMonth)
    }

    private var topMerchants: [InsightsEngine.MerchantTotal] {
        InsightsEngine.topMerchants(transactions: transactions, forMonthContaining: selectedMonth)
    }

    /// Anomalies use ALL transactions for the per-category average (better
    /// statistics from more history), but only the ones that actually fall
    /// in the viewed month are shown.
    private var anomalies: [InsightsEngine.Anomaly] {
        let monthStart = calendar.startOfMonth(for: selectedMonth)
        guard let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart) else { return [] }
        return InsightsEngine.anomalies(in: transactions)
            .filter { $0.transaction.date >= monthStart && $0.transaction.date < monthEnd }
    }

    /// "Next expected" only makes sense looking forward, so this only shows
    /// while viewing the current month.
    private var subscriptions: [InsightsEngine.SubscriptionCandidate] {
        guard isCurrentMonth else { return [] }
        return InsightsEngine.recurringSubscriptions(in: transactions)
    }

    private var forecast: InsightsEngine.CashFlowForecast {
        InsightsEngine.cashFlowForecast(
            transactions: transactions,
            monthlyIncome: authManager.currentAccount?.monthlyIncome ?? 0
        )
    }

    private var insightFacts: [String] {
        var facts = [
            "Period: \(selectedMonth.formatted(.dateTime.month(.wide).year()))",
            "Currency: \(currencyCode)",
            "Total spent in period: \(monthTotalSpend.formatted(.currency(code: currencyCode)))",
            "Previous month total: \(monthChange.previousTotal.formatted(.currency(code: currencyCode)))",
            "Transactions in period: \(transactions.filter { calendar.isDate($0.date, equalTo: selectedMonth, toGranularity: .month) }.count)"
        ]
        if let change = monthChange.percentChange {
            facts.append("Change from previous month: \(change.formatted(.percent.precision(.fractionLength(1))))")
        }
        facts += categoryShares.prefix(6).map { "Category \($0.categoryName): \($0.total.formatted(.currency(code: currencyCode))), \($0.fraction.formatted(.percent.precision(.fractionLength(0)))) of spend" }
        if let previousMonth = calendar.date(byAdding: .month, value: -1, to: selectedMonth) {
            facts += InsightsEngine.categoryShares(transactions: transactions, forMonthContaining: previousMonth)
                .prefix(3)
                .map { "Previous month category \($0.categoryName): \($0.total.formatted(.currency(code: currencyCode)))" }
        }
        facts += topMerchants.prefix(4).map { "Merchant \($0.merchantName): \($0.total.formatted(.currency(code: currencyCode))) in \($0.occurrences) transactions" }
        facts += anomalies.prefix(3).map { "Unusual transaction \($0.transaction.merchantName ?? "Unknown merchant"): \($0.transaction.amount.formatted(.currency(code: currencyCode)))" }
        if isCurrentMonth {
            facts.append("Monthly income: \(forecast.monthlyIncome.formatted(.currency(code: currencyCode)))")
            facts.append("Upcoming recurring bills estimate: \(forecast.upcomingBillsTotal.formatted(.currency(code: currencyCode)))")
            if forecast.monthlyIncome > 0 {
                facts.append("Projected end-of-month balance: \(forecast.projectedEndOfMonthBalance.formatted(.currency(code: currencyCode)))")
            }
            if let budget = budgets.first {
                let progress = BudgetEngine.monthProgress(for: budget, transactions: transactions)
                facts.append("Monthly budget: \(budget.monthlyCapAmount.formatted(.currency(code: currencyCode))); remaining: \(progress.remaining.formatted(.currency(code: currencyCode)))")
            }
        }
        facts += subscriptions.prefix(3).map {
            "Recurring candidate \($0.merchantName): about \($0.averageAmount.formatted(.currency(code: currencyCode))) next expected \($0.expectedNextDate.formatted(date: .abbreviated, time: .omitted))"
        }
        let monthTransactions = transactions.filter { calendar.isDate($0.date, equalTo: selectedMonth, toGranularity: .month) }
        facts += monthTransactions.sorted { $0.amount > $1.amount }.prefix(5).map {
            "Purchase \($0.merchantName ?? $0.category?.name ?? "Uncategorized") on \($0.date.formatted(date: .abbreviated, time: .omitted)): \($0.amount.formatted(.currency(code: currencyCode)))"
        }
        return facts
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    DashboardHeading(title: "Insights")
                    monthNavigator
                    if transactions.isEmpty {
                        emptyState
                    } else {
                        spendTrendCard
                        if isCurrentMonth {
                            cashFlowCard
                        } else {
                            monthSummaryCard
                        }
                        categorySection
                        insightDetails
                    }
                }
                .dashboardInsets()
            }
            .background(AppTheme.pageGradient.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DashboardToolbar(authManager: authManager, settings: settings, notifications: notifications, lockManager: lockManager)
            }
            .sheet(isPresented: $showingIncomeEditor) {
                if let account = authManager.currentAccount {
                    MonthlyIncomeView(account: account)
                }
            }
        }
    }

    private var monthNavigator: some View {
        HStack(spacing: 8) {
            monthStep(-1, symbol: "chevron.left", label: "Previous month")
            Menu {
                Picker("Month", selection: $selectedMonth) {
                    ForEach(availableMonths, id: \.self) { month in
                        Text(month, format: .dateTime.month(.wide).year())
                            .tag(month)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(selectedMonth, format: .dateTime.month(.wide).year())
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 30)
            }
            .accessibilityLabel("Choose month")
            .accessibilityValue(selectedMonth.formatted(.dateTime.month(.wide).year()))
            .accessibilityIdentifier("insights.month")
            monthStep(1, symbol: "chevron.right", label: "Next month")
                .disabled(!canGoToNextMonth)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }

    private func monthStep(_ offset: Int, symbol: String, label: LocalizedStringKey) -> some View {
        Button {
            if let month = calendar.date(byAdding: .month, value: offset, to: selectedMonth) {
                selectedMonth = month
            }
        } label: {
            Image(systemName: symbol)
                .frame(minWidth: 24, minHeight: 30)
        }
        .accessibilityLabel(label)
    }

    private var emptyState: some View {
        DashboardEmptyState(title: "No spending recorded", message: "Log an expense from Home to see it here.")
    }

    private var cashFlowCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Cash flow forecast").dashboardSectionTitle()

            if authManager.currentAccount?.monthlyIncome == nil || authManager.currentAccount?.monthlyIncome == 0 {
                DashboardEmptyState(
                    title: "Monthly income needed",
                    message: "Set your income to see your projected balance."
                )
                if authManager.currentAccount != nil {
                    Button("Set monthly income") { showingIncomeEditor = true }
                        .buttonStyle(.glass)
                }
            } else {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Projected end-of-month balance")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(forecast.projectedEndOfMonthBalance, format: .currency(code: currencyCode))
                            .font(.title2.bold())
                            .foregroundStyle(forecast.projectedEndOfMonthBalance < 0 ? AppTheme.negativeText : AppTheme.ink)
                    }
                    Spacer()
                }
                Divider()
                HStack {
                    forecastStat("Spent so far", forecast.spentSoFarThisMonth)
                    Spacer()
                    forecastStat("Upcoming bills", forecast.upcomingBillsTotal)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func forecastStat(_ label: String, _ value: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value, format: .currency(code: currencyCode)).font(.subheadline.weight(.semibold))
        }
    }

    /// Shown instead of `cashFlowCard` for a past month, where a forward
    /// "projected balance" doesn't make sense — a simple recap instead.
    private var monthSummaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Month comparison").dashboardSectionTitle()
            HStack {
                if let percent = monthChange.percentChange {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("vs. previous month").font(.caption).foregroundStyle(.secondary)
                        Label(
                            percent.formatted(.percent.precision(.fractionLength(1))),
                            systemImage: percent >= 0 ? "arrow.up.right" : "arrow.down.right"
                        )
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    }
                } else {
                    Text("No spending in the previous month to compare.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var spendTrendCard: some View {
        SpendTrendCard(
            monthlyTotals: monthlyTotals,
            yearlyTotals: yearlyTotals,
            currencyCode: currencyCode,
            selectedMonth: selectedMonth,
            selectedMonthTotal: monthTotalSpend,
            selectedMonthPercentChange: monthChange.percentChange,
            selectedYearTotal: yearChange.currentTotal,
            selectedYearPercentChange: yearChange.percentChange,
            onSelectMonth: { date in
                withAnimation(.easeInOut(duration: 0.2)) {
                    selectedMonth = calendar.startOfMonth(for: date)
                }
            }
        )
    }

    private var insightDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            if !topMerchants.isEmpty {
                insightDisclosure("Top merchants") { topMerchantsSection }
                Divider()
            }
            if !anomalies.isEmpty {
                insightDisclosure("Unusual spending") { anomalySection }
                Divider()
            }
            if !subscriptions.isEmpty {
                insightDisclosure("Recurring subscriptions") { subscriptionSection }
                Divider()
            }
            LocalIntelligenceCard(
                title: "Ask about spending",
                subtitle: "A private explanation of the numbers on this page",
                facts: insightFacts,
                suggestions: ["What changed this month?", "Where can I look more closely?", "Summarize my spending"]
            )
        }
    }

    private func insightDisclosure<Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup {
            content().padding(.top, 10)
        } label: {
            Text(title)
                .font(.body.weight(.medium))
                .frame(minHeight: 44, alignment: .leading)
        }
        .padding(.vertical, 2)
    }

    private var categorySection: some View {
        let categories = categoryShares
        let displayed = showingAllCategories ? categories[...] : categories.prefix(4)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Spending by category").dashboardSectionTitle()
            if categories.isEmpty {
                Text("No expenses this month.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(displayed) { share in
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent {
                            Text(share.total, format: .currency(code: currencyCode))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        } label: {
                            Label(share.categoryName, systemImage: share.systemIconName)
                                .symbolRenderingMode(.monochrome)
                        }
                        .font(.subheadline)
                        ProgressView(value: min(max(share.fraction, 0), 1))
                            .tint(.primary)
                            .accessibilityLabel("Share of spending")
                    }
                }
                if categories.count > 4 {
                    Button(showingAllCategories ? "Show fewer categories" : "Show all categories") {
                        showingAllCategories.toggle()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
            }
        }
    }

    private var topMerchantsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(topMerchants) { merchant in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(merchant.merchantName).font(.subheadline.weight(.medium))
                        Text("\(merchant.occurrences) transaction\(merchant.occurrences == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(merchant.total, format: .currency(code: currencyCode))
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.vertical, 4)
                Divider()
            }
        }
    }

    private var anomalySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(anomalies.prefix(5), id: \.transaction.id) { anomaly in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(anomaly.transaction.merchantName ?? anomaly.transaction.category?.name ?? "Transaction")
                            .font(.subheadline.weight(.medium))
                        Text("\(anomaly.multiplier as NSDecimalNumber, formatter: multiplierFormatter)x your usual \(anomaly.transaction.category?.name ?? "category") spend")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(anomaly.transaction.amount, format: .currency(code: currencyCode))
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.vertical, 4)
                Divider()
            }
        }
    }

    private var subscriptionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(subscriptions) { sub in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sub.merchantName).font(.subheadline.weight(.medium))
                        Text("Next expected \(sub.expectedNextDate, format: .dateTime.month().day())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(sub.averageAmount, format: .currency(code: currencyCode))
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.vertical, 4)
                Divider()
            }
        }
    }
}

private let multiplierFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.maximumFractionDigits = 1
    return formatter
}()
