# Changelog

All notable changes to Montra. Format: [Keep a Changelog](https://keepachangelog.com), versioning: SemVer.

## [Unreleased]

### SMS Import (Shortcuts + App Intent)
- `Import Bank SMS` App Intent for the Shortcuts app ("When I get a message from <bank>" automation) plus a Siri/App Shortcuts phrase.
  iOS gives no app access to the Messages inbox; the automation hands each SMS to Montra on-device.
- `BankSMSParser`: Indian bank/UPI/card alerts (amount, debit/credit, last digits, merchant, date, balance, reference); rejects
  OTPs, promotions, failed/pending transactions, due reminders; never mistakes a balance or limit for the amount.
- Account matching by last 3–4 digits (new field on accounts); ambiguous or unknown accounts go to a review inbox.
- Duplicate protection (message fingerprint + look-alike check against existing transactions); raw SMS text is erased once resolved.
- Category from the payee's previous transactions, then keyword matching. Auto-import toggle. Paste-to-import screen and setup guide.
- Locked-phone outbox: messages arriving while the file-protected database is unavailable are held and imported on next open.
- Backup now includes account digits and the import ledger.

### Phase 3 — Financial Intelligence (on-device, rule/statistics based)
- Spending analysis (month-over-month category change, unusual expenses, top payees, recurring-bill detection).
- Natural-language Quick Add ("spent 12.50 on coffee at Starbucks yesterday"), validated through the normal form path.
- Cash-flow forecast (30/60/90 days) from recent spending + recurring items, subscriptions and EMIs.
- Investment tracking (gain/loss, return, allocation) and Financial Health Score with explainable components and insights.

### Phase 2 — Advanced Financial Management
- Recurring transactions (automatic catch-up posting), subscriptions (monthly/annual totals, mark paid), loans with EMI
  amortisation schedule (exact principal clearance), credit cards (utilisation, statement/due dates), savings goals,
  net worth (accounts + assets − liabilities − loans), local reminders, injection-safe CSV and PDF export,
  backup format v2 (still restores v1 files).

### Verification
- CI (GitHub Actions, macOS, Xcode 16.4, iPhone simulator): build OK; 128 unit tests (127 pass, 1 skipped) and 15 UI tests pass.
- Fixed by testing: batch delete failed on mandatory inverses (Erase All / Restore); `DataStore`/`Category` name clashes
  with Apple frameworks; NL parser read "10%" as an amount; MainActor isolation.
- NOT verified on a physical iPhone.

## Phase 1: Core Money Management

### Added
- Project scaffold (XcodeGen `project.yml`): SwiftUI, MVVM, iOS 17+, SwiftData, no third-party dependencies.
- SwiftData schema V1 with migration plan and all 14 models (Transaction, Account, Category, Subcategory,
  Budget, FinancialSettings active; RecurringTransaction, Subscription, Loan, EMI, CreditCard, SavingsGoal,
  Asset, Liability defined for Phase 2 so the store never needs a destructive change). All amounts `Decimal`.
- Delete rules: account → transactions cascade (+ incoming transfers removed by `AccountService`);
  category → subcategories/budgets cascade, transactions nullify; subcategory → transactions nullify.
- Pure `FinanceCalculator` (balances, transfers, period totals, spending by category, budgets, monthly trends).
- Dashboard, Accounts, Transactions (search/filter/group by day), Categories + Subcategories, Budgets
  (weekly/monthly/yearly, warning threshold), Reports (Swift Charts donut + monthly bars), Settings.
- Face ID / Touch ID / passcode app lock (LocalAuthentication); lock flag stored in Keychain;
  privacy shield in app switcher.
- Encrypted backup & restore (PBKDF2-SHA256 200k rounds + AES-256-GCM), validated before restore, atomic with rollback.
- Data-integrity service (check + auto-repair), validation layer, pre-migration store snapshots (last 3),
  file protection `.complete`, no automatic deletion if the store fails to open.
- Light/dark mode, Dynamic Type, VoiceOver labels for rows and charts.
- Unit tests (calculations, parsing, models/delete rules, view models, integrity, backup, security) and UI tests.

### Added (onboarding)
- First-run onboarding: welcome → currency → optional Face ID lock → optional first account (skippable).
  Completion stored in `FinancialSettings.hasCompletedOnboarding`; shown again after "Erase All Data";
  skipped after a backup restore. Unit tests + 2 UI tests (`-ShowOnboarding` DEBUG launch flag). Not yet compiled/run.

### Fixed (stabilization audit, static review only)
- PBKDF2 overlapping-access and Int32/Int comparison compile errors; nonexistent `ModelContext.reset()` in a test.
- Renamed duplicate `Rows.swift` files; locale-safe `Money.canonicalString`; CloudKit explicitly disabled;
  `-UITesting` hook restricted to DEBUG builds.
- Added `scripts/verify.sh` and `PHASE1_VERIFICATION_REPORT.md`.

### Not yet verified
- Not compiled or run on device/simulator yet — see DEVELOPMENT_CHECKLIST.md.
