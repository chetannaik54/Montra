import SwiftUI
import SwiftData

@MainActor
@Observable
final class AppEnvironment {
    let store: MontraStore
    let lock: AppLockService
    private(set) var needsOnboarding: Bool

    init(store: MontraStore, lock: AppLockService) {
        self.store = store
        self.lock = lock
        self.needsOnboarding = !store.settings().hasCompletedOnboarding
    }

    func completeOnboarding() {
        store.settings().hasCompletedOnboarding = true
        try? store.save()
        needsOnboarding = false
    }

    /// Posts due recurring transactions (catch-up after the app was closed).
    func runScheduledWork() {
        if let n = try? RecurringService.processDue(context: store.context), n > 0 { try? store.save() }
        if SMSOutbox.drain(store: store) > 0 { try? store.save() }
    }

    func refreshReminders() async { await ReminderService().refresh(store: store) }

    /// Call after operations that replace settings (erase all).
    func refreshOnboarding() { needsOnboarding = !store.settings().hasCompletedOnboarding }
}

enum AppBootstrap {
    case ready(AppEnvironment)
    case failed(String)

    @MainActor
    static func load() -> AppBootstrap {
        let args = ProcessInfo.processInfo.arguments
        #if DEBUG
        let uiTesting = args.contains("-UITesting")
        #else
        let uiTesting = false
        #endif
        do {
            let store = try MontraRuntime.store()
            let settings = store.settings()
            #if DEBUG
            // UI tests skip onboarding unless they ask for it with -ShowOnboarding.
            if uiTesting && !args.contains("-ShowOnboarding") { settings.hasCompletedOnboarding = true; try store.save() }
            #endif
            if let report = try? IntegrityService.check(context: store.context), report.contains(where: \.isRepairable) {
                _ = try? IntegrityService.repair(context: store.context)
            }
            _ = try? RecurringService.processDue(context: store.context)
            SMSOutbox.drain(store: store)
            let lock = AppLockService(store: uiTesting ? InMemorySecureStore() : KeychainService(), forceDisabled: uiTesting)
            return .ready(AppEnvironment(store: store, lock: lock))
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

@main
struct MontraApp: App {
    @State private var bootstrap = AppBootstrap.load()

    var body: some Scene {
        WindowGroup {
            switch bootstrap {
            case .ready(let env):
                RootView(env: env)
            case .failed(let message):
                StoreErrorView(message: message)
            }
        }
    }
}

/// Shown if the database cannot be opened. Data is never deleted automatically.
struct StoreErrorView: View {
    let message: String
    var body: some View {
        ContentUnavailableView {
            Label("Can't open your data", systemImage: "exclamationmark.triangle.fill")
        } description: {
            Text("Montra could not open its database, and nothing was deleted or changed. Restart the app; if this persists, update Montra or restore from a backup.\n\n\(message)")
        }
    }
}
