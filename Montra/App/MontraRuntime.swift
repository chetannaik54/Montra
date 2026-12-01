import Foundation

/// One shared store per process, used by the app UI and by App Intents (which can run in the
/// background without any view). Only a *successfully opened* store is cached, so an intent that
/// ran while the phone was locked can retry later.
@MainActor
enum MontraRuntime {
    private static var cached: MontraStore?
    /// Tests inject an in-memory store here.
    static var override: (() throws -> MontraStore)?

    static func store() throws -> MontraStore {
        if let override { return try override() }
        if let cached { return cached }
        var inMemory = false
        #if DEBUG
        inMemory = ProcessInfo.processInfo.arguments.contains("-UITesting")
        #endif
        let store = MontraStore(container: try StoreBootstrap.makeContainer(inMemory: inMemory))
        try store.bootstrap()
        cached = store
        return store
    }
}
