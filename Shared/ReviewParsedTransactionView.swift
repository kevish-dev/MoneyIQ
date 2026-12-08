import SwiftUI
import SwiftData
import MoneyIQCore

/// Confirmation screen after OCR parsing — nothing from a screenshot import
/// is saved until the user reviews it here, since heuristic parsing is
/// never going to be 100% right.
struct ReviewParsedTransactionView: View {
    struct Draft {
        var amount: Decimal
        var date: Date
        var merchantName: String
        var note: String
        var category: ExpenseCategory?
        var isBillLike: Bool
    }

    let parsed: ParsedReceipt
    let categories: [ExpenseCategory]
    let onSave: (Draft) -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var amountText: String
    @State private var date: Date
    @State private var merchantName: String
    @State private var note = ""
    @State private var selectedCategory: ExpenseCategory?
    @State private var isBillLike: Bool
    @State private var categoryWasAutoSuggested = false

    init(parsed: ParsedReceipt, categories: [ExpenseCategory], onSave: @escaping (Draft) -> Void) {
        self.parsed = parsed
        self.categories = categories
        self.onSave = onSave
        _amountText = State(initialValue: parsed.amount.map { "\($0)" } ?? "")
        _date = State(initialValue: parsed.date ?? .now)
        _merchantName = State(initialValue: parsed.merchantName ?? "")
        _isBillLike = State(initialValue: parsed.looksLikeBill)
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Amount")
                    Spacer()
                    TextField("0.00", text: $amountText)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                }
                TextField("Merchant", text: $merchantName)
                DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                Picker("Category", selection: $selectedCategory) {
                    Text("None").tag(ExpenseCategory?.none)
                    ForEach(categories) { category in
                        Text(category.name).tag(ExpenseCategory?.some(category))
                    }
                }
                if categoryWasAutoSuggested {
                    Label("Suggested from past transactions at this merchant", systemImage: "wand.and.stars")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Check the amount, merchant and date before saving this expense.")
            }

            Section {
                DisclosureGroup("Bill and note") {
                    Toggle("Recurring bill", isOn: $isBillLike)
                    TextField("Optional note", text: $note, axis: .vertical)
                }
                if !parsed.rawText.isEmpty {
                    DisclosureGroup("Original text") {
                        Text(parsed.rawText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("Review expense")
        .compactFormLayout()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(Decimal(string: amountText) == nil)
            }
        }
        .task {
            guard !merchantName.isEmpty else { return }
            if let suggested = MerchantCategoryMapping.category(forMerchant: merchantName, context: modelContext) {
                selectedCategory = suggested
                categoryWasAutoSuggested = true
            }
        }
    }

    private func save() {
        guard let amount = Decimal(string: amountText) else { return }
        onSave(
            Draft(
                amount: amount,
                date: date,
                merchantName: merchantName,
                note: note,
                category: selectedCategory,
                isBillLike: isBillLike
            )
        )
    }
}
