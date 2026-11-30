import XCTest
@testable import Montra

@MainActor
final class SecurityTests: XCTestCase {
    func testInMemorySecureStoreBoolRoundTrip() throws {
        let s = InMemorySecureStore()
        XCTAssertFalse(s.bool(for: "k"))
        try s.setBool(true, for: "k")
        XCTAssertTrue(s.bool(for: "k"))
        s.remove("k")
        XCTAssertFalse(s.bool(for: "k"))
    }

    func testLockStartsLockedOnlyWhenEnabled() throws {
        let store = InMemorySecureStore()
        XCTAssertFalse(AppLockService(store: store).isLocked)
        try store.setBool(true, for: AppLockService.keychainKey)
        let lock = AppLockService(store: store)
        XCTAssertTrue(lock.isEnabled)
        XCTAssertTrue(lock.isLocked)
        XCTAssertFalse(AppLockService(store: store, forceDisabled: true).isLocked)
    }

    func testRealKeychainRoundTrip() throws {
        let kc = KeychainService(service: "com.montra.tests.\(UUID().uuidString)")
        do { try kc.setBool(true, for: "flag") }
        catch let e as KeychainError where e.status == errSecMissingEntitlement {
            throw XCTSkip("Keychain unavailable in unsigned simulator build (-34018); verify on a signed device build.")
        }
        XCTAssertTrue(kc.bool(for: "flag"))
        kc.remove("flag")
        XCTAssertFalse(kc.bool(for: "flag"))
    }
}
