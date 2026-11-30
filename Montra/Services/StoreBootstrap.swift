import Foundation
import SwiftData

enum StoreBootstrap {
    static var storeDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Montra", directoryHint: .isDirectory)
    }
    static var storeURL: URL { storeDirectory.appending(path: "Montra.store") }
    static var snapshotsDirectory: URL { storeDirectory.appending(path: "Snapshots", directoryHint: .isDirectory) }

    /// Opens the on-disk store (or an in-memory one for tests). Never deletes data on
    /// failure: the caller shows a recovery screen instead.
    static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        let schema = Schema(MontraSchemaV1.models)
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, migrationPlan: MontraMigrationPlan.self, configurations: [config])
        }
        let fm = FileManager.default
        try fm.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
        // Encrypt at rest whenever the device is locked.
        try? fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: storeDirectory.path)
        snapshotIfBuildChanged()
        let config = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, migrationPlan: MontraMigrationPlan.self, configurations: [config])
    }

    /// Copies the store files before the first launch of a new app build, so a bad
    /// migration is always recoverable. Keeps the 3 most recent snapshots.
    private static func snapshotIfBuildChanged() {
        let fm = FileManager.default
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let marker = "\(version)+\(build)"
        let key = "montra.lastLaunchedBuild"
        let previous = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(marker, forKey: key) }
        guard previous != marker, fm.fileExists(atPath: storeURL.path) else { return }

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let dir = snapshotsDirectory.appending(path: "pre-\(marker)-\(stamp)", directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] {
                let src = URL(fileURLWithPath: storeURL.path + suffix)
                if fm.fileExists(atPath: src.path) {
                    try fm.copyItem(at: src, to: dir.appending(path: src.lastPathComponent))
                }
            }
            let all = try fm.contentsOfDirectory(at: snapshotsDirectory, includingPropertiesForKeys: nil)
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for old in all.dropLast(3) { try? fm.removeItem(at: old) }
        } catch {
            // Snapshot is best-effort; never block launch.
        }
    }
}
