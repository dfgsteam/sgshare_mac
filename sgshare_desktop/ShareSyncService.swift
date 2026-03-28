import Foundation

struct ShareHistorySyncResult {
    let historiesBySecretID: [String: [AuditLogEntry]]
    let syncedCount: Int
    let skippedCount: Int
    let firstError: Error?
}

struct ShareSyncService {
    private let apiClient: ShareAPIClient

    init(apiClient: ShareAPIClient = ShareAPIClient()) {
        self.apiClient = apiClient
    }

    func testConnection(apiKey: String, apiRootURL: URL) async throws {
        try await apiClient.testConnection(apiKey: apiKey, apiRootURL: apiRootURL)
    }

    func uploadSecret(apiKey: String, apiRootURL: URL, draft: ShareDraft) async throws -> SecretResponse {
        try await apiClient.uploadSecret(apiKey: apiKey, apiRootURL: apiRootURL, draft: draft)
    }

    func loadHistory(apiKey: String, apiRootURL: URL, secretId: String? = nil) async throws -> [AuditLogEntry] {
        try await apiClient.loadHistory(apiKey: apiKey, apiRootURL: apiRootURL, secretId: secretId)
    }

    func deleteSecret(apiKey: String, apiRootURL: URL, secretId: String, deleteToken: String) async throws {
        try await apiClient.deleteSecret(apiKey: apiKey, apiRootURL: apiRootURL, secretId: secretId, deleteToken: deleteToken)
    }

    func revealSecret(apiKey: String, apiRootURL: URL, draft: SecretDownloadDraft) async throws -> RevealResponse {
        try await apiClient.revealSecret(apiKey: apiKey, apiRootURL: apiRootURL, draft: draft)
    }

    func downloadAttachmentZIP(apiKey: String, apiRootURL: URL, draft: SecretDownloadDraft) async throws -> Data {
        try await apiClient.downloadAttachmentZIP(apiKey: apiKey, apiRootURL: apiRootURL, draft: draft)
    }

    func syncHistory(
        for records: [ShareRecord],
        apiKey: String,
        apiRootURL: URL
    ) async -> ShareHistorySyncResult {
        var activeSecretIDs: [String] = []
        var seenSecretIDs = Set<String>()

        for record in records where !record.status.isDeleted {
            let secretId = record.response.id
            if seenSecretIDs.insert(secretId).inserted {
                activeSecretIDs.append(secretId)
            }
        }

        var historiesBySecretID: [String: [AuditLogEntry]] = [:]
        var syncedCount = 0
        var firstError: Error?

        for secretId in activeSecretIDs {
            do {
                let history = try await apiClient.loadHistory(apiKey: apiKey, apiRootURL: apiRootURL, secretId: secretId)
                historiesBySecretID[secretId] = history
                syncedCount += 1
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }

        return ShareHistorySyncResult(
            historiesBySecretID: historiesBySecretID,
            syncedCount: syncedCount,
            skippedCount: records.filter { $0.status.isDeleted }.count,
            firstError: firstError
        )
    }
}
