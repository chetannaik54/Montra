# Montra Verification Report (Phases 1–3)

**Status: BUILT AND AUTOMATED-TESTED ON A MACOS CI SIMULATOR. NOT TESTED ON A PHYSICAL iPHONE.**

Evidence: GitHub Actions run `46517269658` on commit `d065c70` (macOS 15 runner, Xcode 16.4, iPhone 16 Pro simulator, iOS 17 deployment target).
Nothing below is claimed beyond what that run (and the earlier runs noted) executed.
Legend: ✅ executed and passed · ⏳ not executed · 🔎 reviewed by reading code only · ⚠️ partial

## 1. Build result
| Item | Result |
|---|---|
| `xcodegen generate` | ✅ |
| Compile app + test targets, 0 errors | ✅ (`BUILD_EXIT=0`) |
| Compiler warnings in app code | ✅ 0 (one `try?` warning was fixed; remaining output is an Xcode tooling notice about AppIntents) |
| SwiftData schema loads, migration plan constructs | ✅ (every test builds a container with `MontraMigrationPlan`) |
| Swift Charts (donut, bars, line/area, rule mark) | ✅ compiles; ⏳ visual check on device |
| iOS 18 SDK compatibility | ✅ built with the iOS 18 SDK (Xcode 16.4). Found and fixed two real clashes: `DataStore` (now `MontraStore`) and `Category` in tests |
| Concurrency | ✅ Swift 5 mode, no concurrency warnings. Swift 6 language mode not attempted |

Real defects found by building/testing (all fixed): batch-delete failed on mandatory inverses in *Erase All* and *Restore* (now per-object deletes); `%` mistaken for an amount by the NL parser; PBKDF2 compile errors; `DataStore` name clash; MainActor isolation of helper functions.

## 2. Unit test result — ✅ 128 executed, 127 passed, 0 failed, 1 skipped
Skipped: `SecurityTests.testRealKeychainRoundTrip` — the CI build is unsigned, so the Keychain returns -34018 (missing entitlement). **The real Keychain path is therefore untested.** The lock logic is tested against an in-memory store.

Areas covered: money parsing/rounding, calculators, models and delete rules, view models, integrity, backup/restore, onboarding, recurring engine, loans/EMI, subscriptions, cards, goals, net worth, CSV/PDF, reminder planning (fake notification center), spending analysis, forecast, portfolio, health score, NL parser, intelligence service.

## 3. UI test result — ✅ 15 executed, 15 passed, 0 failed
Onboarding (2 flows), account → expense, invalid-amount alert, budget, category, settings, reports, savings goal, subscription, loan + EMI schedule, quick-add, insights + forecast screens, CSV export. Simulator only.

## 4. Security test result
| Check | Result |
|---|---|
| Backup is ciphertext (no plaintext names/amounts) | ✅ |
| Wrong / empty passphrase rejected, data untouched | ✅ |
| Tampered / corrupted / non-backup / future-format files rejected | ✅ |
| Inconsistent backup rejected before anything is deleted | ✅ |
| Restore atomicity on mid-way failure (`rollback()` path) | ⚠️ code path exists; no test forces a failure after deletion starts |
| CSV formula-injection protection | ✅ |
| App-lock state logic | ✅ (in-memory store) |
| Real Keychain read/write | ⏳ skipped in CI (unsigned) — needs a signed device build |
| Face ID prompt, passcode fallback, privacy shield, lock-on-background | ⏳ device only (🔎 code reviewed) |
| `.complete` file protection on the store | ⏳ device only |
| Sensitive data not logged | 🔎 no `print/NSLog/os_log/Logger` anywhere in the source |
| No network / cloud | 🔎 no networking code; CloudKit explicitly disabled |
| `-UITesting` bypass not in release builds | 🔎 `#if DEBUG` |

## 5. Financial calculation test result — ✅ all passed
Income, expense, balances, transfers (money conserved), negative opening balances, 1000×0.10 without drift, date boundaries (half-open, leap February, week start, year boundary, month-end anchors), monthly series, savings rate, category totals, budget utilisation/remaining/over-budget/zero limit, EMI against a known value (100,000 @ 12% / 12 months = 8,884.88), amortisation principal summing exactly, interest rounding, card utilisation, subscription equivalents, goal progress & rounding-up monthly saving, net worth, forecast arithmetic, portfolio returns, health score. Zero/negative/over-precision input rejected. `Double` is used only for chart geometry and progress bars.

