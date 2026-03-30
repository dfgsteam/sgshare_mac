import Foundation
import Security

struct ShareSettingsStore {
    private let defaults: UserDefaults
    private let keychain: KeychainStore

    init(defaults: UserDefaults = ShareSettingsStore.defaultDefaults(), keychain: KeychainStore = KeychainStore()) {
        self.defaults = defaults
        self.keychain = keychain
    }

    func loadAPIKey() -> String {
        let migratedAPIKey = defaults.string(forKey: Keys.legacyAPIKey) ?? ""
        if keychain.read(Keys.apiKeyKeychain) == nil, !migratedAPIKey.isEmpty {
            keychain.save(migratedAPIKey, for: Keys.apiKeyKeychain)
        }

        let currentValue = keychain.read(Keys.apiKeyKeychain) ?? migratedAPIKey
        if !currentValue.isEmpty {
            defaults.set(currentValue, forKey: Keys.legacyAPIKey)
        }
        return currentValue
    }

    func saveAPIKey(_ value: String) {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            keychain.delete(Keys.apiKeyKeychain)
            defaults.removeObject(forKey: Keys.legacyAPIKey)
        } else {
            keychain.save(value, for: Keys.apiKeyKeychain)
            defaults.set(value, forKey: Keys.legacyAPIKey)
        }
    }

    func loadAPIRootURLString() -> String {
        defaults.string(forKey: Keys.apiRootURL) ?? "https://share.sgalinski.de/api"
    }

    func saveAPIRootURLString(_ value: String) {
        defaults.set(value, forKey: Keys.apiRootURL)
    }

    func loadPublicBaseURLString() -> String {
        defaults.string(forKey: Keys.publicBaseURL) ?? "https://share.sgalinski.de"
    }

    func savePublicBaseURLString(_ value: String) {
        defaults.set(value, forKey: Keys.publicBaseURL)
    }

    func loadGlobalShortcutsEnabled() -> Bool {
        if defaults.object(forKey: Keys.globalShortcutsEnabled) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.globalShortcutsEnabled)
    }

    func saveGlobalShortcutsEnabled(_ value: Bool) {
        defaults.set(value, forKey: Keys.globalShortcutsEnabled)
    }

    func normalizedURL(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard var components = URLComponents(string: trimmed) else { return nil }
        if components.scheme == nil {
            components.scheme = "https"
        }
        return components.url
    }

    func resolvedAPIEndpoint(path: String, apiRootURLString: String) -> URL {
        guard let apiRootURL = normalizedURL(from: apiRootURLString) else {
            return URL(string: "https://share.sgalinski.de/api/v1/\(path)")!
        }

        guard var components = URLComponents(url: apiRootURL, resolvingAgainstBaseURL: false) else {
            return apiRootURL
        }

        var rootPath = components.path
        if rootPath.hasSuffix("/") {
            rootPath.removeLast()
        }
        if rootPath.hasSuffix("/v1") {
            rootPath = String(rootPath.dropLast(3))
        }
        if rootPath.isEmpty {
            rootPath = "/api"
        }

        components.path = "\(rootPath)/v1/\(path)"
        return components.url ?? apiRootURL
    }

    private enum Keys {
        static let legacyAPIKey = SharedConfig.apiKeyKey
        static let apiKeyKeychain = SharedConfig.apiKeyKey
        static let apiRootURL = SharedConfig.apiRootURLKey
        static let publicBaseURL = SharedConfig.publicBaseURLKey
        static let globalShortcutsEnabled = SharedConfig.globalShortcutsEnabledKey
    }

    private static func defaultDefaults() -> UserDefaults {
        SharedConfig.appGroupDefaults() ?? .standard
    }
}

struct ShareHistoryStore {
    let storageDirectoryURL: URL
    let storageURL: URL
    let csvURL: URL
    let secretsDirectoryURL: URL

    init(fileManager: FileManager = .default) {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = appSupport.appending(path: "sgshare_desktop", directoryHint: .isDirectory)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let secretsDirectory = directory.appending(path: "secrets", directoryHint: .isDirectory)
        try? fileManager.createDirectory(at: secretsDirectory, withIntermediateDirectories: true)

        storageDirectoryURL = directory
        storageURL = directory.appending(path: "history.json")
        csvURL = directory.appending(path: "history.csv")
        secretsDirectoryURL = secretsDirectory
    }

