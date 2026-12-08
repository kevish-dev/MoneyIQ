import SwiftUI
import SwiftData
import MoneyIQCore

struct ProjectDetailView: View {
    @Bindable var project: FreelanceProject

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var activity: Activity = .payments
    @State private var showingReceived = false
    @State private var showingRecovered = false
    @State private var showingAddInstallment = false
    @State private var editingInstallment: PaymentInstallment?
    @State private var deletingInstallment: PaymentInstallment?
    @State private var showingAddReimbursement = false
    @State private var editingReimbursement: ProjectReimbursement?
    @State private var deletingReimbursement: ProjectReimbursement?
    @State private var showingEditProject = false

    private enum Activity: Hashable {
        case payments, reimbursements
    }

    private var currencyCode: String { project.currencyCode }

    private var installments: [PaymentInstallment] {
        project.installments.sorted { $0.createdAt < $1.createdAt }
    }

    private var reimbursements: [ProjectReimbursement] {
        project.reimbursements.sorted { $0.date > $1.date }
    }

    private var progress: Double {
        FreelanceProjectEngine.progressFraction(totalAmount: project.totalAmount, installments: project.installments)
    }

    private var received: Decimal { FreelanceProjectEngine.totalReceived(project.installments) }
    private var unallocated: Decimal {
        FreelanceProjectEngine.unallocatedAmount(totalAmount: project.totalAmount, installments: project.installments)
    }

