import SwiftUI
import SwiftData
import MoneyIQCore

struct HomeView: View {
    let authManager: AuthManager
    let settings: AppSettingsStore
    let notifications: NotificationScheduler
    let lockManager: AppLockManager
    @Binding var expenseActionRequest: WidgetRoute?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \ExpenseTransaction.date, order: .reverse) private var transactions: [ExpenseTransaction]
    @Query private var categories: [ExpenseCategory]
    @Query(sort: \Budget.createdAt, order: .reverse) private var budgets: [Budget]
    @Query(sort: \SavingsGoal.targetDate) private var goals: [SavingsGoal]

    @State private var showingBudgetEditor = false
    @State private var showingAddTransaction = false
    @State private var showingScreenshotImport = false
    @State private var autoPresentScreenshotPicker = false
    @State private var clipboardImportText: String?
    @State private var isReadingClipboard = false
    @State private var clipboardProblem: ClipboardProblem?
    @State private var editingTransaction: ExpenseTransaction?
    @State private var deletingTransaction: ExpenseTransaction?
    @State private var searchText = ""
    @State private var isSearchExpanded = false
    @FocusState private var isSearchFocused: Bool
    @State private var sortOption: TransactionSortOption = .dateDescending
    @State private var categoryFilter: ExpenseCategory?
    @State private var billsOnly = false
    @State private var liveActivityManager = BudgetLiveActivityManager()

    private enum TransactionSortOption: String, CaseIterable, Identifiable {
        case dateDescending = "Newest first"
        case dateAscending = "Oldest first"
        case amountDescending = "Amount: high to low"
        case amountAscending = "Amount: low to high"

        var id: String { rawValue }
    }

    /// Home is a "this month" view — earlier months live in Insights. The
    /// full `@Query` is still kept for the budget rollover/Live Activity
    /// math, which needs last month too.
    private var currentMonthTransactions: [ExpenseTransaction] {
        let calendar = Calendar.current
        let monthStart = calendar.startOfMonth(for: .now)
        guard let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart) else { return [] }
        return transactions.filter { $0.date >= monthStart && $0.date < monthEnd }
    }

    /// `currentMonthTransactions` filtered by search text/category/
    /// bills-only, then sorted per `sortOption` — the `@Query`'s
    /// own sort (newest first) is just the default before any of this is
    /// applied.
    private var displayedTransactions: [ExpenseTransaction] {
        var result = currentMonthTransactions

        if let categoryFilter {
            result = result.filter { $0.category?.id == categoryFilter.id }
        }
        if billsOnly {
            result = result.filter { $0.isBillLike }
        }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            result = result.filter { transaction in
                transaction.merchantName?.localizedCaseInsensitiveContains(query) == true
                    || transaction.category?.name.localizedCaseInsensitiveContains(query) == true
                    || transaction.note?.localizedCaseInsensitiveContains(query) == true
            }
        }

        switch sortOption {
        case .dateDescending: result.sort { $0.date > $1.date }
        case .dateAscending: result.sort { $0.date < $1.date }
        case .amountDescending: result.sort { $0.amount > $1.amount }
        case .amountAscending: result.sort { $0.amount < $1.amount }
        }
        return result
    }

    private var isFiltering: Bool {
        categoryFilter != nil || billsOnly
    }

    private var currencyCode: String { account?.preferredCurrencyCode ?? "USD" }
    private var stackExpenseActions: Bool { dynamicTypeSize >= .xxLarge }

    private var homeSnapshot: WidgetSnapshot {
        WidgetSnapshotBuilder.make(
            currencyCode: currencyCode,
            budget: budgets.first,
            transactions: transactions
        )
    }

    /// Extracted so the category filter Menu's button labels aren't
    /// each an inline if/else — that was pushing the surrounding Menu
    /// expression past the type-checker's time budget.
    @ViewBuilder
    private func categoryMenuLabel(name: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(name, systemImage: "checkmark")
        } else {
            Text(name)
        }
    }

    var body: some View {
        NavigationStack {
            overview
            .navigationTitle("MoneyIQ")
            .navigationBarTitleDisplayMode(.inline)
            .alert(
                "Delete Transaction?",
                isPresented: Binding(
                    get: { deletingTransaction != nil },
                    set: { if !$0 { deletingTransaction = nil } }
                ),
                presenting: deletingTransaction
            ) { transaction in
                Button("Delete", role: .destructive) { deleteTransaction(transaction) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This can't be undone.")
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ProfileMenuButton(authManager: authManager, settings: settings, notifications: notifications, lockManager: lockManager)
                }
            }
            .sheet(item: $editingTransaction) { transaction in
                ExpenseEditorView(transaction: transaction, categories: categories, currencyCode: currencyCode)
            }
            .sheet(isPresented: $showingAddTransaction) {
                ExpenseEditorView(categories: categories, currencyCode: currencyCode)
            }
            .sheet(isPresented: $showingBudgetEditor) {
                BudgetEditView(budget: budgets.first, currencyCode: currencyCode)
            }
            .onAppear { handleRequestedExpenseAction() }
            .onChange(of: expenseActionRequest) { _, _ in handleRequestedExpenseAction() }
            .sheet(isPresented: $showingScreenshotImport) {
                ScreenshotImportView(categories: categories, autoPresentPicker: autoPresentScreenshotPicker)
            }
            .sheet(isPresented: Binding(
                get: { clipboardImportText != nil },
                set: { if !$0 { clipboardImportText = nil } }
            )) {
                if let clipboardImportText {
                    SharedReceiptImportView(sharedText: clipboardImportText)
                }
            }
            .alert(
                clipboardProblem?.title ?? "",
                isPresented: Binding(
                    get: { clipboardProblem != nil },
                    set: { if !$0 { clipboardProblem = nil } }
                ),
                presenting: clipboardProblem
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { problem in
                Text(problem.message)
            }
            .overlay {
                if isReadingClipboard {
                    ProgressView("Reading clipboard…")
                        .padding(AppTheme.Spacing.large)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: AppTheme.rowCornerRadius, style: .continuous))
                }
            }
            // Keeps the Lock Screen / Dynamic Island Live Activity in sync
            // with real budget data whenever it changes — opt-in via
            // Settings, since showing anything outside the app shouldn't be
            // the default just because a budget exists.
            .task(id: liveActivityState) {
                guard settings.isBudgetLiveActivityEnabled, let state = liveActivityState else {
                    if liveActivityManager.isActive {
                        await liveActivityManager.end()
                    }
                    return
                }
                if liveActivityManager.isActive {
                    await liveActivityManager.update(state: state)
                } else {
                    liveActivityManager.start(state: state)
                }
            }
        }
    }

    private var overview: some View {
        List {
            BudgetCardView(budget: budgets.first, transactions: transactions, currencyCode: currencyCode) {
                showingBudgetEditor = true
            }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))

            quickActions
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 8, trailing: 20))

            atAGlance
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))

            recentTransactions
        }
        .listStyle(.plain)
        .listSectionSpacing(.compact)
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: 740)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemBackground))
    }

    private var quickActions: some View {
        let layout = stackExpenseActions
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))

        return layout {
            if !budgets.isEmpty {
                Button {
                    showingBudgetEditor = true
                } label: {
                    actionLabel("Edit Budget", symbol: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
                .tint(HomePalette.accent)
            }

            Menu {
                Button {
                    showingAddTransaction = true
                } label: {
                    Label("Enter Manually", systemImage: "square.and.pencil")
                }
                .accessibilityIdentifier("home.logExpense")

                Button {
                    pasteFromClipboard()
                } label: {
                    Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                }
                .disabled(isReadingClipboard)
                .accessibilityIdentifier("home.pasteExpense")

                Button {
                    autoPresentScreenshotPicker = true
                    showingScreenshotImport = true
                } label: {
                    Label("From Screenshot", systemImage: "text.viewfinder")
                }
                .accessibilityIdentifier("home.screenshotExpense")
            } label: {
                actionLabel("Add Expense", symbol: "plus")
                    .foregroundStyle(.white)
            }
            .buttonStyle(.borderedProminent)
            .tint(HomePalette.actionFill)
            .accessibilityIdentifier("home.addExpense")
        }
    }

    private func actionLabel(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 40)
    }

    private var atAGlance: some View {
        let snapshot = homeSnapshot
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 20))

        return layout {
            homeMetric("Spent today") {
                Text(snapshot.todaySpent, format: .currency(code: currencyCode))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            homeMetric("Top category") {
                Text(snapshot.topCategoryName ?? "None yet")
            } detail: {
                if snapshot.topCategoryName != nil {
                    Text(snapshot.topCategoryAmount, format: .currency(code: currencyCode))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func homeMetric<Value: View, Detail: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder value: () -> Value,
        @ViewBuilder detail: () -> Detail = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            value()
                .font(.title3.weight(.semibold))
            detail()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var recentTransactions: some View {
        let rows = displayedTransactions

        return Section {
            if isSearchExpanded {
                searchField
                    .listRowSeparator(.hidden)
            }

            if currentMonthTransactions.isEmpty {
                Text("No transactions this month.")
                    .foregroundStyle(.secondary)
            } else if rows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No matching transactions.")
                        .foregroundStyle(.secondary)
                    Button("Clear search and filters") {
                        searchText = ""
                        categoryFilter = nil
                        billsOnly = false
                    }
                    .buttonStyle(.bordered)
                    .tint(HomePalette.accent)
                }
                .padding(.vertical, 6)
            } else {
                ForEach(rows) { transaction in
                    TransactionRow(
                        transaction: transaction,
                        currencyCode: currencyCode,
                        onEdit: { editingTransaction = transaction },
                        onDelete: { deletingTransaction = transaction }
                    )
                    .swipeActions(allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingTransaction = transaction
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button {
                            editingTransaction = transaction
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(HomePalette.actionFill)
                    }
                }
            }
        } header: {
            ViewThatFits(in: .horizontal) {
                HStack {
                    transactionsTitle
                    Spacer(minLength: 8)
                    activityControls
                }
                VStack(alignment: .leading, spacing: 0) {
                    transactionsTitle
                    activityControls
                }
            }
        }
    }

    private var transactionsTitle: some View {
        Text("Recent transactions")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(uiColor: .label))
            .accessibilityAddTraits(.isHeader)
    }

    private var activityControls: some View {
        HStack(spacing: 8) {
            Button {
                isSearchExpanded.toggle()
                if !isSearchExpanded {
                    isSearchFocused = false
                    searchText = ""
                }
            } label: {
                transactionControlIcon(isSearchExpanded ? "xmark" : "magnifyingglass")
            }
            .accessibilityLabel(isSearchExpanded ? "Close search" : "Search transactions")

            Menu {
                Picker("Sort", selection: $sortOption) {
                    ForEach(TransactionSortOption.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }

                Menu("Category") {
                    Button {
                        categoryFilter = nil
                    } label: {
                        categoryMenuLabel(name: "All categories", isSelected: categoryFilter == nil)
                    }
                    ForEach(categories) { category in
                        Button {
                            categoryFilter = category
                        } label: {
                            categoryMenuLabel(name: category.name, isSelected: categoryFilter?.id == category.id)
                        }
                    }
                }

                Toggle(isOn: $billsOnly) {
                    Label("Bills only", systemImage: "doc.text")
                }
            } label: {
                transactionControlIcon(isFiltering
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease")
            }
            .accessibilityLabel("Sort and filter transactions")
            .accessibilityValue(isFiltering ? "Filters active" : "")
        }
        .buttonStyle(.plain)
    }

    private func transactionControlIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(HomePalette.accent)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search transactions", text: $searchText)
                .focused($isSearchFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(minHeight: 48)
        .background(Color(uiColor: .secondarySystemFill), in: .capsule)
        .onAppear { isSearchFocused = true }
    }

    private var liveActivityState: BudgetActivityAttributes.ContentState? {
        guard let budget = budgets.first, let account = authManager.currentAccount else { return nil }
        let progress = BudgetEngine.monthProgress(for: budget, transactions: transactions)
        let pace = BudgetEngine.dailyPace(remaining: progress.remaining)
        let nearestGoal = goals.first { !$0.isComplete }
        return BudgetActivityAttributes.ContentState(
            spent: progress.spent,
            cap: progress.effectiveCap,
            currencyCode: account.preferredCurrencyCode,
            showOnLockScreen: settings.isBudgetLockScreenEnabled,
            showOnDynamicIsland: settings.isBudgetDynamicIslandEnabled,
            lockScreenKind: settings.lockScreenContentKind,
            dynamicIslandKind: settings.dynamicIslandContentKind,
            goalName: nearestGoal?.name,
            goalSaved: nearestGoal?.savedAmount ?? 0,
            goalTarget: nearestGoal?.targetAmount ?? 0,
            recommendedDailySpend: pace.recommendedDailySpend,
            daysRemainingInMonth: pace.daysRemaining
        )
    }

    private var account: UserAccount? { authManager.currentAccount }

    private func handleRequestedExpenseAction() {
        guard let action = expenseActionRequest else { return }
        expenseActionRequest = nil
        switch action {
        case .addExpense:
            showingAddTransaction = true
        case .pasteExpense:
            pasteFromClipboard()
        case .screenshotExpense:
            autoPresentScreenshotPicker = true
            showingScreenshotImport = true
        case .budget, .insights:
            break
        }
    }

    private func deleteTransaction(_ transaction: ExpenseTransaction) {
        modelContext.delete(transaction)
        do {
            try modelContext.save()
        } catch {
            // Surface real save failures instead of silently swallowing
            // them (a bare `try?` here previously made delete look like it
            // "didn't work" with no clue why).
            print("MoneyIQ: failed to delete transaction: \(error)")
        }
    }

    /// Imports a payment the user copied from a UPI app — text, or a
    /// receipt image (see `ClipboardReceiptReader`), which takes a moment to
    /// OCR, hence the progress overlay.
    private func pasteFromClipboard() {
        guard !isReadingClipboard else { return }
        isReadingClipboard = true
        Task {
            let outcome = await ClipboardReceiptReader.read()
            isReadingClipboard = false
            switch outcome {
            case .found(let text): clipboardImportText = text
            case .empty: clipboardProblem = .empty
            case .notAllowed: clipboardProblem = .notAllowed
            case .noTextInImage: clipboardProblem = .noTextInImage
            }
        }
    }
}

private enum ClipboardProblem: Identifiable {
    case empty
    case notAllowed
    case noTextInImage

    var id: Self { self }

    var title: String {
        switch self {
        case .empty: "Nothing to import"
        case .notAllowed: "Paste wasn't allowed"
        case .noTextInImage: "Couldn't read the image"
        }
    }

    var message: String {
        switch self {
        case .empty:
            "Copy a payment receipt or message from a UPI app first, then try again."
        case .notAllowed:
            "Tap \u{201C}Allow Paste\u{201D} when iOS asks. To stop being asked, go to Settings › Apps › MoneyIQ › Paste from Other Apps and choose Allow."
        case .noTextInImage:
            "The copied image didn't contain any readable text. Try copying the receipt again, or use Add Expense › From Screenshot."
        }
    }
}

/// A tappable activity row. The long-press menu keeps delete close by
/// without making it easy to trigger accidentally.
private struct TransactionRow: View {
    let transaction: ExpenseTransaction
    let currencyCode: String
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

        Button(action: onEdit) {
            HStack(spacing: 12) {
                IconBubble(systemName: transaction.category?.systemIconName ?? "creditcard", tint: HomePalette.accent)
                    .accessibilityHidden(true)

                layout {
                    transactionDetails
                        .frame(maxWidth: .infinity, alignment: .leading)
                    amountDetails
                }
            }
            .foregroundStyle(.primary)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens expense for editing")
        .contextMenu {
            Button(action: onEdit) {
                Label("Edit", systemImage: "pencil")
            }
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var transactionDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(transaction.merchantName ?? transaction.category?.name ?? "Uncategorized")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                if transaction.isAutoImported {
                    Image(systemName: "text.viewfinder")
                        .accessibilityLabel("Imported")
                }
                if transaction.editedAt != nil {
                    Image(systemName: "pencil.circle")
                        .accessibilityLabel("Edited")
                }
            }
            Text(relativeTimeText)
                .foregroundStyle(.secondary)
            if let note = transaction.note, !note.isEmpty {
                Text(note)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            }
        }
        .font(.caption)
    }

    private var amountDetails: some View {
        VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
            Text(amountText)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if transaction.isBillLike {
                Text("Bill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HomePalette.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(HomePalette.accent.opacity(0.15), in: .capsule)
            }
        }
    }

    private var amountText: String {
        "-" + transaction.amount.formatted(.currency(code: currencyCode))
    }

    /// "Today, 9:42 AM" for today's transactions, otherwise a short date —
    /// matches the design reference's transaction-row timestamp style.
    private var relativeTimeText: String {
        let date = transaction.date
        if Calendar.current.isDateInToday(date) {
            return "Today, \(date.formatted(.dateTime.hour().minute()))"
        } else if Calendar.current.isDateInYesterday(date) {
            return "Yesterday, \(date.formatted(.dateTime.hour().minute()))"
        }
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

private struct ExpenseEditorView: View {
    let transaction: ExpenseTransaction?
    let categories: [ExpenseCategory]
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @FocusState private var amountIsFocused: Bool
    @State private var amountText: String
    @State private var fields: ExpenseFields
    @State private var showingDetails: Bool
    @State private var showingSaveError = false

    init(transaction: ExpenseTransaction? = nil, categories: [ExpenseCategory], currencyCode: String) {
        self.transaction = transaction
        self.categories = categories
        self.currencyCode = currencyCode
        let fields = ExpenseFields(transaction)
        _fields = State(initialValue: fields)
        _amountText = State(initialValue: transaction == nil ? "" :
            fields.amount.formatted(.number.grouping(.never).precision(.fractionLength(0...38))))
        _showingDetails = State(initialValue: transaction != nil)
    }

    private var amount: Decimal? {
        try? Decimal(amountText, format: .number, lenient: false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(currencyCode) {
                        TextField("0.00", text: $amountText)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($amountIsFocused)
                            .accessibilityLabel("Expense amount")
                            .accessibilityIdentifier("expense.amount")
                    }
                    TextField("Paid to", text: $fields.merchantName)
                    Picker("Category", selection: $fields.category) {
                        Text("None").tag(ExpenseCategory?.none)
                        ForEach(categories) { category in
                            Text(category.name).tag(ExpenseCategory?.some(category))
                        }
                    }
                } header: {
                    Text("Expense")
                }

                Section {
                    DisclosureGroup("Date, payment method and note", isExpanded: $showingDetails) {
                        DatePicker("Date", selection: $fields.date, displayedComponents: [.date, .hourAndMinute])
                        Picker("Payment method", selection: $fields.paymentMethod) {
                            ForEach(PaymentMethod.allCases, id: \.self) { method in
                                Text(method.rawValue.capitalized).tag(method)
                            }
                        }
                        TextField("Note", text: $fields.note, axis: .vertical)
                    }
                }
            }
            .defaultFocus($amountIsFocused, transaction == nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(transaction == nil ? "Log expense" : "Edit expense")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(amount == nil)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Couldn't save expense", isPresented: $showingSaveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your changes are still here. Try saving again.")
            }
        }
    }

    private func save() {
        guard let amount else { return }

        var updated = fields
        updated.amount = amount
        updated.editedAt = transaction == nil ? nil : .now

        let expense = transaction ?? ExpenseTransaction(amount: amount)
        let previous = ExpenseFields(expense)
        updated.apply(to: expense)
        if transaction == nil { modelContext.insert(expense) }

        do {
            try modelContext.save()
            dismiss()
        } catch {
            if transaction == nil {
                modelContext.delete(expense)
            } else {
                previous.apply(to: expense)
            }
            showingSaveError = true
        }
    }

    private struct ExpenseFields {
        var amount: Decimal
        var merchantName: String
        var note: String
        var category: ExpenseCategory?
        var paymentMethod: PaymentMethod
        var date: Date
        var editedAt: Date?

        init(_ transaction: ExpenseTransaction?) {
            amount = transaction?.amount ?? 0
            merchantName = transaction?.merchantName ?? ""
            note = transaction?.note ?? ""
            category = transaction?.category
            paymentMethod = transaction?.paymentMethod ?? .cash
            date = transaction?.date ?? .now
            editedAt = transaction?.editedAt
        }

        func apply(to expense: ExpenseTransaction) {
            expense.amount = amount
            expense.merchantName = merchantName.isEmpty ? nil : merchantName
            expense.note = note.isEmpty ? nil : note
            expense.category = category
            expense.paymentMethod = paymentMethod
            expense.date = date
            expense.editedAt = editedAt
        }
    }
}
