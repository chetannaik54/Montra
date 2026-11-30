import Foundation
import Observation

@MainActor
@Observable
final class OnboardingViewModel {
    enum Step: Int, CaseIterable { case welcome, currency, security, account }

    private let store: MontraStore
    private(set) var step: Step = .welcome
    var currencyCode: String
    var accountForm: AccountFormViewModel
    var errorMessage: String?

    init(store: MontraStore) {
        self.store = store
        self.currencyCode = store.currencyCode
        self.accountForm = AccountFormViewModel(store: store)
    }

    var isLastStep: Bool { step == Step.allCases.last }
    var progress: Int { step.rawValue + 1 }
    var stepCount: Int { Step.allCases.count }

    func next() {
        guard !isLastStep else { return }
        if step == .currency, !applyCurrency() { return }
        step = Step(rawValue: step.rawValue + 1) ?? step
    }

    func back() {
        guard step.rawValue > 0 else { return }
        step = Step(rawValue: step.rawValue - 1) ?? step
    }

    /// Persists the chosen currency (must happen before the first account is created).
    @discardableResult
    func applyCurrency() -> Bool {
        store.settings().currencyCode = currencyCode
        do { try store.save(); return true }
        catch { errorMessage = error.localizedDescription; return false }
    }

    var hasAccountInput: Bool {
        !accountForm.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Creates the optional first account (only if a name was entered) and returns true when
    /// onboarding may be marked complete. Invalid input keeps the user on the step.
    func finish() -> Bool {
        guard applyCurrency() else { return false }
        if hasAccountInput, !accountForm.save() {
            errorMessage = accountForm.errorMessage
            return false
        }
        return true
    }
}