    private var outstandingReimbursements: Decimal { FreelanceProjectEngine.outstandingReimbursements(project.reimbursements) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                projectHeading
                activityPicker
                summaryHeader
                switch activity {
                case .payments:
                    paymentsSection
                case .reimbursements:
                    reimbursementsSection
                }
                projectNotes
            }
            .dashboardInsets()
        }
        .background(AppTheme.pageGradient.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem {
                Button {
                    showingEditProject = true
                } label: {
                    Label("Edit project", systemImage: "pencil")
                }
            }
        }
        .sheet(isPresented: $showingAddInstallment) {
            AddInstallmentView(project: project)
        }
        .sheet(item: $editingInstallment) { installment in
            EditInstallmentView(installment: installment)
        }
        .sheet(isPresented: $showingAddReimbursement) {
            AddReimbursementView(project: project)
        }
        .sheet(item: $editingReimbursement) { reimbursement in
            EditReimbursementView(reimbursement: reimbursement)
        }
        .sheet(isPresented: $showingEditProject) {
            EditProjectView(project: project, onDeleted: { dismiss() })
        }
        .alert(
            "Delete Installment?",
            isPresented: Binding(
                get: { deletingInstallment != nil },
                set: { if !$0 { deletingInstallment = nil } }
            ),
            presenting: deletingInstallment
        ) { installment in
            Button("Delete", role: .destructive) { delete(installment) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This can't be undone.")
        }
        .alert(
            "Delete Reimbursement?",
            isPresented: Binding(
                get: { deletingReimbursement != nil },
                set: { if !$0 { deletingReimbursement = nil } }
            ),
            presenting: deletingReimbursement
        ) { reimbursement in
            Button("Delete", role: .destructive) { delete(reimbursement) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    private var projectHeading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(project.name)
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let client = project.clientName, !client.isEmpty {
                Text(client).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var activityPicker: some View {
        if dynamicTypeSize >= .xxLarge {
            activitySelection.pickerStyle(.menu)
        } else {
            activitySelection.pickerStyle(.segmented)
        }
    }

    private var activitySelection: some View {
        Picker("Project activity", selection: $activity) {
            Text("Payments").tag(Activity.payments)
            Text("Reimbursements").tag(Activity.reimbursements)
        }
        .accessibilityIdentifier("project.activity")
    }

    private var paymentsSection: some View {
        let unpaid = installments.filter { !$0.isReceived }
        let paid = installments.filter(\.isReceived).sorted {
            ($0.receivedDate ?? $0.createdAt) > ($1.receivedDate ?? $1.createdAt)
        }

        return VStack(alignment: .leading, spacing: 20) {
            Button { showingAddInstallment = true } label: {
                Label("Add payment", systemImage: "plus")
            }
            .buttonStyle(PrimaryGlassButtonStyle())

            if installments.isEmpty {
                DashboardEmptyState(title: "No payments scheduled", message: "Add a deposit or milestone to track when it’s paid.")
            } else {
                if !unpaid.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Pending").dashboardSectionTitle()
                        paymentRows(unpaid)
                    }
                }
                if !paid.isEmpty {
                    if unpaid.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Received").dashboardSectionTitle()
                            paymentRows(paid)
                        }
                    } else {
                        DisclosureGroup(isExpanded: $showingReceived) {
                            paymentRows(paid).padding(.top, 8)
                        } label: {
                            archiveLabel("Received", count: paid.count)
                        }
                    }
                }
            }
            if unallocated > 0, !installments.isEmpty {
                Text("\(unallocated.formatted(.currency(code: currencyCode))) of the quote is unscheduled.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func paymentRows(_ entries: [PaymentInstallment]) -> some View {
        VStack(spacing: 0) {
            ForEach(entries) { installment in
                if installment.id != entries.first?.id { Divider() }
                Button { editingInstallment = installment } label: {
                    ProjectRecordRow(
                        title: installment.label,
                        detail: paymentStatus(installment),
                        amount: installment.amount,
                        currencyCode: currencyCode
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens payment details")
                .contextMenu {
                    Button("Edit payment", systemImage: "pencil") { editingInstallment = installment }
                    Button("Delete", systemImage: "trash", role: .destructive) { deletingInstallment = installment }
                }
            }
        }
    }

    private func paymentStatus(_ installment: PaymentInstallment) -> String {
        if installment.isReceived {
            return installment.receivedDate.map { "Received \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "Received"
        }
        return installment.dueDate.map { "Due \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "No due date"
    }

    private var reimbursementsSection: some View {
        let open = reimbursements.filter { !$0.isRecovered }
        let recovered = reimbursements.filter(\.isRecovered)

        return VStack(alignment: .leading, spacing: 20) {
            Button { showingAddReimbursement = true } label: {
                Label("Log cost", systemImage: "plus")
            }
            .buttonStyle(PrimaryGlassButtonStyle())
            if reimbursements.isEmpty {
                DashboardEmptyState(title: "No reimbursements yet", message: "Log a cost you paid on the client’s behalf.")
            } else {
                if !open.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("To recover").dashboardSectionTitle()
                        costRows(open)
                    }
                }
                if !recovered.isEmpty {
                    if open.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Recovered").dashboardSectionTitle()
                            costRows(recovered)
                        }
                    } else {
                        DisclosureGroup(isExpanded: $showingRecovered) {
                            costRows(recovered).padding(.top, 8)
                        } label: {
                            archiveLabel("Recovered", count: recovered.count)
                        }
                    }
                }
            }
        }
    }

    private func costRows(_ entries: [ProjectReimbursement]) -> some View {
        VStack(spacing: 0) {
            ForEach(entries) { reimbursement in
                if reimbursement.id != entries.first?.id { Divider() }
                Button { editingReimbursement = reimbursement } label: {
                    ProjectRecordRow(
                        title: reimbursement.title,
                        detail: reimbursement.isRecovered
                            ? "Recovered"
                            : "Paid \(reimbursement.date.formatted(.dateTime.month(.abbreviated).day()))",
                        amount: reimbursement.amount,
                        currencyCode: currencyCode
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens reimbursement details")
                .contextMenu {
                    Button("Edit cost", systemImage: "pencil") { editingReimbursement = reimbursement }
                    Button("Delete", systemImage: "trash", role: .destructive) { deletingReimbursement = reimbursement }
                }
            }
        }
    }

    private func archiveLabel(_ title: LocalizedStringKey, count: Int) -> some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Text(count, format: .number)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
    }

    private var summaryHeader: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))

        return VStack(alignment: .leading, spacing: 12) {
            switch activity {
            case .payments:
                summaryAmount("Quoted total", amount: project.totalAmount, prominent: true)
                ProgressView(value: progress)
                    .tint(.primary)
                    .accessibilityLabel("Payment progress")
                layout {
                    summaryAmount("Received", amount: received)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    summaryAmount("Left to receive", amount: max(0, project.totalAmount - received))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .reimbursements:
                summaryAmount("Reimbursements owed", amount: outstandingReimbursements, prominent: true)
            }
        }
        .summaryGlass()
    }

    private func summaryAmount(_ label: LocalizedStringKey, amount: Decimal, prominent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(amount, format: .currency(code: currencyCode))
                .font(prominent ? .largeTitle.weight(.semibold) : .body.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var projectNotes: some View {
        if let notes = project.notes, !notes.isEmpty {
            DisclosureGroup("Project notes") {
                Text(notes)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
        }
    }

    private func delete(_ installment: PaymentInstallment) {
        modelContext.delete(installment)
        save()
    }

    private func delete(_ reimbursement: ProjectReimbursement) {
        modelContext.delete(reimbursement)
        save()
    }

    private func save() {
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save project change: \(error)")
        }
    }
}

private struct ProjectRecordRow: View {
    let title: String
    let detail: String
    let amount: Decimal
    let currencyCode: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

        HStack(spacing: 12) {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.medium))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(amount, format: .currency(code: currencyCode))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

// MARK: - Installments

private struct AddInstallmentView: View {
    let project: FreelanceProject

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var label = ""
    @State private var entryMode: InstallmentEntryMode = .percentage
    @State private var valueText = ""
    @State private var hasDueDate = false
    @State private var dueDate = Date.now
    @State private var note = ""

    private var computedAmount: Decimal? {
        guard let value = Decimal(string: valueText) else { return nil }
        switch entryMode {
        case .percentage:
            return FreelanceProjectEngine.amount(forPercentage: value, ofTotal: project.totalAmount)
        case .fixedAmount:
            return value
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Label (e.g. Advance, Milestone 1)", text: $label, prompt: Text("Label (e.g. Advance, Milestone 1)").foregroundStyle(AppTheme.muted))

                Section {
                    Picker("Entry", selection: $entryMode) {
                        Text("% of total").tag(InstallmentEntryMode.percentage)
                        Text("Fixed amount").tag(InstallmentEntryMode.fixedAmount)
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text(entryMode == .percentage ? "Percentage" : "Amount")
                        Spacer()
                        TextField(entryMode == .percentage ? "0" : "0.00", text: $valueText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                    }
                    if let computedAmount {
                        HStack {
                            Text("= \(computedAmount.formatted(.currency(code: project.currencyCode)))")
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    let unallocated = FreelanceProjectEngine.unallocatedAmount(totalAmount: project.totalAmount, installments: project.installments)
                    Text("\(unallocated.formatted(.currency(code: project.currencyCode))) of the total isn't scheduled yet.")
                }

                Section {
                    DisclosureGroup("Due date and note") {
                        Toggle("Due date", isOn: $hasDueDate)
                        if hasDueDate {
                            DatePicker("Due", selection: $dueDate, displayedComponents: [.date, .hourAndMinute])
                        }
                        TextField("Note", text: $note, axis: .vertical)
                    }
                }
            }
            .navigationTitle("Add payment")
            .compactFormLayout()
            .listSectionSpacing(22)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty || !(computedAmount.map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let amount = computedAmount, amount > 0, let rawValue = Decimal(string: valueText) else { return }
        let installment = PaymentInstallment(
            label: label.trimmingCharacters(in: .whitespaces),
            amount: amount,
            percentage: entryMode == .percentage ? rawValue : nil,
            dueDate: hasDueDate ? dueDate : nil,
            note: note.isEmpty ? nil : note,
            project: project
        )
        modelContext.insert(installment)
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save installment: \(error)")
        }
        dismiss()
    }
}

private struct EditInstallmentView: View {
    @Bindable var installment: PaymentInstallment

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var label: String
    @State private var amountText: String
    @State private var hasDueDate: Bool
    @State private var dueDate: Date
    @State private var isReceived: Bool
    @State private var receivedDate: Date
    @State private var note: String
    @State private var showingDetails = false

    init(installment: PaymentInstallment) {
        self.installment = installment
        _label = State(initialValue: installment.label)
        _amountText = State(initialValue: NSDecimalNumber(decimal: installment.amount).stringValue)
        _hasDueDate = State(initialValue: installment.dueDate != nil)
        _dueDate = State(initialValue: installment.dueDate ?? .now)
        _isReceived = State(initialValue: installment.isReceived)
        _receivedDate = State(initialValue: installment.receivedDate ?? .now)
        _note = State(initialValue: installment.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isReceived {
                        DatePicker("Received at", selection: $receivedDate, displayedComponents: [.date, .hourAndMinute])
                        Button("Mark pending") { isReceived = false }
                    } else {
                        Button("Mark received") {
                            receivedDate = .now
                            isReceived = true
                        }
                    }
                } header: {
                    Text("Payment status")
                }

                Section("Payment") {
                    TextField("Label", text: $label)
                    LabeledContent("Amount") {
                        TextField("0.00", text: $amountText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                    }
                }

                Section {
                    DisclosureGroup("Due date and note", isExpanded: $showingDetails) {
                        Toggle("Due date", isOn: $hasDueDate)
                        if hasDueDate {
                            DatePicker("Due", selection: $dueDate, displayedComponents: [.date, .hourAndMinute])
                        }
                        TextField("Note", text: $note, axis: .vertical)
                    }
                }
            }
            .navigationTitle("Payment details")
            .compactFormLayout()
            .listSectionSpacing(22)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty || !(Decimal(string: amountText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let amount = Decimal(string: amountText), amount > 0 else { return }
        installment.label = label.trimmingCharacters(in: .whitespaces)
        if installment.amount != amount {
            // A new amount may no longer match the original percentage.
            installment.percentage = nil
        }
        installment.amount = amount
        installment.dueDate = hasDueDate ? dueDate : nil
        installment.isReceived = isReceived
        installment.receivedDate = isReceived ? receivedDate : nil
        installment.note = note.isEmpty ? nil : note
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save edited installment: \(error)")
        }
        dismiss()
    }
}

private enum InstallmentEntryMode {
    case percentage
    case fixedAmount
}

// MARK: - Reimbursements

private struct AddReimbursementView: View {
    let project: FreelanceProject

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var amountText = ""
    @State private var date = Date.now
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Cost name", text: $title)
                HStack {
                    Text("Amount")
                    Spacer()
                    TextField("0.00", text: $amountText, prompt: Text("0.00").foregroundStyle(AppTheme.muted))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                Section {
                    DisclosureGroup("Date and note") {
                        DatePicker("Paid at", selection: $date, displayedComponents: [.date, .hourAndMinute])
                        TextField("Note", text: $note, axis: .vertical)
                    }
                }
            }
            .navigationTitle("Log cost")
            .compactFormLayout()
            .listSectionSpacing(22)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || !(Decimal(string: amountText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let amount = Decimal(string: amountText), amount > 0 else { return }
        let reimbursement = ProjectReimbursement(
            title: title.trimmingCharacters(in: .whitespaces),
            amount: amount,
            date: date,
            note: note.isEmpty ? nil : note,
            project: project
        )
        modelContext.insert(reimbursement)
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save reimbursement: \(error)")
        }
        dismiss()
    }
}

private struct EditReimbursementView: View {
    @Bindable var reimbursement: ProjectReimbursement

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var amountText: String
    @State private var date: Date
    @State private var isRecovered: Bool
    @State private var recoveredDate: Date
    @State private var note: String
    @State private var showingDetails = false

    init(reimbursement: ProjectReimbursement) {
        self.reimbursement = reimbursement
        _title = State(initialValue: reimbursement.title)
        _amountText = State(initialValue: NSDecimalNumber(decimal: reimbursement.amount).stringValue)
        _date = State(initialValue: reimbursement.date)
        _isRecovered = State(initialValue: reimbursement.isRecovered)
        _recoveredDate = State(initialValue: reimbursement.recoveredDate ?? .now)
        _note = State(initialValue: reimbursement.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isRecovered {
                        DatePicker("Recovered at", selection: $recoveredDate, displayedComponents: [.date, .hourAndMinute])
                        Button("Mark as owed") { isRecovered = false }
                    } else {
                        Button("Mark recovered") {
                            recoveredDate = .now
                            isRecovered = true
                        }
                    }
                } header: {
                    Text("Reimbursement status")
                }

                Section("Cost") {
                    TextField("Name", text: $title)
                    LabeledContent("Amount") {
                        TextField("0.00", text: $amountText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                    }
                }

                Section {
                    DisclosureGroup("Date and note", isExpanded: $showingDetails) {
                        DatePicker("Paid at", selection: $date, displayedComponents: [.date, .hourAndMinute])
                        TextField("Note", text: $note, axis: .vertical)
                    }
                }
            }
            .navigationTitle("Reimbursement details")
            .compactFormLayout()
            .listSectionSpacing(22)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || !(Decimal(string: amountText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let amount = Decimal(string: amountText), amount > 0 else { return }
        reimbursement.title = title.trimmingCharacters(in: .whitespaces)
        reimbursement.amount = amount
        reimbursement.date = date
        reimbursement.recoveredDate = isRecovered ? recoveredDate : nil
        reimbursement.isRecovered = isRecovered
        reimbursement.note = note.isEmpty ? nil : note
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save edited reimbursement: \(error)")
        }
        dismiss()
    }
}

// MARK: - Edit project

private struct EditProjectView: View {
    @Bindable var project: FreelanceProject
    let onDeleted: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var clientName: String
    @State private var totalText: String
    @State private var notes: String
    @State private var showingDeleteConfirmation = false

    init(project: FreelanceProject, onDeleted: @escaping () -> Void) {
        self.project = project
        self.onDeleted = onDeleted
        _name = State(initialValue: project.name)
        _clientName = State(initialValue: project.clientName ?? "")
        _totalText = State(initialValue: NSDecimalNumber(decimal: project.totalAmount).stringValue)
        _notes = State(initialValue: project.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Project name", text: $name, prompt: Text("Project name").foregroundStyle(AppTheme.muted))
                TextField("Client name (optional)", text: $clientName, prompt: Text("Client name (optional)").foregroundStyle(AppTheme.muted))
                HStack {
                    Text("Total quoted")
                    Spacer()
                    TextField("0.00", text: $totalText, prompt: Text("0.00").foregroundStyle(AppTheme.muted))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                TextField("Notes (optional)", text: $notes, prompt: Text("Notes (optional)").foregroundStyle(AppTheme.muted))

                Section {
                    Button("Delete Project", role: .destructive) { showingDeleteConfirmation = true }
                }
            }
            .navigationTitle("Edit Project")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !(Decimal(string: totalText).map { $0 > 0 } ?? false))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Delete Project?", isPresented: $showingDeleteConfirmation) {
                Button("Delete", role: .destructive) { deleteProject() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This also deletes all its installments and reimbursements. This can't be undone.")
            }
        }
    }

    private func save() {
        guard let total = Decimal(string: totalText), total > 0 else { return }
        project.name = name.trimmingCharacters(in: .whitespaces)
        project.clientName = clientName.trimmingCharacters(in: .whitespaces).isEmpty ? nil : clientName
        project.totalAmount = total
        project.notes = notes.isEmpty ? nil : notes
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to save edited project: \(error)")
        }
        dismiss()
    }

    private func deleteProject() {
        modelContext.delete(project)
        do {
            try modelContext.save()
        } catch {
            print("MoneyIQ: failed to delete project: \(error)")
        }
        dismiss()
        onDeleted()
    }
}
