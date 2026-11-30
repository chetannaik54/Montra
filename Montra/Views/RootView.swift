import SwiftUI

struct RootView: View {
    let env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if env.needsOnboarding {
                OnboardingView(env: env)
            } else {
            TabView {
                DashboardView(env: env)
                    .tabItem { Label("Dashboard", systemImage: "square.grid.2x2.fill") }
                TransactionsView(env: env)
                    .tabItem { Label("Transactions", systemImage: "list.bullet.rectangle.fill") }
                BudgetsView(env: env)
                    .tabItem { Label("Budgets", systemImage: "chart.pie.fill") }
                ReportsView(env: env)
                    .tabItem { Label("Reports", systemImage: "chart.bar.xaxis") }
                MoreView(env: env)
                    .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }
            }
            .accessibilityHidden(env.lock.isLocked)
            }

            if env.lock.isLocked {
                LockView(lock: env.lock)
            } else if scenePhase != .active && env.lock.isEnabled {
                PrivacyShield()   // hides balances in the app switcher
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: env.lock.lockIfEnabled()
            case .active: Task { await env.lock.unlock() }
            default: break
            }
        }
        .task { await env.lock.unlock() }
    }
}

struct PrivacyShield: View {
    var body: some View {
        Rectangle().fill(.background).ignoresSafeArea()
            .overlay(Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary))
            .accessibilityHidden(true)
    }
}

struct LockView: View {
    let lock: AppLockService
    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill").font(.system(size: 48)).foregroundStyle(.tint)
                Text("Montra is locked").font(.title2.bold())
                if let err = lock.lastError {
                    Text(err).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("Unlock with \(lock.biometryName)", systemImage: "faceid")
                        .frame(maxWidth: 280)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("unlockButton")
            }
            .padding()
        }
    }
}

struct MoreView: View {
    let env: AppEnvironment
    var body: some View {
        NavigationStack {
            List {
                NavigationLink { AccountsView(env: env) } label: { Label("Accounts", systemImage: "creditcard.fill") }
                    .accessibilityIdentifier("accountsLink")
                NavigationLink { CategoriesView(env: env) } label: { Label("Categories", systemImage: "tag.fill") }
                    .accessibilityIdentifier("categoriesLink")
                NavigationLink { SettingsView(env: env) } label: { Label("Settings", systemImage: "gearshape.fill") }
                    .accessibilityIdentifier("settingsLink")
            }
            .navigationTitle("More")
        }
    }
}
