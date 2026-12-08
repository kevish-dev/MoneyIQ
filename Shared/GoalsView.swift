import SwiftUI
import SwiftData
import MoneyIQCore

struct GoalsView: View {
    let authManager: AuthManager
    let settings: AppSettingsStore
    let notifications: NotificationScheduler
    let lockManager: AppLockManager

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavingsGoal.targetDate) private var goals: [SavingsGoal]

    @State private var showingAddGoal = false
    @State private var goalsPendingDelete: [SavingsGoal]?
    @State private var contributingGoal: SavingsGoal?

    private var activeGoals: [SavingsGoal] { goals.filter { !$0.isComplete } }
    private var completedGoals: [SavingsGoal] { goals.filter(\.isComplete) }

    private var currencyCode: String {
        authManager.currentAccount?.preferredCurrencyCode ?? "USD"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    DashboardHeading(title: "Goals")
                    Button { showingAddGoal = true } label: {
                        Label("New savings goal", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryGlassButtonStyle())
                    .controlSize(.large)
                    .accessibilityIdentifier("goals.new")

                    if goals.isEmpty {
                        DashboardEmptyState(title: "No savings goals yet", message: "Set a target and track what you save toward it.")
                    } else {
                        if !activeGoals.isEmpty {
                            goalSection("In progress", goals: activeGoals)
                        }
                        if !completedGoals.isEmpty {
                            goalSection("Completed", goals: completedGoals)
                        }
                    }
                }
                .dashboardInsets()
            }
            .background(AppTheme.pageGradient.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DashboardToolbar(authManager: authManager, settings: settings, notifications: notifications, lockManager: lockManager)
            }
            .sheet(isPresented: $showingAddGoal) { AddGoalView(currencyCode: currencyCode) }
            .sheet(item: $contributingGoal) { goal in AddContributionView(goal: goal) }
            .alert(
                "Delete \(goalsPendingDelete?.first?.name ?? "Goal")?",
                isPresented: Binding(
                    get: { goalsPendingDelete != nil },
                    set: { if !$0 { goalsPendingDelete = nil } }
                )
            ) {
                Button("Delete", role: .destructive) {
                    for goal in goalsPendingDelete ?? [] { modelContext.delete(goal) }
                    try? modelContext.save()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This also deletes all its contributions. This can't be undone.")
            }
        }
    }

    private func goalSection(_ title: LocalizedStringKey, goals: [SavingsGoal]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).dashboardSectionTitle()
            ForEach(goals) { goal in
                if goal.id != goals.first?.id { Divider() }
                goalLink(goal)
            }
        }
    }

    private func goalLink(_ goal: SavingsGoal) -> some View {
        NavigationLink {
            GoalDetailView(goal: goal, currencyCode: goal.currencyCode)
        } label: {
            GoalRow(goal: goal, currencyCode: goal.currencyCode)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { contributingGoal = goal } label: { Label("Add Funds", systemImage: "plus") }
            Button(role: .destructive) { goalsPendingDelete = [goal] } label: { Label("Delete", systemImage: "trash") }
        }
    }

}

private struct GoalRow: View {
    let goal: SavingsGoal
    let currencyCode: String

    var body: some View {
        HStack(spacing: 12) {
            IconBubble(systemName: goal.isComplete ? "checkmark" : goal.systemIconName, diameter: 36)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(goal.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                ProgressView(value: goal.progressFraction)
                    .tint(.primary)
                    .accessibilityLabel("Goal progress")
                Text("\(goal.savedAmount.formatted(.currency(code: currencyCode))) of \(goal.targetAmount.formatted(.currency(code: currencyCode)))")
                    .monospacedDigit()
                Text(goal.targetDate, format: .dateTime.month(.abbreviated).day().year())
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 8)
        .contentShape(.rect)
    }
}

private struct GoalDetailView: View {
    @Bindable var goal: SavingsGoal
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showingContribute = false
    @State private var showingEditGoal = false
    @State private var editingContribution: SavingsContribution?
    @State private var deletingContribution: SavingsContribution?

