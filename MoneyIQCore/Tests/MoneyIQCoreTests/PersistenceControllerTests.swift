import Foundation
import SwiftData
import Testing
@testable import MoneyIQCore

@MainActor
struct PersistenceControllerTests {
    @Test func keepsCurrencyFromLegacyAccountAcrossLaunches() throws {
        let container = PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        let account = UserAccount(email: "first@example.test", preferredCurrencyCode: "INR")
        context.insert(account)
        context.insert(UserAccount(email: "other@example.test", preferredCurrencyCode: "EUR"))
        try context.save()

        let domain = "com.moneyiq.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(account.id.uuidString, forKey: "com.moneyiq.currentAccountID")

        #expect(PersistenceController.localCurrencyCode(in: context, defaults: defaults) == "INR")
        defaults.removeObject(forKey: "com.moneyiq.currentAccountID")
        #expect(PersistenceController.localCurrencyCode(in: context, defaults: defaults) == "INR")
    }

    @Test func recoversCurrencyForSignedOutInstallation() throws {
        let container = PersistenceController.makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(UserAccount(email: "local@example.test", preferredCurrencyCode: "GBP"))
        try context.save()

        let domain = "com.moneyiq.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }

        #expect(PersistenceController.localCurrencyCode(in: context, defaults: defaults) == "GBP")
    }
}
