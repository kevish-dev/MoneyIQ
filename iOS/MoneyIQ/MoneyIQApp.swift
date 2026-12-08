import SwiftUI
import SwiftData
import MoneyIQCore

@main
struct MoneyIQApp: App {
    private let container: ModelContainer
    private let currencyCode: String

    init() {
        let container = PersistenceController.makeContainer()
        self.container = container
        currencyCode = PersistenceController.localCurrencyCode(in: container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            RootView(currencyCode: currencyCode)
        }
        .modelContainer(container)
    }
}
