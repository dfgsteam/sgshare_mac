import Foundation

enum SharedConfig {
    static let appGroupIdentifier = "group.t.sgshare-desktop"
    static let mainAppBundleIdentifier = "t.sgshare-desktop"

    static let apiKeyKey = "share.apiKey"
    static let apiRootURLKey = "share.apiRootURL"
    static let publicBaseURLKey = "share.publicBaseURL"
    static let globalShortcutsEnabledKey = "share.globalShortcutsEnabled"
    static let extensionOutboxKey = "share.extensionOutbox"
    static let extensionComposeDraftKey = "share.extensionComposeDraft"

    static func appGroupDefaults() -> UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }
}
