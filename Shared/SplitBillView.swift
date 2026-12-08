import SwiftUI
import SwiftData
import MoneyIQCore

/// The payer keeps one share; each selected person gets a ledger entry for
/// the exact amount they owe. The preview uses the same split as save().
struct SplitBillView: View {
    let currencyCode: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerContact.createdAt, order: .reverse) private var contacts: [LedgerContact]

    @FocusState private var editingTotal: Bool
    @State private var totalText = ""
    @State private var note = ""
    @State private var date = Date.now
    @State private var selectedContactIDs: Set<PersistentIdentifier> = []
    @State private var showingAddPerson = false
    @State private var showingDetails = false
    @State private var saveError: String?

    private var total: Decimal? {
        guard let value = try? Decimal(totalText, format: .number, lenient: false), value > 0 else { return nil }
        return value
    }

    private var selectedContacts: [LedgerContact] {
        contacts.filter { selectedContactIDs.contains($0.id) }
    }

    private var shares: [Decimal] {
        guard let total, !selectedContacts.isEmpty else { return [] }
        return LedgerEngine.splitEqually(total: total, participantCount: selectedContacts.count + 1)
    }

    private var canSave: Bool { total != nil && !selectedContacts.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(currencyCode) {
                        TextField("0.00", text: $totalText)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .keyboardType(.decimalPad)
                            .focused($editingTotal)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Bill total")
                            .accessibilityIdentifier("split.billTotal")
                    }
                    if let yourShare = shares.last {
                        LabeledContent("Your share") {
                            Text(yourShare, format: .currency(code: currencyCode))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                    }
                } header: {
                    Text("Bill total")
                }

                peopleSection

                Section {
                    DisclosureGroup("Note and date", isExpanded: $showingDetails) {
                        TextField("Note", text: $note, axis: .vertical)
                            .textInputAutocapitalization(.sentences)
                        DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Split a bill")
            .compactFormLayout()
            .listSectionSpacing(22)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Record split", action: save)
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingAddPerson) {
                AddContactView { newContact in
                    selectedContactIDs.insert(newContact.id)
                }
            }
            .alert("Couldn't record split", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: { Text(saveError ?? "Please try again.") }
        }
    }

    private var peopleSection: some View {
        let sharesByPerson = Dictionary(uniqueKeysWithValues: zip(selectedContacts.map(\.id), shares))

        return Section {
            ForEach(contacts) { contact in
                participantRow(contact, share: sharesByPerson[contact.id])
            }
            Button { showingAddPerson = true } label: {
                Label("Add person", systemImage: "person.badge.plus")
                    .frame(minHeight: 32)
            }
        } header: {
            Text("Split with")
        } footer: {
            Text("The bill is split equally among you and the people you select.")
        }
    }

    private func participantRow(_ contact: LedgerContact, share: Decimal?) -> some View {
        let isSelected = selectedContactIDs.contains(contact.id)
        return Button { toggle(contact) } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .accessibilityHidden(true)
                Text(contact.name)
                Spacer(minLength: 4)
                if let share {
                    Text(share, format: .currency(code: currencyCode))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(.primary)
            .padding(.vertical, 5)
            .frame(minHeight: 38)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func toggle(_ contact: LedgerContact) {
        editingTotal = false
        if selectedContactIDs.contains(contact.id) { selectedContactIDs.remove(contact.id) }
        else { selectedContactIDs.insert(contact.id) }
    }

    private func save() {
        let people = selectedContacts
        let portions = shares
        guard total != nil, !people.isEmpty, portions.count == people.count + 1 else { return }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousActivity = people.map(\.lastActivityAt)
        let entries = zip(people, portions).map { contact, share in
            LedgerEntry(
                amount: share,
                direction: .iPaid,
                note: trimmedNote.isEmpty ? nil : trimmedNote,
                date: date,
                isSettlement: false,
                contact: contact
            )
        }
        for (contact, entry) in zip(people, entries) {
            modelContext.insert(entry)
            contact.markActivity()
        }
        do {
            try modelContext.save()
            dismiss()
        } catch {
            for entry in entries { modelContext.delete(entry) }
            for (contact, previousDate) in zip(people, previousActivity) { contact.lastActivityAt = previousDate }
            saveError = error.localizedDescription
        }
    }
}
