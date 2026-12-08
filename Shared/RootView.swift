import SwiftUI
import UserNotifications
@preconcurrency import ActivityKit
import MoneyIQCore

struct RootView: View {
    let currencyCode: String

    var body: some View {
        MainTabView(currencyCode: currencyCode)
            .task {
                await retireLegacyFeatures()
            }
    }

    private func retireLegacyFeatures() async {
        let defaults = UserDefaults.standard
        let cleanupKey = "com.moneyiq.retiredPersonalFinanceFeatures"
        guard !defaults.bool(forKey: cleanupKey) else { return }

        let notifications = UNUserNotificationCenter.current()
        notifications.removeAllPendingNotificationRequests()
        notifications.removeAllDeliveredNotifications()

        for activity in Activity<BudgetActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        defaults.set(true, forKey: cleanupKey)
    }
}
