import AppIntents

/// Exposed to the Shortcuts app so users can automate "When I get a message from <bank> → Import Bank SMS".
/// Everything runs on the device; the message text never leaves it.
struct ImportSMSIntent: AppIntent {
    static let title: LocalizedStringResource = "Import Bank SMS"
    static let description = IntentDescription("Adds a transaction to Montra from a bank SMS alert. Runs entirely on your iPhone.")
    static let openAppWhenRun = false

    @Parameter(title: "Message", description: "The text of the bank SMS", inputOptions: String.IntentInputOptions(multiline: true))
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = message
        do {
            let store = try MontraRuntime.store()
            let outcome = try SMSImportService.process(text, store: store)
            return .result(dialog: IntentDialog(stringLiteral: outcome.message))
        } catch {
            // Most likely the phone is locked (database is protected). Park the message; it is imported on next unlock.
            try? SMSOutbox.enqueue(text)
            return .result(dialog: IntentDialog(stringLiteral: "Montra couldn't open its data right now (is the iPhone locked?). The message was saved and will be imported next time you open Montra."))
        }
    }
}

struct MontraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ImportSMSIntent(),
                    phrases: ["Import bank SMS in \(.applicationName)", "Add a bank message to \(.applicationName)"],
                    shortTitle: "Import Bank SMS", systemImageName: "message.badge")
    }
}
