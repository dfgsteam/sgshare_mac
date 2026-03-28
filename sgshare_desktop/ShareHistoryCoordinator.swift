import Foundation

struct ShareHistoryCoordinator {
    let historyStore: ShareHistoryStore

    func persistRecords(_ records: [ShareRecord], routedShareURL: (SecretResponse) -> URL) throws {
        try historyStore.saveRecords(records)
        try historyStore.persistStructuredHistory(records, routedShareURL: routedShareURL)
    }

    func recordUpload(
        response: SecretResponse,
        sourceDraft: ShareDraft,
        records: inout [ShareRecord],
        selectedRecordID: inout UUID?,
        routedShareURL: (SecretResponse) -> URL
    ) throws {
        let record = ShareRecord(
            id: UUID(),
            title: sourceDraft.normalizedTitle,
            content: sourceDraft.trimmedContent,
            ttl: sourceDraft.ttl,
            oneTime: sourceDraft.oneTime,
            passwordProtected: !sourceDraft.password.isEmpty,
            password: sourceDraft.password.isEmpty ? nil : sourceDraft.password,
            fileNames: sourceDraft.selectedFiles.map(\.lastPathComponent),
            createdAt: Date(),
            response: response,
            auditHistory: []
        )

        records.insert(record, at: 0)
        selectedRecordID = record.id
        try persistRecords(records, routedShareURL: routedShareURL)
    }

    func cacheHistory(
        _ history: [AuditLogEntry],
        for secretId: String,
        records: inout [ShareRecord],
        routedShareURL: (SecretResponse) -> URL
    ) throws -> [AuditLogEntry] {
        guard let index = records.firstIndex(where: { $0.response.id == secretId }) else {
            return history
        }

        records[index].auditHistory = history
        try persistRecords(records, routedShareURL: routedShareURL)
        return history
    }

    func mergeRemoteHistory(
        _ history: [AuditLogEntry],
        into records: inout [ShareRecord],
        routedShareURL: (SecretResponse) -> URL
    ) throws -> [AuditLogEntry] {
        guard !records.isEmpty else { return history }

        let grouped = Dictionary(grouping: history, by: \.secretId)
        var didChange = false

        for index in records.indices {
            let secretId = records[index].response.id
            guard let entries = grouped[secretId] else { continue }
            let sortedEntries = entries.sorted { $0.createdAt > $1.createdAt }
            if records[index].auditHistory != sortedEntries {
                records[index].auditHistory = sortedEntries
                didChange = true
            }
        }

        if didChange {
            try persistRecords(records, routedShareURL: routedShareURL)
        }

        return history
    }
}
