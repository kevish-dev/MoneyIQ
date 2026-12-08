import SwiftUI
import SwiftData
import MoneyIQCore

struct LedgerContactDetailView: View {
    @Bindable var contact: LedgerContact
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingAddEntry = false
    @State private var settlementDraft: SettlementDraft?
    @State private var editingEntry: LedgerEntry?
    @State private var showingRename = false
    @State private var showingDeleteContact = false
    @State private var deletingEntry: LedgerEntry?
    @State private var saveError: String?
    @State private var searchText = ""
    @State private var isSearchExpanded = false
    @FocusState private var isSearchFocused: Bool
    @State private var sortOption: EntrySortOption = .dateDescending
    @State private var directionFilter: EntryDirectionFilter = .all

    private enum EntrySortOption: String, CaseIterable, Identifiable {
        case dateDescending = "Newest first"
        case dateAscending = "Oldest first"
        case amountDescending = "Amount: high to low"
        case amountAscending = "Amount: low to high"
        var id: String { rawValue }
    }

    private enum EntryDirectionFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case iPaid = "I paid"
        case theyPaid = "They paid"
        case settlementsOnly = "Settlements"
        var id: String { rawValue }
    }

    private var displayedEntries: [LedgerEntry] {
        var result = contact.entries
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            result = result.filter { $0.note?.localizedCaseInsensitiveContains(query) == true }
        }
        switch directionFilter {
        case .all: break
        case .iPaid: result = result.filter { $0.direction == .iPaid }
        case .theyPaid: result = result.filter { $0.direction == .theyPaid }
        case .settlementsOnly: result = result.filter(\.isSettlement)
        }
        switch sortOption {
        case .dateDescending: result.sort { $0.date > $1.date }
        case .dateAscending: result.sort { $0.date < $1.date }
        case .amountDescending: result.sort { $0.amount > $1.amount }
        case .amountAscending: result.sort { $0.amount < $1.amount }
        }
        return result
    }

    private var net: Decimal { LedgerEngine.netBalance(for: contact.entries) }
    private var settlementSuggestion: (amount: Decimal, direction: LedgerDirection)? {
        LedgerEngine.settlementSuggestion(for: contact.entries)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                personHeading
                balanceHero
                quickActions
                historySection
            }
            .dashboardInsets()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(SplitDesign.paper.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: AppTheme.trailingToolbarPlacement) {
                Menu {
                    Button { showingRename = true } label: {
                        Label("Rename person", systemImage: "pencil")
                    }
                    Button(role: .destructive) { showingDeleteContact = true } label: {
                        Label("Delete person", systemImage: "trash")
                    }
                } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Person options")
            }
        }
        .sheet(isPresented: $showingAddEntry) {
            LedgerEntryEditorView(contact: contact, currencyCode: currencyCode)
        }
        .sheet(item: $settlementDraft) { draft in
            LedgerEntryEditorView(
                contact: contact,
                currencyCode: currencyCode,
                prefillAmount: draft.amount,
                prefillDirection: draft.direction,
                startsAsSettlement: true
            )
        }
        .sheet(item: $editingEntry) { entry in
            LedgerEntryEditorView(contact: contact, currencyCode: currencyCode, entry: entry)
        }
        .sheet(isPresented: $showingRename) { RenameContactView(contact: contact) }
        .alert("Delete entry?", isPresented: Binding(
            get: { deletingEntry != nil }, set: { if !$0 { deletingEntry = nil } }
        ), presenting: deletingEntry) { entry in
            Button("Delete", role: .destructive) { delete(entry) }
            Button("Cancel", role: .cancel) { deletingEntry = nil }
        } message: { _ in
            Text("This changes the balance and cannot be undone.")
        }
        .alert("Delete \(contact.name)?", isPresented: $showingDeleteContact) {
            Button("Delete", role: .destructive) { deleteContact() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also deletes the entire history with them. This can't be undone.")
        }
        .alert("Couldn't save", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: { Text(saveError ?? "Please try again.") }
    }

    private var personHeading: some View {
        Text(contact.name)
            .font(.largeTitle.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search notes", text: $searchText)
                .focused($isSearchFocused)
                .textInputAutocapitalization(.never)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 48)
        .glassEffect(.regular, in: .capsule)
        .onAppear { isSearchFocused = true }
    }

    private var balanceHero: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(net > 0 ? "Owed to you" : net < 0 ? "You owe" : "Current balance")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if net == 0 {
                Text("Settled up").font(.title2.weight(.semibold))
            } else {
                Text(abs(net), format: .currency(code: currencyCode))
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .summaryGlass()
        .accessibilityElement(children: .combine)
    }

    private var quickActions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 8))

        return layout {
            if let suggestion = settlementSuggestion {
                Button {
                    settlementDraft = SettlementDraft(amount: suggestion.amount, direction: suggestion.direction)
                } label: {
                    Label("Settle up", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryGlassButtonStyle())
                .accessibilityIdentifier("split.settleUp")
                addEntryButton.buttonStyle(.glass)
            } else {
                addEntryButton.buttonStyle(PrimaryGlassButtonStyle())
            }
        }
        .controlSize(.large)
    }

    private var addEntryButton: some View {
        Button { showingAddEntry = true } label: {
            Label("Add entry", systemImage: "plus")
                .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("split.addEntry")
    }

    private var historySection: some View {
        let rows = displayedEntries
        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("History").dashboardSectionTitle()
                Spacer()
                if !contact.entries.isEmpty { historyControls }
            }

            if isSearchExpanded { searchField }

            if contact.entries.isEmpty {
                DashboardEmptyState(title: "No entries yet", message: "Record what either of you paid to update the balance.")
            } else if rows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No matching entries")
                        .font(.subheadline.weight(.semibold))
                    Text("Try another note or direction filter.")
                        .font(.caption)
                        .foregroundStyle(SplitDesign.muted)
                    Button("Show all history") {
                        searchText = ""
                        directionFilter = .all
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { entry in
                        if entry.id != rows.first?.id {
                            Divider()
                        }
                        Button { editingEntry = entry } label: {
                            EntryRow(entry: entry, currencyCode: currencyCode)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens entry for editing")
                        .contextMenu {
                            Button { editingEntry = entry } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            Button(role: .destructive) { deletingEntry = entry } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    private var historyControls: some View {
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
            .accessibilityLabel(isSearchExpanded ? "Close search" : "Search history")

            Menu {
                Picker("Direction", selection: $directionFilter) {
                    ForEach(EntryDirectionFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                Picker("Sort", selection: $sortOption) {
                    ForEach(EntrySortOption.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
            } label: {
                DashboardControlIcon(symbol: directionFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
            }
            .accessibilityLabel("Sort and filter history")
            .accessibilityValue(directionFilter == .all ? "" : directionFilter.rawValue)
        }
        .buttonStyle(.plain)
    }

    private func delete(_ entry: LedgerEntry) {
        entry.contact?.markActivity()
        modelContext.delete(entry)
        do { try modelContext.save() }
        catch { saveError = error.localizedDescription }
        deletingEntry = nil
    }

    private func deleteContact() {
        modelContext.delete(contact)
        do { try modelContext.save(); dismiss() }
        catch { saveError = error.localizedDescription }
    }
}

private struct SettlementDraft: Identifiable {
    let id = UUID()
    let amount: Decimal
    let direction: LedgerDirection
}

private struct EntryRow: View {
    let entry: LedgerEntry
    let currencyCode: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var direction: String {
        entry.direction == .iPaid ? "You paid" : "They paid"
    }

    var body: some View {
        let title = entry.note.flatMap { $0.isEmpty ? nil : $0 } ?? (entry.isSettlement ? "Settlement" : direction)
        let date = entry.date.formatted(.dateTime.month(.abbreviated).day().year())
        let detail = entry.isSettlement && title != "Settlement" ? "Settlement · \(date)" : date
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

        HStack(spacing: 12) {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.medium)).lineLimit(2)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text((entry.direction == .iPaid ? "+" : "−") + entry.amount.formatted(.currency(code: currencyCode)))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .accessibilityLabel("\(direction) \(entry.amount.formatted(.currency(code: currencyCode)))")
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

private struct LedgerEntryEditorView: View {
    let contact: LedgerContact
    let currencyCode: String
    let entry: LedgerEntry?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String
    @State private var direction: LedgerDirection
    @State private var note: String
    @State private var date: Date
    @State private var isSettlement: Bool
    @State private var showingDetails = false
    @State private var saveError: String?

    init(
        contact: LedgerContact,
        currencyCode: String,
        entry: LedgerEntry? = nil,
        prefillAmount: Decimal? = nil,
        prefillDirection: LedgerDirection? = nil,
        startsAsSettlement: Bool = false
    ) {
        self.contact = contact
        self.currencyCode = currencyCode
        self.entry = entry
        _amountText = State(initialValue: (entry?.amount ?? prefillAmount).map { NSDecimalNumber(decimal: $0).stringValue } ?? "")
        _direction = State(initialValue: entry?.direction ?? prefillDirection ?? .iPaid)
        _note = State(initialValue: entry?.note ?? "")
        _date = State(initialValue: entry?.date ?? .now)
        _isSettlement = State(initialValue: entry?.isSettlement ?? startsAsSettlement)
    }

    private var amount: Decimal? {
        guard let value = Decimal(string: amountText), value > 0 else { return nil }
        return value
    }

    private var projectedBalance: Decimal? {
        guard let amount else { return nil }
        let before = LedgerEngine.netBalance(for: contact.entries) - (entry?.signedAmount ?? 0)
        return before + (direction == .iPaid ? amount : -amount)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(currencyCode) {
                        TextField("0.00", text: $amountText)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .accessibilityLabel("Amount")
                    }
                    Picker("Paid by", selection: $direction) {
                        Text("You").tag(LedgerDirection.iPaid)
                        Text(contact.name).tag(LedgerDirection.theyPaid)
                    }
                } header: {
                    Text("Amount")
                } footer: {
                    if let projectedBalance {
                        if projectedBalance == 0 {
                            Text("After saving: settled up")
                        } else {
                            Text("After saving: \(SplitDesign.balanceDescription(projectedBalance, name: contact.name)) \(SplitDesign.money(abs(projectedBalance), code: currencyCode))")
                        }
                    }
                }

                Section {
                    DisclosureGroup("Entry details", isExpanded: $showingDetails) {
                        TextField("Note", text: $note, axis: .vertical)
                        DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                        Toggle("Settlement", isOn: $isSettlement)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(entry == nil ? (isSettlement ? "Settle up" : "Add entry") : "Edit entry")
            .compactFormLayout()
            .listSectionSpacing(22)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(amount == nil)
                }
            }
            .alert("Couldn't save entry", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: { Text(saveError ?? "Please try again.") }
        }
    }

    private func save() {
        guard let amount else { return }
        if let entry {
            entry.amount = amount
            entry.direction = direction
            entry.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note.trimmingCharacters(in: .whitespacesAndNewlines)
            entry.date = date
            entry.isSettlement = isSettlement
        } else {
            let newEntry = LedgerEntry(
                amount: amount,
                direction: direction,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note.trimmingCharacters(in: .whitespacesAndNewlines),
                date: date,
                isSettlement: isSettlement,
                contact: contact
            )
            modelContext.insert(newEntry)
        }
        contact.markActivity()
        do { try modelContext.save(); dismiss() }
        catch { saveError = error.localizedDescription }
    }
}

struct RenameContactView: View {
    @Bindable var contact: LedgerContact

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var saveError: String?

    init(contact: LedgerContact) {
        self.contact = contact
        _name = State(initialValue: contact.name)
    }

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
            .navigationTitle("Rename person")
            .compactFormLayout()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(trimmedName.isEmpty)
                }
            }
            .alert("Couldn't rename person", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: { Text(saveError ?? "Please try again.") }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        contact.name = trimmedName
        do { try modelContext.save(); dismiss() }
        catch { saveError = error.localizedDescription }
    }
}
