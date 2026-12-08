# MoneyIQ

MoneyIQ is a local SwiftUI app for iPhone and iPad running iOS 26 or later. It opens directly to Split and works offline without an account.

- **Split** tracks shared bills, what people owe each other, and settlements. Add people, split a bill equally, or record and edit individual entries.
- **Projects** tracks freelance quotes, client payments, due dates, and reimbursements. Record payments in installments and mark costs as recovered.

Existing Split and Projects records stay in the same SwiftData store when you update the app. The update carries over the former account's currency when it can identify it. New installations use the device's currency. Saved projects retain their own currency.

Generate the project and open it in Xcode:

```sh
xcodegen generate
open MoneyIQ.xcodeproj
```

Run the `MoneyIQ-iOS` scheme on an iOS simulator or a signed device. Run the active core tests with:

```sh
cd MoneyIQCore
xcrun --sdk macosx swift test
```

The [original finance app PRD](finance-app-prd.md) describes the previous product. Its screen and extension sources are outside the current app target. Legacy data models remain in the store schema for upgrade compatibility.