    func loadRecords() -> [ShareRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: storageURL), !data.isEmpty {
            if let records = try? decoder.decode([ShareRecord].self, from: data) {
                return sortByCreationDate(records)
            }

            let recoveredRecords = decodeRecordsLossy(from: data, decoder: decoder)
            if !recoveredRecords.isEmpty {
                return sortByCreationDate(recoveredRecords)
            }
        }

        let recordsFromSecretFiles = loadRecordsFromSecretsDirectory(decoder: decoder)
        return sortByCreationDate(recordsFromSecretFiles)
    }

    func saveRecords(_ records: [ShareRecord]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)
        try data.write(to: storageURL, options: .atomic)
    }

    func persistStructuredHistory(_ records: [ShareRecord], routedShareURL: (SecretResponse) -> URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let csvHeader = "id,title,folder,tags,createdAt,ttl,oneTime,passwordProtected,fileCount,secretId,shareUrl,lastHistoryEventCount\n"
        let csvRows = records.map { record in
            [
                escapeCSV(record.id.uuidString),
                escapeCSV(record.title),
                escapeCSV(record.folder ?? ""),
                escapeCSV(record.tags.joined(separator: "|")),
                escapeCSV(record.createdAt.ISO8601Format()),
                escapeCSV(String(record.ttl)),
                escapeCSV(record.oneTime ? "true" : "false"),
                escapeCSV(record.passwordProtected ? "true" : "false"),
                escapeCSV(String(record.fileNames.count)),
                escapeCSV(record.response.id),
                escapeCSV(routedShareURL(record.response).absoluteString),
                escapeCSV(String(record.auditHistory.count))
            ].joined(separator: ",")
        }.joined(separator: "\n")

        try (csvHeader + csvRows + (csvRows.isEmpty ? "" : "\n")).write(to: csvURL, atomically: true, encoding: .utf8)

        let existingSecretFiles = (try? FileManager.default.contentsOfDirectory(at: secretsDirectoryURL, includingPropertiesForKeys: nil)) ?? []
        for url in existingSecretFiles where url.pathExtension == "json" {
            try? FileManager.default.removeItem(at: url)
        }

        for record in records {
            let fileURL = secretsDirectoryURL.appending(path: "\(record.response.id).json")
            let data = try encoder.encode(record)
            try data.write(to: fileURL, options: .atomic)
        }
    }

    func deleteAllLocalHistory() {
        try? FileManager.default.removeItem(at: storageURL)
        try? FileManager.default.removeItem(at: csvURL)
        try? FileManager.default.removeItem(at: secretsDirectoryURL)
        try? FileManager.default.createDirectory(at: secretsDirectoryURL, withIntermediateDirectories: true)
    }

    private func decodeRecordsLossy(from data: Data, decoder: JSONDecoder) -> [ShareRecord] {
        guard let rawArray = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return []
        }

        var records: [ShareRecord] = []

        for item in rawArray where JSONSerialization.isValidJSONObject(item) {
            guard let itemData = try? JSONSerialization.data(withJSONObject: item),
                  let record = try? decoder.decode(ShareRecord.self, from: itemData) else {
                continue
            }
            records.append(record)
        }

        return records
    }

    private func loadRecordsFromSecretsDirectory(decoder: JSONDecoder) -> [ShareRecord] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: secretsDirectoryURL, includingPropertiesForKeys: nil)) ?? []

        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(ShareRecord.self, from: data)
            }
    }

    private func sortByCreationDate(_ records: [ShareRecord]) -> [ShareRecord] {
        records.sorted { $0.createdAt > $1.createdAt }
    }

    private func escapeCSV(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}

struct KeychainStore {
    private let service = "t.sgshare-desktop"

    func save(_ value: String, for account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)

        var newItem = query
        newItem[kSecValueData as String] = data
        SecItemAdd(newItem as CFDictionary, nil)
    }

    func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }

        return string
    }

    func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)
    }
}
