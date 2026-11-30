import SwiftUI

struct OnboardingView: View {
    let env: AppEnvironment
    @State private var vm: OnboardingViewModel
    @State private var lockBusy = false

    init(env: AppEnvironment) {
        self.env = env
        _vm = State(initialValue: OnboardingViewModel(store: env.store))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch vm.step {
                    case .welcome: welcome
                    case .currency: currency
                    case .security: security
                    case .account: account
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            footer
        }
        .background(Color(.systemBackground))
        .errorAlert($vm.errorMessage)
        .animation(.default, value: vm.step)
    }

    // MARK: Steps

    private func header(_ icon: String, _ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon).font(.system(size: 44)).foregroundStyle(.tint).accessibilityHidden(true)
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(subtitle).font(.body).foregroundStyle(.secondary)
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 24) {
            header("wallet.pass.fill", "Welcome to Montra",
                   "Track your money, budgets and spending. Everything is stored privately on this iPhone and works without internet.")
            VStack(alignment: .leading, spacing: 16) {
                point("lock.shield.fill", "Private by design", "No account, no cloud, no tracking.")
                point("airplane", "Works offline", "Every feature works in airplane mode.")
                point("square.and.arrow.up.fill", "You own your data", "Create encrypted backups any time.")
            }
        }
    }

    private func point(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(.tint).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading) { Text(title).font(.headline); Text(detail).font(.subheadline).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    private var currency: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("dollarsign.circle.fill", "Choose your currency",
                   "Used for all balances and budgets. You can change it later in Settings.")
            ForEach(CurrencyOptions.list(including: vm.currencyCode), id: \.self) { code in
                Button { vm.currencyCode = code } label: {
                    HStack {
                        Text(code).font(.headline).monospaced()
                        Text(Locale.current.localizedString(forCurrencyCode: code) ?? code).foregroundStyle(.secondary)
                        Spacer()
                        if vm.currencyCode == code { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                    }
                    .padding().frame(minHeight: 44)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("currency-\(code)")
                .accessibilityAddTraits(vm.currencyCode == code ? .isSelected : [])
            }
        }
    }

    private var security: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("faceid", "Protect your data",
                   "Require \(env.lock.biometryName) to open Montra. It falls back to your device passcode, and you can change this later.")
            if env.lock.isEnabled {
                Label("\(env.lock.biometryName) lock is on", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    .accessibilityIdentifier("lockEnabledLabel")
            } else {
                Button {
                    Task { lockBusy = true; await env.lock.setEnabled(true); lockBusy = false }
                } label: {
                    Label("Enable \(env.lock.biometryName)", systemImage: "faceid").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(lockBusy)
                .accessibilityIdentifier("onboardingEnableLock")
            }
            if let err = env.lock.lastError { Text(err).font(.footnote).foregroundStyle(.red) }
        }
    }

    private var account: some View {
        VStack(alignment: .leading, spacing: 16) {
            header("creditcard.fill", "Add your first account",
                   "A bank account, cash or wallet. You can skip this and add accounts later.")
            VStack(spacing: 12) {
                TextField("Account name (e.g. Checking)", text: $vm.accountForm.name)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("onboardingAccountName")
                Picker("Type", selection: $vm.accountForm.type) {
                    ForEach(AccountType.allCases) { Text($0.title).tag($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Text(vm.currencyCode).foregroundStyle(.secondary)
                    TextField("Current balance", text: $vm.accountForm.balanceText)
                        .keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("onboardingAccountBalance")
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(1...vm.stepCount, id: \.self) { i in
                    Capsule().fill(i <= vm.progress ? Color.accentColor : Color.secondary.opacity(0.3)).frame(height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(vm.progress) of \(vm.stepCount)")

            if vm.isLastStep {
                Button {
                    if vm.finish() { env.completeOnboarding() }
                } label: {
                    Text(vm.hasAccountInput ? "Create Account & Start" : "Skip & Start").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("onboardingFinish")
            } else {
                Button { vm.next() } label: {
                    Text(vm.step == .welcome ? "Get Started" : (vm.step == .security && !env.lock.isEnabled ? "Not Now" : "Continue"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("onboardingNext")
            }
            if vm.step != .welcome {
                Button("Back") { vm.back() }.accessibilityIdentifier("onboardingBack")
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(.bar)
    }
}
