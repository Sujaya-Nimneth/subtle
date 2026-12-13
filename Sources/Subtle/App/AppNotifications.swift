import Foundation

extension Notification.Name {
    /// Posted synchronously before the script editor window closes or the app
    /// terminates. The editor flushes its pending draft on the posting thread
    /// so no debounced save is lost during process exit.
    static let flushScriptEditorDraft = Notification.Name("Subtle.flushScriptEditorDraft")
}
