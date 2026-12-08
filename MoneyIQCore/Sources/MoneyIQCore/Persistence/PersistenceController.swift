import Foundation
import SwiftData

@MainActor
public enum PersistenceController {
    // Keep the existing schema and store configuration so an app update
    // opens the same records and preserves the retired features' data.
    public static let schema = Schema([
        UserAccount.self,
        LinkedIdentity.self,
        ExpenseCategory.self,
        ExpenseTransaction.self,
        Budget.self,
        ReminderItem.self,
        MerchantCategoryMapping.self,
        NetWorthAccount.self,
        SavingsGoal.self,
        SavingsContribution.self,
        LedgerContact.self,
        LedgerEntry.self,
        FreelanceProject.self,
        PaymentInstallment.self,
        ProjectReimbursement.self
    ])

    /// Split and Projects share the existing local-only store.
    public static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let configuration = ModelConfiguration(
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }

    /// Ledger entries have no currency field. Keep their original display currency
    /// for upgrades and pin it on first launch so a later locale change won't relabel them.
    public static func localCurrencyCode(in context: ModelContext, defaults: UserDefaults = .standard) -> String {
        let key = "com.moneyiq.localCurrencyCode"
        if let saved = defaults.string(forKey: key), !saved.isEmpty {
            return saved
        }

        let code = legacyCurrencyCode(in: context, defaults: defaults)
            ?? Locale.current.currency?.identifier
            ?? "USD"
        defaults.set(code, forKey: key)
        return code
    }

    private static func legacyCurrencyCode(in context: ModelContext, defaults: UserDefaults) -> String? {
        if let accountID = defaults.string(forKey: "com.moneyiq.currentAccountID").flatMap(UUID.init(uuidString:)),
           let account = try? context.fetch(FetchDescriptor<UserAccount>(predicate: #Predicate { $0.id == accountID })).first,
           !account.preferredCurrencyCode.isEmpty {
            return account.preferredCurrencyCode
        }

        // A signed-out installation can still have records. Reuse the old
        // currency if the saved accounts agree on one.
        let accounts = (try? context.fetch(FetchDescriptor<UserAccount>())) ?? []
        let codes = Set(accounts.map(\.preferredCurrencyCode).filter { !$0.isEmpty })
        return codes.count == 1 ? codes.first : nil
    }
}
