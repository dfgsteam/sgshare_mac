import Foundation
import Observation

@MainActor
@Observable
final class ShareAppModel {
    var apiKey: String
    var apiRootURLString: String
    var publicBaseURLString: String
    var draft = ShareDraft()
    var downloadDraft = SecretDownloadDraft()
    var records: [ShareRecord] = []
    var remoteHistory: [AuditLogEntry] = []
    var selectedRecordID: UUID?
    var isUploading = false
    var isLoadingHistory = false
    var isDownloadingSecret = false
    var isTestingConnection = false
    var isDeletingSecret = false
    var lastUploadSummary = ""
    var lastDownloadSummary = ""
    var connectionTestSummary = ""
    var lastHistorySyncStatus = "Noch nicht synchronisiert"
    var presentedError: String?

    private let syncService: ShareSyncService
    private let fileService: ShareFileService
    private let settingsStore: ShareSettingsStore
    private let historyStore: ShareHistoryStore
    private let workflowService: ShareWorkflowService
    private let historyCoordinator: ShareHistoryCoordinator
    private let recordService: ShareRecordService
    private let extensionInboxStore: ShareExtensionInboxStore
    private let extensionComposeInboxStore: ShareExtensionComposeInboxStore
    private var hasLoaded = false

    init() {
        let syncService = ShareSyncService()
        let fileService = ShareFileService()
        let settingsStore = ShareSettingsStore()
        let historyStore = ShareHistoryStore()
        let workflowService = ShareWorkflowService()
        let historyCoordinator = ShareHistoryCoordinator(historyStore: historyStore)
        let recordService = ShareRecordService()
        let extensionInboxStore = ShareExtensionInboxStore()
        let extensionComposeInboxStore = ShareExtensionComposeInboxStore()

        self.syncService = syncService
        self.fileService = fileService
        self.settingsStore = settingsStore
        self.historyStore = historyStore
        self.workflowService = workflowService
        self.historyCoordinator = historyCoordinator
        self.recordService = recordService
        self.extensionInboxStore = extensionInboxStore
        self.extensionComposeInboxStore = extensionComposeInboxStore
        self.apiKey = settingsStore.loadAPIKey()
        self.apiRootURLString = settingsStore.loadAPIRootURLString()
        self.publicBaseURLString = settingsStore.loadPublicBaseURLString()
    }

    var selectedRecord: ShareRecord? {
        recordService.selectedRecord(from: records, selectedRecordID: selectedRecordID)
    }

    var canUploadDraft: Bool {
        !isUploading && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.hasPayload
    }

    var canDownloadSecret: Bool {
        !isDownloadingSecret && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && downloadDraft.isReady
    }

    var apiRootURL: URL? {
        settingsStore.normalizedURL(from: apiRootURLString)
    }

    var publicBaseURL: URL? {
        settingsStore.normalizedURL(from: publicBaseURLString)
    }

    var resolvedUploadEndpoint: URL {
        settingsStore.resolvedAPIEndpoint(path: "secrets/create-upload", apiRootURLString: apiRootURLString)
    }

    var resolvedHistoryEndpoint: URL {
        settingsStore.resolvedAPIEndpoint(path: "history", apiRootURLString: apiRootURLString)
    }

    let creditsName = "Julius Hunold"
    let creditsContact = "hunold24.de"

    var selectedRecordHistory: [AuditLogEntry] {
        selectedRecord?.auditHistory ?? []
    }

    var historySummary: String {
        recordService.historySummary(for: records)
    }

    var statusCounts: [ShareRecordStatus: Int] {
        recordService.statusCounts(for: records)
    }

    var activeRecordCount: Int {
        recordService.activeRecordCount(for: records)
    }

    var deletedRecordCount: Int {
        recordService.deletedRecordCount(for: records)
    }

    var openedRecordCount: Int {
        recordService.openedRecordCount(for: records)
    }

