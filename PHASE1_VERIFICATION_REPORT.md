# Phase 1 Verification Report

**Overall status: NOT VERIFIED. Phase 2 remains BLOCKED.**

This report was produced in a Linux container with no Swift toolchain, no Xcode, no simulator, no iPhone,
and no attached Mac (`list_computer_folders` returned no machines; swift.org downloads are blocked by the
sandbox proxy). Therefore **no build, test or device step has been executed.** Every "Not executed" below
means exactly that; nothing here is a pass.

Legend: ✅ executed and passed · ❌ executed and failed · ⏳ not executed · 🔎 static review only (reading code, not running it)

## 1. Build result
| Item | Result |
|---|---|
| `project.yml` is valid YAML; defines 3 targets (Montra, MontraTests, MontraUITests), iOS 17.0 | 🔎 parsed with PyYAML only |
| `xcodegen generate` | ⏳ |
| Source file references | 🔎 all sources live under XcodeGen-globbed folders; duplicate basename `Rows.swift` renamed (`RowModels.swift`, `RowViews.swift`) to avoid a Swift "filename used twice" error |
| Compile (Xcode 16 / iOS 17 target) | ⏳ |
| Swift concurrency warnings | ⏳ (project uses Swift 5 language mode; `@MainActor` on stores/VMs; static mutable vars `versionIdentifier`, `BackupService.rounds` may warn under Swift 6 toolchains) |
| SwiftData compatibility | ⏳ (relationships, inverses and delete rules reviewed 🔎) |
| Swift Charts (`SectorMark` iOS 17, `BarMark.position(by:)`) | ⏳ |
| iOS 18 API compatibility | ⏳ (no iOS 18-only APIs used; deployment target 17.0) |

### Defects found by static review and fixed (unverified by compiler)
| # | File | Defect | Fix |
|---|---|---|---|
| 1 | `BackupService.deriveKey` | Overlapping access: `&derived` and `derived.count` in one call (compile error) | `let keyLength = 32` |
| 2 | `BackupService.deriveKey` | `Int32` status compared with `kCCSuccess` (`Int`) (compile error) | `Int32(kCCSuccess)` |
| 3 | `ModelRelationshipTests` | `ModelContext.reset()` does not exist (compile error) | read via a fresh `ModelContext(container)` |
| 4 | `RowModels.swift` | Set literal inference in `Optional.map` | explicit `Set([$0.id])` |
| 5 | Duplicate file names | `Rows.swift` ×2 | renamed |
| 6 | `Money.canonicalString` | relied on `NSDecimalNumber.descriptionWithLocale(Locale)` bridging | uses `Decimal.description` (always POSIX) |
| 7 | `StoreBootstrap` | CloudKit not explicitly disabled | `cloudKitDatabase: .none` on both configurations |
| 8 | `MontraApp` | `-UITesting` launch flag (disables lock, in-memory store) was reachable in release builds | wrapped in `#if DEBUG` |

## 2. Unit test result
62 unit tests are written across 8 files (FinanceCalculator 16, ViewModels 10, Backup 8, Models 7, Money 7, Onboarding 7, Integrity 4, Security 3).
**Executed: 0. Passed: 0. Failed: 0. Result: ⏳ NOT RUN.**

## 3. UI test result
9 UI tests written (2 onboarding, empty dashboard, account→expense flow, invalid amount alert, budget, category, settings, reports).
**Executed: 0. Result: ⏳ NOT RUN.** Element lookups (labels of combined accessibility elements, `collectionViews["transactionList"]`) are the most likely to need adjustment.

## 4. Security test result
| Check | Status |
|---|---|
| Keychain round-trip / lock flag in Keychain (`SecurityTests`) | ⏳ test written, not run |
| Face ID prompt, passcode fallback (`.deviceOwnerAuthentication`) | 🔎 code review; ⏳ needs device |
| Privacy shield in app switcher | 🔎 code review; ⏳ needs device |
| File protection `.complete` on store directory | 🔎 code review; ⏳ must be confirmed on device (inheritance by SQLite files unverified) |
| Backup ciphertext contains no plaintext (`testBackupIsEncryptedNotPlaintext`) | ⏳ |
| Wrong passphrase / tampered file / not-a-backup / future format | ⏳ tests written |
| Restore rollback & validation-before-delete | ⏳ tests written (`testInconsistentPayloadRejectedBeforeAnyDeletion`, `testWrongPassphrase...`); a failure *after* deletion starts is covered only by `rollback()` in code, not by a test |
| No sensitive data logged | 🔎 grep for `print/NSLog/os_log/Logger/dump` over `Montra/` and tests: no matches |
| No network code | 🔎 grep: no `URLSession`/networking; CloudKit explicitly off |

## 5. Financial calculation test result
Tests written for: income, expense, balances, transfers (money conserved), negative opening balance, 1000×0.10 no drift,
date boundaries (half-open intervals, leap-year February, week start, year boundary), monthly series, savings rate,
category totals/sort, budget status thresholds, remaining/over budget, zero limit, zero/negative/3-decimal input rejection.
`Double` is used only in `Money.double` for chart geometry and the progress-bar fraction (display only).
**Executed: 0. Result: ⏳ NOT RUN.** Expected values were derived by hand and may themselves contain mistakes until run.

## 6. Physical device (iPhone 15) result
All items ⏳ NOT TESTED: launch, onboarding (new flow), dashboard, account creation,
expense/income/transfer entry, budget creation, reports, Face ID, airplane mode, backup & restore, accessibility, upgrade-without-data-loss.

## 7. Known defects / risks (suspected, unconfirmed)
1. Code has never been compiled; further compile errors are likely.
2. `@Observable` classes with `didSet` observers and `@State` view-model creation in `init` — verify behaviour.
3. Test-only: UI-test selectors may not match SwiftUI's accessibility tree.
4. `Account.creditCard` cascade and Phase 2 models are untested against real stores.
5. Migration is untested: only V1 exists, so `stages` is empty; a real V1→V2 test cannot be written until V2 exists. "Snapshot on build change" depends on `CFBundleVersion` changing.
6. Onboarding implemented after this audit; compile/tests not run. Adds `FinancialSettings.hasCompletedOnboarding` (schema V1 never shipped, so no migration needed).
7. Single-currency only; fetch-all-then-filter performance unmeasured.
8. No test exercises `StoreBootstrap` on disk (restart persistence, snapshot creation, recovery screen) — those need on-device/simulator tests not yet written.

## 8. Remaining work (in order)
1. On a Mac: `./scripts/verify.sh` → send `build/verify/summary.txt` + `errors.txt` (or the Xcode errors).
2. Fix compile errors; re-run until build is green.
3. Fix test failures; re-run the **complete** suite (unit + UI).
4. Add missing tests: on-disk persistence/restart, snapshot creation, recovery view, mid-restore failure rollback.
5. iPhone 15 manual pass (see `DEVELOPMENT_CHECKLIST.md`).
6. ~~Onboarding flow~~ — implemented (unverified): welcome → currency → optional app lock → optional first account.
7. Only after all of the above: unblock Phase 2.

## Phase 1 acceptance criteria (all must be ✅ before Phase 2)
- [ ] Clean build, zero errors
- [ ] 100% of unit tests pass
- [ ] 100% of UI tests pass
- [ ] Security checklist verified on device
- [ ] Airplane-mode, backup/restore and upgrade tests pass on iPhone 15
