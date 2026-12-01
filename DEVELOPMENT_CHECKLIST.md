# Montra Development Checklist

Legend: [x] done · [s] verified by automated tests on a macOS CI simulator · [d] verified on a physical iPhone · [ ] not done

Latest evidence: CI run 46517269658 — build OK, 128 unit tests (127 pass, 1 skipped: real Keychain on unsigned build), 15 UI tests pass.
**Nothing has been verified on a physical iPhone.** See `PHASE1_VERIFICATION_REPORT.md`.

## Architecture rules
- [s] Swift + SwiftUI, MVVM (`@Observable` view models, `MontraStore` persistence boundary)
- [s] SwiftData local storage · Keychain flag (real Keychain untested) · Swift Charts · LocalAuthentication (device-only)
- [x] No backend / REST / cloud / registration / third-party SDKs (no network code, CloudKit disabled)
- [s] All money is `Decimal`
- [s] 14 models with relationships and delete rules (cascade/nullify tested)
- [x] Versioned schema + migration plan; pre-launch snapshots (snapshot logic untested)
- [s] Integrity: validators, `IntegrityService`, restore validation; [ ] no destructive auto-reset (code review only)

## Phase 1
| Module | Status |
|---|---|
| Onboarding, Dashboard, Accounts, Transactions (incl. transfers), Categories/Subcategories, Budgets, Reports | [s] |
| Face ID / passcode lock, privacy shield | [x] code; [ ] device |
| Encrypted backup & restore | [s]; [ ] real file round trip on device |
| Light/Dark, Dynamic Type, VoiceOver labels | [x] code; [ ] device audit |
| Airplane mode | [x] no network code; [ ] device check |
| Upgrade without data loss | [ ] |

## Phase 2
| Module | Status |
|---|---|
| Recurring transactions (catch-up, idempotent, month-end anchoring) | [s] |
| Subscriptions, Loans & EMI (schedule, pay/undo), Credit cards, Savings goals, Net worth | [s] |
| Reminders: planning [s]; delivery via UNUserNotificationCenter [ ] device |
| CSV (injection-safe) & PDF export | [s]; [ ] share sheet on device |
| Backup format v2 (+ v1 compatibility) | [s] |

## Phase 3 (all on-device, rule/statistics based — no Apple Intelligence APIs)
| Module | Status |
|---|---|
| Spending analysis (category change, unusual, payees, recurring detection) | [s] |
| Natural-language quick add | [s] |
| Cash-flow forecast | [s] |
| Investment tracking | [s] |
| Financial health score & insights | [s] |

## SMS import
| Item | Status |
|---|---|
| Parser, import service, dedup, review inbox, outbox, App Intent (invoked in tests) | [s] |
| Real Shortcuts automation on iPhone; locked-phone behaviour; real bank SMS variety | [ ] device |

## Still required before calling this finished
1. [ ] iPhone 15 pass: Face ID, airplane mode, backup→reinstall→restore, VoiceOver, AX5 Dynamic Type, dark mode, notification delivery, upgrade over old build
2. [ ] On-disk store tests (restart, snapshots, recovery screen); forced-failure restore rollback test
3. [ ] Real Keychain test on a signed build
4. [ ] Performance test with ~20k transactions
5. [ ] First real schema V2 → migration test

## Known limitations
Single currency; in-memory filtering; simple credit-card model; English-only NL parser; forecast is an estimate.