    var expiredRecordCount: Int {
        recordService.expiredRecordCount(for: records)
    }

    var historyStorageSummary: String {
        historyStore.csvURL.path()
    }

    func load() async -> Bool {
        guard !hasLoaded else { return false }
        hasLoaded = true

        records = historyStore.loadRecords()
        selectedRecordID = records.first?.id
        let importedComposeDraft = importPendingComposeDraft()

        do {
            let importedCount = try historyCoordinator.importExtensionSubmissions(
                extensionInboxStore.popAll(),
                records: &records,
                selectedRecordID: &selectedRecordID,
                routedShareURL: routedShareURL(for:)
            )
            if importedCount > 0 {
                lastUploadSummary = L10n.format("%d Share(s) aus der macOS-Teilen-Erweiterung importiert", importedCount)
            }
        } catch {
            presentedError = error.localizedDescription
        }

        do {
            try historyCoordinator.persistRecords(records, routedShareURL: routedShareURL(for:))
        } catch {
            presentedError = error.localizedDescription
        }

        if !apiKey.isEmpty {
            await syncLocalHistoryWithServer()
        }

        return importedComposeDraft
    }

    func updateAPIKey(_ key: String) {
        apiKey = key
        settingsStore.saveAPIKey(key)
    }

    func updateAPIRootURL(_ value: String) {
        apiRootURLString = value
        settingsStore.saveAPIRootURLString(value)
    }

    func updatePublicBaseURL(_ value: String) {
        publicBaseURLString = value
        settingsStore.savePublicBaseURLString(value)
    }

    func addDraftFiles(_ urls: [URL]) {
        draft.selectedFiles.append(contentsOf: urls.filter { !draft.selectedFiles.contains($0) })
    }

    func removeDraftFile(_ url: URL) {
        draft.selectedFiles.removeAll { $0 == url }
    }

    func clearDraft() {
        draft = ShareDraft(ttlPreset: draft.ttlPreset)
    }

    func clearDownloadDraft() {
        downloadDraft = SecretDownloadDraft()
    }

    func updateRecordTitle(recordID: UUID, to value: String) {
        do {
            records = try recordService.updateTitle(in: records, recordID: recordID, to: value)
            persistRecordMutations()
        } catch {
            presentUserFacingError(error)
        }
    }

    func updateRecordFolder(recordID: UUID, to value: String) {
        records = recordService.updateFolder(in: records, recordID: recordID, to: value)
        persistRecordMutations()
    }

    func addTag(_ rawTag: String, to recordID: UUID) {
        records = recordService.addTag(rawTag, to: recordID, in: records)
        persistRecordMutations()
    }

    func removeTag(_ tag: String, from recordID: UUID) {
        records = recordService.removeTag(tag, from: recordID, in: records)
        persistRecordMutations()
    }

    func deleteRecord(recordID: UUID) {
        let result = recordService.deleteRecord(recordID, from: records, selectedRecordID: selectedRecordID)
        records = result.records
        selectedRecordID = result.selectedRecordID
        persistRecordMutations()
    }

