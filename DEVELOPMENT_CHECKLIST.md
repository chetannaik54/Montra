# Montra Development Checklist

Legend: [x] written · [v] verified on Xcode/simulator · [d] verified on physical iPhone 15

> **Phase 2 is BLOCKED** until `PHASE1_VERIFICATION_REPORT.md` acceptance criteria are all checked.
> Run `./scripts/verify.sh` on a Mac to produce build/test evidence.

> **Status honesty:** Phase 1 code and tests were authored in a Linux container with no Swift
> toolchain. Nothing is marked `[v]` or `[d]` yet. First action on a Mac: build, run tests, fix compile errors.

## Architecture rules
- [x] Swift + SwiftUI only, MVVM (`@Observable` view models, `MontraStore` persistence boundary)
- [x] SwiftData local storage; Keychain for sensitive flags; Swift Charts; LocalAuthentication
- [x] No backend / REST / cloud / registration / third-party SDKs (no network code exists)
- [x] All money is `Decimal` (Double only for chart geometry)
- [x] 14 models with relationships and delete rules
- [x] Versioned schema + `SchemaMigrationPlan`; pre-launch store snapshots
- [x] Integrity safeguards: validators, `IntegrityService`, restore validation, no auto-wipe

## Phase 1 modules
| Module | Written | Unit tests | UI test | Verified |
|---|---|---|---|---|
| Money parsing/formatting | [x] | [x] | – | [ ] |
| FinanceCalculator | [x] | [x] | – | [ ] |
| Models & delete rules | [x] | [x] | – | [ ] |
| Accounts | [x] | [x] | [x] | [ ] |
| Transactions (incl. transfers) | [x] | [x] | [x] | [ ] |
| Categories/Subcategories | [x] | [x] | [x] | [ ] |
| Budgets | [x] | [x] | [x] | [ ] |
| Onboarding | [x] | [x] | [x] | [ ] |
| Dashboard | [x] | [x] | [x] | [ ] |
| Reports (Charts) | [x] | [x] | [x] | [ ] |
| Face ID app lock | [x] | [x] | manual | [ ] |
| Backup / Restore | [x] | [x] | manual | [ ] |
| Integrity check/repair | [x] | [x] | – | [ ] |
| Light/Dark, Dynamic Type, VoiceOver | [x] | – | – | [ ] |

## Verification to do before Phase 2 (on a Mac)
1. `brew install xcodegen && xcodegen generate && open Montra.xcodeproj`
2. Build; fix any compile errors (code has never been compiled).
3. Run `MontraTests` — all green; review coverage of `Core/` and `Services/`.
4. Run `MontraUITests` on an iPhone 15 simulator.
5. On a physical iPhone 15: set your Team, install, then check
   - [ ] Face ID prompt, lock on background, privacy shield in app switcher, passcode fallback
   - [ ] Airplane mode: every screen works; create/edit/delete data
   - [ ] Backup → delete app → reinstall → restore; balances identical
   - [ ] Dark mode, largest Dynamic Type (AX5), VoiceOver pass over each tab
   - [ ] Upgrade test: install build N, add data, install build N+1 over it; data intact, snapshot created
6. Performance smoke: import ~20k transactions; dashboard load time acceptable (all fetches are in-memory today).

## Known limitations (Phase 1)
- Single currency per install (account `currencyCode` is stored for Phase 2 multi-currency).
- Fetch-all-then-filter strategy; revisit with `#Predicate`/pagination if data grows large.
- Backup covers Phase 1 entities; Phase 2 entities must be added to `BackupPayload` (bump format version).
- App Group / iCloud backup exclusion of the store not configured.

## Phase 2 (not started) · Phase 3 (not started)
