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