    @discardableResult
    func deleteSecretOnServer(recordID: UUID) async -> Bool {
        do {
            guard let record = records.first(where: { $0.id == recordID }) else {
                throw ShareClientError.validation("Der lokale Eintrag wurde nicht gefunden.")
            }
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }
            let deleteToken = try workflowService.validateDelete(record: record, apiKey: apiKey, apiRootURL: apiRootURL)

            isDeletingSecret = true
            defer { isDeletingSecret = false }

            try await syncService.deleteSecret(
                apiKey: apiKey,
                apiRootURL: apiRootURL,
                secretId: record.response.id,
                deleteToken: deleteToken
            )

            await refreshRemoteHistory(secretId: record.response.id)
            return true
        } catch {
            isDeletingSecret = false
            presentUserFacingError(error)
            return false
        }
    }

    func deleteLocalHistory() {
        records = []
        remoteHistory = []
        selectedRecordID = nil
        lastHistorySyncStatus = "Verlauf gelöscht"

        historyStore.deleteAllLocalHistory()
    }

    func prepareDownloadDraft(from response: SecretResponse) {
        let password = records.first(where: { $0.response.id == response.id })?.password
        downloadDraft = workflowService.prepareDownloadDraft(
            from: response,
            shareLink: routedShareURL(for: response).absoluteString,
            password: password
        )
    }

    func consumeDownloadLink() {
        do {
            downloadDraft = try workflowService.applyShareLink(to: downloadDraft)
        } catch {
            presentUserFacingError(error)
        }
    }

    @discardableResult
    func uploadDraft() async -> Bool {
        do {
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }
            try workflowService.validateUploadDraft(draft, apiKey: apiKey, apiRootURL: apiRootURL)

            isUploading = true
            defer { isUploading = false }

            let response = try await syncService.uploadSecret(apiKey: apiKey, apiRootURL: apiRootURL, draft: draft)
            try historyCoordinator.recordUpload(
                response: response,
                sourceDraft: draft,
                records: &records,
                selectedRecordID: &selectedRecordID,
                routedShareURL: routedShareURL(for:)
            )
            lastUploadSummary = routedShareURL(for: response).absoluteString
            draft = ShareDraft()
            await refreshRemoteHistory(secretId: response.id)
            return true
        } catch {
            isUploading = false
            presentUserFacingError(error)
            return false
        }
    }

    func quickShareDroppedFiles(_ urls: [URL]) {
        Task {
            guard let quickDraft = workflowService.quickShareDraft(from: urls, ttlPreset: draft.ttlPreset) else { return }
            draft = quickDraft

            await uploadDraft()
        }
    }

    @discardableResult
    func importPendingComposeDraft() -> Bool {
        guard let pendingDraft = extensionComposeInboxStore.popDraft() else {
            return false
        }

        draft = pendingDraft
        return true
    }

    func refreshRemoteHistory(secretId: String? = nil) async {
        do {
            guard !apiKey.isEmpty else { return }
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }

            isLoadingHistory = true
            defer { isLoadingHistory = false }

            let history = try await syncService.loadHistory(apiKey: apiKey, apiRootURL: apiRootURL, secretId: secretId)

            if let secretId, !secretId.isEmpty {
                remoteHistory = try historyCoordinator.cacheHistory(
                    history,
                    for: secretId,
                    records: &records,
                    routedShareURL: routedShareURL(for:)
                )
            } else {
                remoteHistory = try historyCoordinator.mergeRemoteHistory(
                    history,
                    into: &records,
                    routedShareURL: routedShareURL(for:)
                )
            }
            lastHistorySyncStatus = "Synchronisiert: \(Date().formatted(date: .numeric, time: .shortened))"
        } catch {
            isLoadingHistory = false
            lastHistorySyncStatus = "Fehler: \(error.localizedDescription)"
            presentUserFacingError(error)
        }
    }

    func syncLocalHistoryWithServer() async {
        do {
            guard !apiKey.isEmpty else { return }
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }

            let activeRecordCount = records.filter { !$0.status.isDeleted }.count
            if activeRecordCount == 0 {
                let skippedCount = records.filter { $0.status.isDeleted }.count
                lastHistorySyncStatus = "Keine aktiven Secrets für Auto-Sync (\(skippedCount) gelöscht)."
                return
            }

            isLoadingHistory = true
            defer { isLoadingHistory = false }

            let result = await syncService.syncHistory(
                for: records,
                apiKey: apiKey,
                apiRootURL: apiRootURL
            )

            for (secretId, history) in result.historiesBySecretID {
                remoteHistory = try historyCoordinator.cacheHistory(
                    history,
                    for: secretId,
                    records: &records,
                    routedShareURL: routedShareURL(for:)
                )
            }

            let timestamp = Date().formatted(date: .numeric, time: .shortened)

            if let firstError = result.firstError {
                lastHistorySyncStatus = "Teilweise synchronisiert: \(result.syncedCount) aktiv, \(result.skippedCount) gelöscht (\(timestamp))"
                presentUserFacingError(firstError)
                return
            }

            lastHistorySyncStatus = "Synchronisiert: \(result.syncedCount) aktiv, \(result.skippedCount) gelöscht (\(timestamp))"
        } catch {
            isLoadingHistory = false
            lastHistorySyncStatus = "Fehler: \(error.localizedDescription)"
            presentUserFacingError(error)
        }
    }

    func testConnection() async {
        do {
            guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ShareClientError.validation("Bitte zuerst einen API-Key eintragen.")
            }
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }

            isTestingConnection = true
            defer { isTestingConnection = false }

            try await syncService.testConnection(apiKey: apiKey, apiRootURL: apiRootURL)
            connectionTestSummary = "Verbindung erfolgreich: \(resolvedHistoryEndpoint.absoluteString)"
        } catch {
            isTestingConnection = false
            connectionTestSummary = "Fehlgeschlagen: \(resolvedHistoryEndpoint.absoluteString)"
            presentUserFacingError(error)
        }
    }

    func downloadSecretBundle() async {
        do {
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }
            try workflowService.validateDownloadDraft(downloadDraft, apiKey: apiKey, apiRootURL: apiRootURL)

            isDownloadingSecret = true
            defer { isDownloadingSecret = false }

            let revealed = try await syncService.revealSecret(apiKey: apiKey, apiRootURL: apiRootURL, draft: downloadDraft)
            var zipData: Data?
            if !revealed.attachments.isEmpty {
                zipData = try await syncService.downloadAttachmentZIP(apiKey: apiKey, apiRootURL: apiRootURL, draft: downloadDraft)
            }

            let result = try fileService.writeDownloadBundle(
                revealed: revealed,
                secretId: downloadDraft.trimmedSecretId,
                zipData: zipData
            )

            lastDownloadSummary = result.targetDirectory.path()
        } catch {
            isDownloadingSecret = false
            presentUserFacingError(error)
        }
    }

    func routedShareURL(for response: SecretResponse) -> URL {
        routedURL(from: response.shareURL)
    }

    func routedDeleteURL(for response: SecretResponse) -> URL {
        if let deleteURL = response.deleteURL {
            return routedURL(from: deleteURL)
        }
        return response.shareURL
    }

    func routedAttachmentURL(for attachment: AttachmentMetadata) -> URL? {
        guard let url = attachment.downloadURL else { return nil }
        return routedURL(from: url)
    }

    private func persistRecordMutations() {
        do {
            try historyCoordinator.persistRecords(records, routedShareURL: routedShareURL(for:))
        } catch {
            presentedError = error.localizedDescription
        }
    }

    private func routedURL(from originalURL: URL) -> URL {
        guard let publicBaseURL else { return originalURL }
        return publicBaseURL.appending(path: originalURL.path()).appending(queryItems: queryItems(from: originalURL))
    }

    private func queryItems(from url: URL) -> [URLQueryItem] {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    }

}

extension ShareAppModel {
    func presentUserFacingError(_ error: Error) {
        if let clientError = error as? ShareClientError {
            presentedError = clientError.localizedDescription
            return
        }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                presentedError = "Keine Internetverbindung verfügbar."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                presentedError = "Der Server konnte nicht erreicht werden. Bitte API-URL, DNS und Netzwerkzugriff prüfen."
            case .timedOut:
                presentedError = "Die Anfrage hat zu lange gedauert. Bitte erneut versuchen."
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted:
                presentedError = "Die TLS-Verbindung zum Server ist fehlgeschlagen."
            default:
                presentedError = urlError.localizedDescription
            }
            return
        }

        presentedError = error.localizedDescription
    }
}
