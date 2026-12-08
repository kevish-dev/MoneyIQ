import SwiftUI
import SwiftData
import MoneyIQCore

struct LedgerView: View {
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \LedgerContact.createdAt, order: .reverse) private var contacts: [LedgerContact]

    @State private var showingAddContact = false
    @State private var showingSplitBill = false
    @State private var renamingContact: LedgerContact?
    @State private var contactsPendingDelete: [LedgerContact]?
    @State private var searchText = ""
    @State private var isSearchExpanded = false
    @FocusState private var isSearchFocused: Bool
    @State private var sortOption: ContactSortOption = .recentlyUpdated
    @State private var balanceFilter: BalanceFilter = .all

    private enum ContactSortOption: String, CaseIterable, Identifiable {
        case recentlyUpdated = "Recently updated"
        case recentlyAdded = "Recently added"
        case nameAscending = "Name: A to Z"
        case nameDescending = "Name: Z to A"
        case balanceDescending = "Balance: owed to you first"
        case balanceAscending = "Balance: you owe first"

        var id: String { rawValue }
    }

    private enum BalanceFilter: String, CaseIterable, Identifiable {
        case all = "Everyone"
        case theyOweYou = "Owes you"
        case youOweThem = "You owe"
        case settled = "Settled"

        var id: String { rawValue }
    }

    private var displayedContacts: [LedgerContact] {
        var result = contacts
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(query) }
        }
        if balanceFilter != .all {
            result = result.filter { contact in
                switch (balanceFilter, LedgerEngine.balanceState(for: contact.entries)) {
                case (.theyOweYou, .theyOweYou), (.youOweThem, .youOweThem), (.settled, .settled): true
                default: false
                }
            }
        }
        switch sortOption {
        case .recentlyUpdated:
            result.sort { LedgerEngine.lastActivity(for: $0) > LedgerEngine.lastActivity(for: $1) }
        case .recentlyAdded:
            result.sort { $0.createdAt > $1.createdAt }
        case .nameAscending:
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameDescending:
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        case .balanceDescending:
            result.sort { LedgerEngine.netBalance(for: $0.entries) > LedgerEngine.netBalance(for: $1.entries) }
        case .balanceAscending:
            result.sort { LedgerEngine.netBalance(for: $0.entries) < LedgerEngine.netBalance(for: $1.entries) }
        }
        return result
    }

    private var overallSummary: (owedToYou: Decimal, youOwe: Decimal) {
        var owedToYou = Decimal(0)
        var youOwe = Decimal(0)
        for contact in contacts {
            let net = LedgerEngine.netBalance(for: contact.entries)
            if net > 0 { owedToYou += net }
            if net < 0 { youOwe -= net }
        }
        return (owedToYou, youOwe)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    DashboardHeading(title: "Split")
                    if !contacts.isEmpty { summaryHeader }
                    quickActions
                    peopleSection
                }
                .dashboardInsets()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppTheme.pageGradient.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                DashboardToolbar()
            }
            .sheet(isPresented: $showingAddContact) { AddContactView() }
            .sheet(isPresented: $showingSplitBill) { SplitBillView(currencyCode: currencyCode) }
            .sheet(item: $renamingContact) { contact in RenameContactView(contact: contact) }
            .alert(
                "Delete \(contactsPendingDelete?.count == 1 ? (contactsPendingDelete?.first?.name ?? "Person") : "\(contactsPendingDelete?.count ?? 0) People")?",
                isPresented: Binding(
                    get: { contactsPendingDelete != nil },
                    set: { if !$0 { contactsPendingDelete = nil } }
                )
            ) {
                Button("Delete", role: .destructive) {
                    for contact in contactsPendingDelete ?? [] { deleteContact(contact) }
                    contactsPendingDelete = nil
                }
                Button("Cancel", role: .cancel) { contactsPendingDelete = nil }
            } message: {
                Text("This also deletes the entire history with them. This can't be undone.")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search people", text: $searchText)
                .focused($isSearchFocused)
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("split.peopleSearch")
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 48)
        .glassEffect(.regular, in: .capsule)
        .onAppear { isSearchFocused = true }
    }

    private var summaryHeader: some View {
        let summary = overallSummary
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))

        return layout {
            summaryAmount("Owed to you", amount: summary.owedToYou)
                .frame(maxWidth: .infinity, alignment: .leading)
            summaryAmount("You owe", amount: summary.youOwe)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .summaryGlass()
    }

    private func summaryAmount(_ title: LocalizedStringKey, amount: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(SplitDesign.money(amount, code: currencyCode))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }

    private var quickActions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))

        return layout {
            Button { showingSplitBill = true } label: {
                Label("Split a bill", systemImage: "person.2")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryGlassButtonStyle())
            .accessibilityIdentifier("split.splitBill")

            Button { showingAddContact = true } label: {
                Label("Add person", systemImage: "person.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("split.addPerson")
        }
        .controlSize(.large)
    }

    private var peopleControls: some View {
        HStack(spacing: 8) {
            Button {
                isSearchExpanded.toggle()
                if !isSearchExpanded {
                    isSearchFocused = false
                    searchText = ""
                }
            } label: {
                DashboardControlIcon(symbol: isSearchExpanded ? "xmark" : "magnifyingglass")
            }
            .accessibilityLabel(isSearchExpanded ? "Close search" : "Search people")

            Menu {
                Picker("Balance", selection: $balanceFilter) {
                    ForEach(BalanceFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                Picker("Sort", selection: $sortOption) {
                    ForEach(ContactSortOption.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
            } label: {
                DashboardControlIcon(symbol: balanceFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
            }
            .accessibilityLabel("Sort and filter people")
            .accessibilityValue(balanceFilter == .all ? "" : balanceFilter.rawValue)
        }
        .buttonStyle(.plain)
    }

    private var peopleSection: some View {
        let rows = displayedContacts
        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("People").dashboardSectionTitle()
                Spacer()
                if !contacts.isEmpty { peopleControls }
            }

            if isSearchExpanded { searchField }

            if contacts.isEmpty {
                emptyState
            } else if rows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No matching people")
                        .font(.subheadline.weight(.semibold))
                    Text("Try another search or balance filter.")
                        .font(.caption)
                        .foregroundStyle(SplitDesign.muted)
                    Button("Show everyone") {
                        searchText = ""
                        balanceFilter = .all
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { contact in
                        if contact.id != rows.first?.id {
                            Divider().padding(.leading, 56)
                        }
                        NavigationLink {
                            LedgerContactDetailView(contact: contact, currencyCode: currencyCode)
                        } label: {
                            ContactRow(contact: contact, currencyCode: currencyCode)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { renamingContact = contact } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) { contactsPendingDelete = [contact] } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        DashboardEmptyState(
            title: "No shared balances yet",
            message: "Add someone to track a balance, or split a bill to get started."
        )
    }

    private func deleteContact(_ contact: LedgerContact) {
        modelContext.delete(contact)
        do { try modelContext.save() }
        catch { print("MoneyIQ: failed to delete contact: \(error)") }
    }
}

private struct ContactRow: View {
    let contact: LedgerContact
    let currencyCode: String

    private var net: Decimal { LedgerEngine.netBalance(for: contact.entries) }

    var body: some View {
        HStack(spacing: 12) {
            SplitAvatar(name: contact.name, size: 45)
            VStack(alignment: .leading, spacing: 4) {
                Text(contact.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SplitDesign.ink)
                    .lineLimit(1)
                Text(net > 0 ? "Owes you" : net < 0 ? "You owe" : "Settled up")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if net == 0 {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            } else {
                Text(SplitDesign.money(abs(net), code: currencyCode))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(SplitDesign.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(net == 0 ? "\(contact.name), settled up"
            : net > 0 ? "\(contact.name) owes you \(SplitDesign.money(net, code: currencyCode))"
            : "You owe \(contact.name) \(SplitDesign.money(-net, code: currencyCode))")
    }
}

struct AddContactView: View {
    var onCreate: (LedgerContact) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saveError: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Full name", text: $name)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .onSubmit(save)
            }
            .navigationTitle("Add person")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save).disabled(trimmedName.isEmpty)
                }
            }
            .alert("Couldn't save person", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: { Text(saveError ?? "Please try again.") }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        let contact = LedgerContact(name: trimmedName)
        modelContext.insert(contact)
        do {
            try modelContext.save()
            onCreate(contact)
            dismiss()
        } catch {
            modelContext.delete(contact)
            saveError = error.localizedDescription
        }
    }
}
