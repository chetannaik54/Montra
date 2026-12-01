# Montra

Standalone, offline-first personal finance app for iOS. Swift + SwiftUI + SwiftData. No backend, no accounts, no network.

## Build
Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open Montra.xcodeproj
```
Set your Team under *Signing & Capabilities* to run on a device. Test with ⌘U.

## Layout
`Core/` pure logic (Decimal math) · `Models/` SwiftData schema · `Services/` storage, lock, backup, integrity ·
`ViewModels/` · `Views/` · `MontraTests/` · `MontraUITests/`

UI tests launch with `-UITesting` (in-memory store, lock disabled).
See `DEVELOPMENT_CHECKLIST.md` and `CHANGELOG.md`.

## SMS import
iOS apps cannot read Messages. Montra ships an **Import Bank SMS** App Intent: in Shortcuts create a *Message* automation for your bank's sender, run **Import Bank SMS** with the message text, and enter each account's last digits in Montra. Setup steps are in the app under More → SMS Import.

## Verification
```bash
./scripts/verify.sh      # xcodegen + build + unit & UI tests; logs in build/verify/
```
Status: Phases 1–3 implemented and passing automated tests on a macOS CI simulator (128 unit + 15 UI). **Not yet tested on a physical iPhone.** See `PHASE1_VERIFICATION_REPORT.md`.

Push to a `claude/**` branch to run the `verify` workflow (macOS runner), or run `./scripts/verify.sh` on a Mac.
