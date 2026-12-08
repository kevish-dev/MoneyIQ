import SwiftUI

struct MainTabView: View {
    let currencyCode: String

    var body: some View {
        TabView {
            Tab("Split", systemImage: "person.2.fill") {
                LedgerView(currencyCode: currencyCode)
            }
            Tab("Projects", systemImage: "briefcase.fill") {
                ProjectsView(currencyCode: currencyCode)
            }
        }
        .tint(.primary)
    }
}
