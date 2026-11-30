import SwiftData

extension ModelContext {
    /// Deletes every instance one by one so relationship delete rules are honoured.
    /// (`delete(model:)` is a batch delete and fails on mandatory inverses.)
    func deleteAll<T: PersistentModel>(_ type: T.Type) throws {
        for object in try fetch(FetchDescriptor<T>()) { delete(object) }
    }
}
