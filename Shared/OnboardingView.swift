import SwiftUI
import SwiftData
import MoneyIQCore

struct OnboardingView: View {
    @Bindable var account: UserAccount
    @Environment(\.modelContext) private var modelContext

    @State private var firstName: String = ""
    @State private var lastName: String = ""
    @State private var mobileNumber: String = ""
    @State private var age: String = ""
    @State private var monthlyIncome: String = ""

    var body: some View {
        NavigationStack {
            Form {
                requiredFields
                optionalFields
            }
            .compactFormLayout()
            .navigationTitle("Set up your profile")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .disabled(firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  lastName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onAppear {
            firstName = account.firstName
            lastName = account.lastName
            mobileNumber = account.mobileNumber ?? ""
            age = account.age.map(String.init) ?? ""
            monthlyIncome = account.monthlyIncome?.formatted(.number.grouping(.never)) ?? ""
        }
    }

    private var requiredFields: some View {
        Section("Name") {
            TextField("First name", text: $firstName)
                .textContentType(.givenName)
            TextField("Last name", text: $lastName)
                .textContentType(.familyName)
        }
    }

    private var optionalFields: some View {
        Section("Optional details") {
            TextField("Monthly income", text: $monthlyIncome)
                .keyboardType(.decimalPad)
            TextField("Mobile number", text: $mobileNumber)
                .textContentType(.telephoneNumber)
                .keyboardType(.phonePad)
            TextField("Age", text: $age)
                .keyboardType(.numberPad)
        }
    }

    private func save() {
        account.firstName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        account.lastName = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        account.mobileNumber = mobileNumber.isEmpty ? nil : mobileNumber
        account.age = Int(age)
        account.monthlyIncome = Decimal(string: monthlyIncome, locale: .current)
        try? modelContext.save()
    }
}
