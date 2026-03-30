import Foundation

struct ExtensionShareSubmission: Codable, Equatable {
    let title: String
    let content: String
    let ttl: Int
    let oneTime: Bool
    let password: String?
    let fileNames: [String]
    let createdAt: Date
    let response: SecretResponse
}

struct PendingExtensionComposeDraft: Codable, Equatable {
    let title: String
    let content: String
    let ttlPreset: TTLPreset
    let oneTime: Bool
    let password: String
    let selectedFilePaths: [String]
}

struct ShareExtensionInboxStore {
    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = SharedConfig.appGroupDefaults() ?? .standard) {
        self.defaults = defaults
    }

    func popAll() -> [ExtensionShareSubmission] {
        let submissions = loadAll()
        defaults.removeObject(forKey: SharedConfig.extensionOutboxKey)
        return submissions
    }

    private func loadAll() -> [ExtensionShareSubmission] {
        guard let data = defaults.data(forKey: SharedConfig.extensionOutboxKey) else {
            return []
        }

        return (try? decoder.decode([ExtensionShareSubmission].self, from: data)) ?? []
    }
}

struct ShareExtensionComposeInboxStore {
    private let defaults: UserDefaults
    private let decoder = JSONDecoder()
    private let fileManager: FileManager

    init(
        defaults: UserDefaults = SharedConfig.appGroupDefaults() ?? .standard,
        fileManager: FileManager = .default
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
    }

    func popDraft() -> ShareDraft? {
        guard let data = defaults.data(forKey: SharedConfig.extensionComposeDraftKey) else {
            return nil
        }

        defaults.removeObject(forKey: SharedConfig.extensionComposeDraftKey)

        guard let pendingDraft = try? decoder.decode(PendingExtensionComposeDraft.self, from: data) else {
            return nil
        }

        var draft = ShareDraft()
        draft.title = pendingDraft.title
        draft.content = pendingDraft.content
        draft.ttlPreset = pendingDraft.ttlPreset
        draft.oneTime = pendingDraft.oneTime
        draft.password = pendingDraft.password
        draft.selectedFiles = pendingDraft.selectedFilePaths
            .map { URL(fileURLWithPath: $0) }
            .filter { fileManager.fileExists(atPath: $0.path()) }
        return draft
    }
}