    private var goalFacts: [String] {
        [
            "Goal: \(goal.name)",
            "Target: \(goal.targetAmount.formatted(.currency(code: currencyCode))) by \(goal.targetDate.formatted(date: .abbreviated, time: .omitted))",
            "Saved: \(goal.savedAmount.formatted(.currency(code: currencyCode)))",
            "Remaining: \(goal.remainingAmount.formatted(.currency(code: currencyCode)))",
            "Suggested monthly contribution: \(goal.suggestedMonthlyContribution().formatted(.currency(code: currencyCode)))",
            "Contributions: \(goal.contributions.count)"
        ] + goal.contributions.sorted { $0.date > $1.date }.prefix(5).map {
            "Contribution on \($0.date.formatted(date: .abbreviated, time: .omitted)): \($0.amount.formatted(.currency(code: currencyCode)))"
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(goal.savedAmount, format: .currency(code: currencyCode))
                        .font(.largeTitle.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text("of \(goal.targetAmount.formatted(.currency(code: currencyCode))) saved")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ProgressView(value: goal.progressFraction)
                        .tint(.primary)
                    Text(goal.isComplete ? "Goal reached" : "\(goal.remainingAmount.formatted(.currency(code: currencyCode))) left by \(goal.targetDate.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .summaryGlass()

                Button { showingContribute = true } label: {
                    Label("Add funds", systemImage: "plus")
                }
                .buttonStyle(PrimaryGlassButtonStyle())
                .controlSize(.large)

                if !goal.isComplete {
                    LabeledContent {
                        Text(goal.suggestedMonthlyContribution(), format: .currency(code: currencyCode))
                            .monospacedDigit()
                    } label: {
                        Text("Suggested monthly savings")
                    }
                    .font(.subheadline)
                }

                contributionHistory
                Divider()
                LocalIntelligenceCard(
                    title: "Plan this goal",
                    subtitle: "Explore your pace with the on-device model",
                    facts: goalFacts,
                    suggestions: ["Am I on pace?", "What should I contribute next month?"]
                )
            }
            .dashboardInsets()
        }
        .background(AppTheme.pageGradient.ignoresSafeArea())
        .navigationTitle(goal.name)

        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem {
                Button {
                    showingEditGoal = true
                } label: {
                    Label("Edit Goal", systemImage: "pencil")
                }
            }
        }
        .sheet(isPresented: $showingContribute) {
            AddContributionView(goal: goal)
        }
        .sheet(isPresented: $showingEditGoal) {
            EditGoalView(goal: goal, onDeleted: { dismiss() })
        }
        .sheet(item: $editingContribution) { contribution in
            EditContributionView(goal: goal, contribution: contribution)
        }
        .alert(
            "Delete Contribution?",
            isPresented: Binding(
                get: { deletingContribution != nil },
                set: { if !$0 { deletingContribution = nil } }
            ),
            presenting: deletingContribution
        ) { contribution in
            Button("Delete", role: .destructive) { delete(contribution) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    private var contributionHistory: some View {
        let entries = goal.contributions.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Contributions").dashboardSectionTitle()
            if goal.contributions.isEmpty {
                Text("No contributions yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(entries) { contribution in
                if contribution.id != entries.first?.id { Divider() }
                Button { editingContribution = contribution } label: {
                    contributionRow(contribution)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens contribution for editing")
                .contextMenu {
                    Button { editingContribution = contribution } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) { deletingContribution = contribution } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func contributionRow(_ contribution: SavingsContribution) -> some View {
        HStack(spacing: 12) {
            IconBubble(systemName: "arrow.down.left", diameter: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(contribution.date, format: .dateTime.month().day().year().hour().minute())
                if let note = contribution.note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(contribution.amount, format: .currency(code: currencyCode))
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 4)
        .contentShape(.rect)
    }

    private func delete(_ contribution: SavingsContribution) {
        goal.savedAmount -= contribution.amount
        modelContext.delete(contribution)
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to delete contribution: \(error)")
        }
    }
}

private struct AddContributionView: View {
    let goal: SavingsGoal

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @State private var note = ""
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Text("Amount")
                    Spacer()
                    TextField("0.00", text: $amountText, prompt: Text("0.00").foregroundStyle(AppTheme.muted))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                TextField("Note (optional)", text: $note, prompt: Text("Note (optional)").foregroundStyle(AppTheme.muted))
            }
            .navigationTitle("Add Funds")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!(Decimal(string: amountText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let amount = Decimal(string: amountText), amount > 0 else { return }
        let contribution = SavingsContribution(amount: amount, date: date, note: note.isEmpty ? nil : note, goal: goal)
        modelContext.insert(contribution)
        goal.savedAmount += amount
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save contribution: \(error)")
        }
        dismiss()
    }
}

private struct EditContributionView: View {
    let goal: SavingsGoal
    let contribution: SavingsContribution

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var amountText: String
    @State private var note: String
    @State private var date: Date

    init(goal: SavingsGoal, contribution: SavingsContribution) {
        self.goal = goal
        self.contribution = contribution
        _amountText = State(initialValue: NSDecimalNumber(decimal: contribution.amount).stringValue)
        _note = State(initialValue: contribution.note ?? "")
        _date = State(initialValue: contribution.date)
    }

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Text("Amount")
                    Spacer()
                    TextField("0.00", text: $amountText, prompt: Text("0.00").foregroundStyle(AppTheme.muted))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                TextField("Note (optional)", text: $note, prompt: Text("Note (optional)").foregroundStyle(AppTheme.muted))
            }
            .navigationTitle("Edit Contribution")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!(Decimal(string: amountText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let amount = Decimal(string: amountText), amount > 0 else { return }
        // `savedAmount` is a running total, not re-summed from contributions
        // (see SavingsGoal's doc comment) — adjust it by the delta rather
        // than just overwriting the contribution's amount.
        let delta = amount - contribution.amount
        contribution.amount = amount
        contribution.date = date
        contribution.note = note.isEmpty ? nil : note
        goal.savedAmount += delta
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save edited contribution: \(error)")
        }
        dismiss()
    }
}

private struct EditGoalView: View {
    @Bindable var goal: SavingsGoal
    let onDeleted: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var targetText: String
    @State private var targetDate: Date
    @State private var icon: String
    @State private var showingDeleteConfirmation = false

    private let iconChoices = ["target", "airplane", "house", "car", "graduationcap", "heart", "gift"]

    init(goal: SavingsGoal, onDeleted: @escaping () -> Void) {
        self.goal = goal
        self.onDeleted = onDeleted
        _name = State(initialValue: goal.name)
        _targetText = State(initialValue: NSDecimalNumber(decimal: goal.targetAmount).stringValue)
        _targetDate = State(initialValue: goal.targetDate)
        _icon = State(initialValue: goal.systemIconName)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Goal name (e.g. Trip to Goa)", text: $name, prompt: Text("Goal name (e.g. Trip to Goa)").foregroundStyle(AppTheme.muted))
                HStack {
                    Text("Target amount")
                    Spacer()
                    TextField("0.00", text: $targetText, prompt: Text("0.00").foregroundStyle(AppTheme.muted))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                DatePicker("Target date", selection: $targetDate, displayedComponents: .date)
                Picker("Icon", selection: $icon) {
                    ForEach(iconChoices, id: \.self) { name in
                        Label(name, systemImage: name).tag(name)
                    }
                }

                Section {
                    Button("Delete Goal", role: .destructive) { showingDeleteConfirmation = true }
                }
            }
            .navigationTitle("Edit Goal")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !(Decimal(string: targetText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Delete Goal?", isPresented: $showingDeleteConfirmation) {
                Button("Delete", role: .destructive) { deleteGoal() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This also deletes all its contributions. This can't be undone.")
            }
        }
    }

    private func save() {
        guard let target = Decimal(string: targetText), target > 0 else { return }
        goal.name = name.trimmingCharacters(in: .whitespaces)
        goal.targetAmount = target
        goal.targetDate = targetDate
        goal.systemIconName = icon
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save edited goal: \(error)")
        }
        dismiss()
    }

    private func deleteGoal() {
        modelContext.delete(goal)
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to delete goal: \(error)")
        }
        dismiss()
        onDeleted()
    }
}

private struct AddGoalView: View {
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var targetText = ""
    @State private var targetDate = Calendar.current.date(byAdding: .month, value: 6, to: .now) ?? .now
    @State private var icon = "target"

    private let iconChoices = ["target", "airplane", "house", "car", "graduationcap", "heart", "gift"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Goal name (e.g. Trip to Goa)", text: $name, prompt: Text("Goal name (e.g. Trip to Goa)").foregroundStyle(AppTheme.muted))
                HStack {
                    Text("Target amount")
                    Spacer()
                    TextField("0.00", text: $targetText, prompt: Text("0.00").foregroundStyle(AppTheme.muted))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                DatePicker("Target date", selection: $targetDate, displayedComponents: .date)
                Picker("Icon", selection: $icon) {
                    ForEach(iconChoices, id: \.self) { name in
                        Label(name, systemImage: name).tag(name)
                    }
                }
            }
            .navigationTitle("New Goal")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !(Decimal(string: targetText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let target = Decimal(string: targetText), target > 0 else { return }
        let goal = SavingsGoal(name: name.trimmingCharacters(in: .whitespaces), targetAmount: target, targetDate: targetDate, currencyCode: currencyCode, systemIconName: icon)
        modelContext.insert(goal)
        try? modelContext.save()
        dismiss()
    }
}
