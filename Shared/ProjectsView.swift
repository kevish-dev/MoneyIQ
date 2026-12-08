import SwiftUI
import SwiftData
import MoneyIQCore

/// Freelance/client project tracking: a quoted total, received in a
/// flexible number of payment installments, plus a separate ledger of
/// expenses fronted for the project that the client owes back
/// ("reimbursements") — see `FreelanceProjectEngine`.
struct ProjectsView: View {
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FreelanceProject.createdAt, order: .reverse) private var projects: [FreelanceProject]

    @State private var showingAddProject = false
    @State private var projectsPendingDelete: [FreelanceProject]?

    private var activeProjects: [FreelanceProject] {
        projects.filter { FreelanceProjectEngine.progressFraction(totalAmount: $0.totalAmount, installments: $0.installments) < 1 }
    }

    private var nextPayment: PaymentInstallment? {
        projects.flatMap(\.installments)
            .filter { !$0.isReceived && $0.dueDate != nil && $0.project != nil }
            .min { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    private var outstandingInPreferredCurrency: Decimal {
        activeProjects.filter { $0.currencyCode == currencyCode }.reduce(0) {
            $0 + max(0, $1.totalAmount - FreelanceProjectEngine.totalReceived($1.installments))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    DashboardHeading(title: "Projects")
                    if !projects.isEmpty { outstandingSummary }
                    Button { showingAddProject = true } label: {
                        Label("New project", systemImage: "plus")
                    }
                    .buttonStyle(PrimaryGlassButtonStyle())
                    .controlSize(.large)
                    .accessibilityIdentifier("projects.new")

                    if projects.isEmpty {
                        DashboardEmptyState(title: "No projects yet", message: "Add a project to track client payments and reimbursements.")
                    } else {
                        if let nextPayment, let project = nextPayment.project {
                            nextPaymentLink(nextPayment, project: project)
                        }
                        let active = activeProjects
                        let activeIDs = Set(active.map(\.id))
                        let paid = projects.filter { !activeIDs.contains($0.id) }
                        if !active.isEmpty { projectSection("Active", projects: active) }
                        if !paid.isEmpty { projectSection("Paid in full", projects: paid) }
                    }
                }
                .dashboardInsets()
            }
            .background(AppTheme.pageGradient.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DashboardToolbar()
            }
            .sheet(isPresented: $showingAddProject) { AddProjectView(currencyCode: currencyCode) }
            .alert(
                "Delete \(projectsPendingDelete?.first?.name ?? "Project")?",
                isPresented: Binding(
                    get: { projectsPendingDelete != nil },
                    set: { if !$0 { projectsPendingDelete = nil } }
                )
            ) {
                Button("Delete", role: .destructive) {
                    for project in projectsPendingDelete ?? [] { modelContext.delete(project) }
                    try? modelContext.save()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This also deletes all its installments and reimbursements. This can't be undone.")
            }
        }
    }

    private var outstandingSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Project fees pending")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(outstandingInPreferredCurrency, format: .currency(code: currencyCode))
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
            Text("Across active projects in \(currencyCode)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .summaryGlass()
    }

    private func nextPaymentLink(_ installment: PaymentInstallment, project: FreelanceProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Next payment").dashboardSectionTitle()
            NavigationLink {
                ProjectDetailView(project: project)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    LabeledContent {
                        Text(installment.amount, format: .currency(code: project.currencyCode))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    } label: {
                        Text(installment.label)
                    }
                    .font(.subheadline.weight(.semibold))

                    Text(project.name).font(.subheadline).foregroundStyle(.secondary)
                    if let due = installment.dueDate {
                        Text(due < Calendar.current.startOfDay(for: .now)
                             ? "Overdue since \(due.formatted(date: .abbreviated, time: .omitted))"
                             : "Due \(due.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Divider()
        }
    }

    private func projectSection(_ title: LocalizedStringKey, projects: [FreelanceProject]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).dashboardSectionTitle()
            ForEach(projects) { project in
                if project.id != projects.first?.id { Divider() }
                projectLink(project)
            }
        }
    }

    private func projectLink(_ project: FreelanceProject) -> some View {
        NavigationLink {
            ProjectDetailView(project: project)
        } label: {
            ProjectRow(project: project)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) { projectsPendingDelete = [project] } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

}

private struct ProjectRow: View {
    let project: FreelanceProject

    private var currencyCode: String { project.currencyCode }
    private var progress: Double {
        FreelanceProjectEngine.progressFraction(totalAmount: project.totalAmount, installments: project.installments)
    }
    private var received: Decimal {
        FreelanceProjectEngine.totalReceived(project.installments)
    }
    private var outstandingReimbursements: Decimal {
        FreelanceProjectEngine.outstandingReimbursements(project.reimbursements)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name).font(.subheadline.weight(.medium))
                    if let clientName = project.clientName, !clientName.isEmpty {
                        Text(clientName).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(project.totalAmount, format: .currency(code: currencyCode))
                    .font(.subheadline.weight(.semibold))
            }
            ProgressView(value: progress)
                .tint(.primary)
                .accessibilityLabel("Payment progress")
            HStack {
                Text("\(received.formatted(.currency(code: currencyCode))) received")
                Spacer()
                if outstandingReimbursements > 0 {
                    Text("\(outstandingReimbursements.formatted(.currency(code: currencyCode))) to recover")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
    }
}

private struct AddProjectView: View {
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var clientName = ""
    @State private var totalText = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Project name (e.g. Website Redesign)", text: $name, prompt: Text("Project name (e.g. Website Redesign)").foregroundStyle(AppTheme.muted))
                TextField("Client name (optional)", text: $clientName, prompt: Text("Client name (optional)").foregroundStyle(AppTheme.muted))
                HStack {
                    Text("Total quoted")
                    Spacer()
                    TextField("0.00", text: $totalText, prompt: Text("0.00").foregroundStyle(AppTheme.muted))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                TextField("Notes (optional)", text: $notes, prompt: Text("Notes (optional)").foregroundStyle(AppTheme.muted))
            }
            .navigationTitle("New Project")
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
        }
    }

    private func save() {
        guard let total = Decimal(string: totalText), total > 0 else { return }
        let project = FreelanceProject(
            name: name.trimmingCharacters(in: .whitespaces),
            clientName: clientName.trimmingCharacters(in: .whitespaces).isEmpty ? nil : clientName,
            totalAmount: total,
            currencyCode: currencyCode,
            notes: notes.isEmpty ? nil : notes
        )
        modelContext.insert(project)
        try? modelContext.save()
        dismiss()
    }
}
