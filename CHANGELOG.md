# Changelog

All notable changes to Montra. Format: [Keep a Changelog](https://keepachangelog.com), versioning: SemVer.

## [Unreleased] — Phase 1: Core Money Management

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