## 6. Physical device (iPhone 15) result — ⏳ NOT TESTED
Launch, onboarding, dashboard, entry flows, Face ID, airplane mode, backup & restore with real files, accessibility (VoiceOver, Dynamic Type), notification delivery, app upgrade without data loss. No iPhone or Mac was available. Simulator UI tests do not substitute for these.

## 7. Phase status
| Phase | Scope | Automated (simulator) | Device |
|---|---|---|---|
| 1 | Dashboard, accounts, transactions, categories, budgets, reports, onboarding, Face ID lock, backup/restore | ✅ | ⏳ |
| 2 | Recurring, subscriptions, EMI/loans, credit cards, goals, net worth, reminders, CSV/PDF export, backup v2 | ✅ | ⏳ |
| 3 | Spending analysis, natural-language entry, cash-flow forecast, investments, financial health | ✅ | ⏳ |

## 7a. SMS import (added later) — automated ✅, real Shortcuts automation ⏳
CI run `46561853794` (commit `60ada0c`): build OK; 158 unit tests (157 pass, 1 skipped) and 16 UI tests pass. SMS-specific coverage: parser against HDFC/SBI/ICICI/UPI/credit samples and rejection of OTP/promo/failed/due messages; import service (auto-import, review, approve, dismiss, duplicates, ambiguous/archived accounts, payee memory, auto-import off); outbox; App Intent invoked directly; backup round trip; UI paste → review → save.
**Not verified:** a real Shortcuts automation on an iPhone; whether iOS runs it while the phone is locked; behaviour of real bank SMS formats beyond the samples (formats vary by bank and change); sender-ID filtering is configured by the user in Shortcuts, not by Montra.

## 8. Known defects, gaps and honest limitations
1. **No device validation** (see §6). Phase 1 acceptance (“tested on iPhone 15, airplane mode, Face ID, upgrade”) is **not** satisfied.
2. **“On-device AI”** is deterministic rules and statistics (regex/date parsing, medians, linear scoring). Apple Intelligence / Foundation Models are **not** used; they could not be built or tested here.
3. **Migrations:** only schema V1 exists, so a real V1→V2 migration has never run. The Phase 2/3 fields were added to V1 before any release. Snapshot-on-build-change, on-disk persistence across restart, and the recovery screen have **no automated test** (all tests use in-memory stores).
4. **Local notifications:** planning logic is tested; actual scheduling/delivery via `UNUserNotificationCenter` is untested.
5. **Keychain** real implementation untested (see §4).
6. Single currency per install; no FX.
7. Screens fetch all rows and filter in memory; no performance test with large data (e.g. 20k transactions).
8. Credit-card model is simple: balance owed comes from the linked account; no statement-cycle accounting, minimum due, or interest accrual.
9. Forecast is an estimate (recent discretionary spending + scheduled items); it ignores irregular income and non-liquid accounts.
10. NL parser handles English phrases only; ambiguous input falls back to defaults and shows a confidence value.
11. No Swift 6 strict-concurrency pass; no accessibility audit tooling (Accessibility Inspector) run; labels were added by hand.
12. Backup passphrase cannot be recovered; backups are files the user must store.

## 9. Remaining work to accept Phase 1–3
1. Install a signed build on an iPhone 15 (needs a Mac with Xcode, or a cloud CI that signs and distributes via TestFlight / Apple Developer account) and run the device checklist in `DEVELOPMENT_CHECKLIST.md`.
2. Add on-disk store tests (restart persistence, snapshot creation, recovery view) and a forced-failure restore rollback test.
3. Run the real Keychain test on a signed build.
4. Add a V1→V2 migration test when the first schema change ships (and freeze V1 types).
5. VoiceOver / Dynamic Type (AX5) / dark-mode pass on device; fix layout issues found.
6. Performance test with large datasets.

## How to reproduce
`./scripts/verify.sh` on a Mac, or push to a `claude/**` branch to run the `verify` GitHub Actions workflow (macOS runner).
