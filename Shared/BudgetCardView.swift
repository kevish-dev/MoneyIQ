import SwiftUI
import SwiftData
import MoneyIQCore

/// The orange and red palette from the first branded Home screen.
enum HomePalette {
    static let actionFill = Color(red: 0.72, green: 0.25, blue: 0.07)
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.62, blue: 0.33, alpha: 1)
            : UIColor(red: 0.66, green: 0.22, blue: 0.06, alpha: 1)
    })

    static let budgetGradient = LinearGradient(
        colors: [
            Color(red: 0.40, green: 0.05, blue: 0.05),
            Color(red: 0.70, green: 0.14, blue: 0.05),
            actionFill
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct BudgetCardView: View {
    let budget: Budget?
    let transactions: [ExpenseTransaction]
    let currencyCode: String
    let onEdit: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 38

    var body: some View {
        Button(action: onEdit) {
            Group {
                if let budget {
                    summary(BudgetEngine.monthProgress(for: budget, transactions: transactions))
                } else {
                    unbudgetedSummary
                }
            }
            .padding(AppTheme.Spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background(HomePalette.budgetGradient, in: .rect(cornerRadius: AppTheme.cardCornerRadius))
            .contentShape(.rect(cornerRadius: AppTheme.cardCornerRadius))
            .shadow(color: HomePalette.actionFill.opacity(0.22), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityHint(budget == nil ? "Opens budget setup" : "Opens monthly budget settings")
    }

    private func summary(_ progress: BudgetEngine.MonthProgress) -> some View {
        let isOverBudget = progress.remaining < 0

        return VStack(alignment: .leading, spacing: 14) {
            Text("This Month’s Budget")
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 2) {
                Text(isOverBudget ? "Over budget by" : "Remaining")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                budgetAmount(abs(progress.remaining))
            }

            Label {
                Text("\(progress.fractionUsed.formatted(.percent.precision(.fractionLength(0)))) of budget used")
            } icon: {
                Image(systemName: progress.fractionUsed >= 1 ? "arrow.up.right" : "chart.pie.fill")
                    .accessibilityHidden(true)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.18), in: .capsule)

            ProgressView(value: progress.fractionUsed)
                .tint(.white)
                .background(.white.opacity(0.24), in: .capsule)
                .accessibilityLabel("Monthly budget used")

            budgetTotals(progress)

            if progress.rolloverFromLastMonth > 0 {
                Label("\(progress.rolloverFromLastMonth.formatted(.currency(code: currencyCode))) rolled over",
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
            }
        }
    }

    private func budgetTotals(_ progress: BudgetEngine.MonthProgress) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

        return layout {
            Text("\(progress.spent.formatted(.currency(code: currencyCode))) spent")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("of \(progress.effectiveCap.formatted(.currency(code: currencyCode))) cap")
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.white.opacity(0.9))
    }

    private var unbudgetedSummary: some View {
        let spent = BudgetEngine.totalSpent(transactions: transactions, inMonthContaining: .now)

        return VStack(alignment: .leading, spacing: 10) {
            Text("Spent this month")
                .font(.subheadline)
            budgetAmount(spent)
            Label("Set a monthly budget", systemImage: "plus.circle")
                .font(.subheadline.weight(.semibold))
        }
    }

    private func budgetAmount(_ amount: Decimal) -> some View {
        Text(amount, format: .currency(code: currencyCode))
            .font(.system(size: amountSize, weight: .bold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

struct BudgetEditView: View {
    let budget: Budget?
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var capText: String
    @State private var rolloverEnabled: Bool
    @State private var showingDeleteConfirmation = false

    init(budget: Budget?, currencyCode: String) {
        self.budget = budget
        self.currencyCode = currencyCode
        _capText = State(initialValue: budget.map { "\($0.monthlyCapAmount)" } ?? "")
        _rolloverEnabled = State(initialValue: budget?.rolloverEnabled ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Text("Monthly cap")
                    Spacer()
                    TextField("0.00", text: $capText)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                Toggle("Roll over unused budget", isOn: $rolloverEnabled)
                Text("If you spend less than your cap this month, the leftover adds to next month's budget. Overspending never carries forward.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if budget != nil {
                    Section {
                        Button("Delete Budget", role: .destructive) { showingDeleteConfirmation = true }
                    }
                }
            }
            .navigationTitle(budget == nil ? "Set Budget" : "Edit Budget")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(Decimal(string: capText) == nil)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Delete Budget?", isPresented: $showingDeleteConfirmation) {
                Button("Delete", role: .destructive) { deleteBudget() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone. You'll need to set a new monthly budget from scratch.")
            }
        }
    }

    private func save() {
        guard let cap = Decimal(string: capText) else { return }
        if let budget {
            budget.monthlyCapAmount = cap
            budget.rolloverEnabled = rolloverEnabled
        } else {
            let newBudget = Budget(monthlyCapAmount: cap, currencyCode: currencyCode, rolloverEnabled: rolloverEnabled)
            modelContext.insert(newBudget)
        }
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save budget: \(error)")
        }
        dismiss()
    }

    private func deleteBudget() {
        guard let budget else { return }
        modelContext.delete(budget)
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to delete budget: \(error)")
        }
        dismiss()
    }
}
