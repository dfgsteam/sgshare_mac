import AppKit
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

    private let apiClient = ShareAPIClient()
    private let storageDirectoryURL: URL
    private let storageURL: URL
    private let csvURL: URL
    private let secretsDirectoryURL: URL
    private var hasLoaded = false

    init() {
        self.apiKey = UserDefaults.standard.string(forKey: Self.apiKeyDefaultsKey) ?? ""
        self.apiRootURLString = UserDefaults.standard.string(forKey: Self.apiRootURLDefaultsKey) ?? "https://share.sgalinski.de/api"
        self.publicBaseURLString = UserDefaults.standard.string(forKey: Self.publicBaseURLDefaultsKey) ?? "https://share.sgalinski.de"

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = appSupport.appending(path: "sgshare_desktop", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let secretsDirectory = directory.appending(path: "secrets", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: secretsDirectory, withIntermediateDirectories: true)
        self.storageDirectoryURL = directory
        self.storageURL = directory.appending(path: "history.json")
        self.csvURL = directory.appending(path: "history.csv")
        self.secretsDirectoryURL = secretsDirectory
    }

    var selectedRecord: ShareRecord? {
        guard let selectedRecordID else { return records.first }
        return records.first(where: { $0.id == selectedRecordID })
    }

    var canUploadDraft: Bool {
        !isUploading && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.hasPayload
    }

    var canDownloadSecret: Bool {
        !isDownloadingSecret && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && downloadDraft.isReady
    }

    var apiRootURL: URL? {
        normalizedURL(from: apiRootURLString)
    }

    var publicBaseURL: URL? {
        normalizedURL(from: publicBaseURLString)
    }

    var resolvedUploadEndpoint: URL {
        resolvedAPIEndpoint(path: "secrets/create-upload")
    }

    var resolvedHistoryEndpoint: URL {
        resolvedAPIEndpoint(path: "history")
    }

    let creditsName = "Julius Hunold"
    let creditsContact = "hunold24.de"

    var selectedRecordHistory: [AuditLogEntry] {
        selectedRecord?.auditHistory ?? []
    }

    var historySummary: String {
        "\(records.count) Einträge im Verlauf"
    }

    var statusCounts: [ShareRecordStatus: Int] {
        var counts = Dictionary(uniqueKeysWithValues: ShareRecordStatus.allCases.map { ($0, 0) })

        for record in records {
            counts[record.status, default: 0] += 1
        }

        return counts
    }

    var activeRecordCount: Int {
        records.filter { !$0.status.isDeleted }.count
    }

    var deletedRecordCount: Int {
        records.filter { $0.status.isDeleted }.count
    }

    var openedRecordCount: Int {
        records.filter { record in
            if record.status == .revealed || record.status == .downloaded || record.status == .deletedOneTime {
                return true
            }
            return record.auditHistory.contains(where: { $0.type == .reveal })
        }.count
    }

    var expiredRecordCount: Int {
        records.filter { $0.status == .deletedExpired }.count
    }

    var historyStorageSummary: String {
        csvURL.path()
    }

    func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true

        records = loadRecordsFromDisk()
        selectedRecordID = records.first?.id

        do {
            try persistStructuredHistory()
        } catch {
            presentedError = error.localizedDescription
        }

        if !apiKey.isEmpty {
            await syncLocalHistoryWithServer()
        }
    }

    func updateAPIKey(_ key: String) {
        apiKey = key
        UserDefaults.standard.set(key, forKey: Self.apiKeyDefaultsKey)
    }

    func updateAPIRootURL(_ value: String) {
        apiRootURLString = value
        UserDefaults.standard.set(value, forKey: Self.apiRootURLDefaultsKey)
    }

    func updatePublicBaseURL(_ value: String) {
        publicBaseURLString = value
        UserDefaults.standard.set(value, forKey: Self.publicBaseURLDefaultsKey)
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
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            presentedError = "Der Titel darf nicht leer sein."
            return
        }

        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        guard records[index].title != trimmed else { return }

        records[index].title = trimmed
        persistRecordMutations()
    }

    func updateRecordFolder(recordID: UUID, to value: String) {
        let normalizedFolder = normalizedFolderName(from: value)
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        guard records[index].folder != normalizedFolder else { return }

        records[index].folder = normalizedFolder
        persistRecordMutations()
    }

    func addTag(_ rawTag: String, to recordID: UUID) {
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }

        let alreadyExists = records[index].tags.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        guard !alreadyExists else { return }

        records[index].tags.append(trimmed)
        persistRecordMutations()
    }

    func removeTag(_ tag: String, from recordID: UUID) {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        let previousCount = records[index].tags.count
        records[index].tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
        guard records[index].tags.count != previousCount else { return }

        persistRecordMutations()
    }

    func deleteRecord(recordID: UUID) {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        records.remove(at: index)

        if selectedRecordID == recordID {
            selectedRecordID = records.first?.id
        }

        persistRecordMutations()
    }

    @discardableResult
    func deleteSecretOnServer(recordID: UUID) async -> Bool {
        do {
            guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ShareClientError.validation("Bitte zuerst einen API-Key eintragen.")
            }
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }
            guard let record = records.first(where: { $0.id == recordID }) else {
                throw ShareClientError.validation("Der lokale Eintrag wurde nicht gefunden.")
            }
            guard !record.status.isDeleted else {
                throw ShareClientError.validation("Dieses Secret ist bereits gelöscht.")
            }

            isDeletingSecret = true
            defer { isDeletingSecret = false }

            try await apiClient.deleteSecret(
                apiKey: apiKey,
                apiRootURL: apiRootURL,
                secretId: record.response.id,
                deleteToken: record.response.deleteToken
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

        try? FileManager.default.removeItem(at: storageURL)
        try? FileManager.default.removeItem(at: csvURL)
        try? FileManager.default.removeItem(at: secretsDirectoryURL)
        try? FileManager.default.createDirectory(at: secretsDirectoryURL, withIntermediateDirectories: true)
    }

    func prepareDownloadDraft(from response: SecretResponse) {
        downloadDraft.shareLink = routedShareURL(for: response).absoluteString
        downloadDraft.secretId = response.id
        downloadDraft.token = response.shareToken
        if let record = records.first(where: { $0.response.id == response.id }) {
            downloadDraft.password = record.password ?? ""
        } else {
            downloadDraft.password = ""
        }
    }

    func consumeDownloadLink() {
        guard !downloadDraft.trimmedShareLink.isEmpty else { return }
        guard let parts = parseSecretLink(downloadDraft.trimmedShareLink) else {
            presentedError = "Der Share-Link konnte nicht gelesen werden. Erwartet wird ein Link wie `.../s/SECRET.TOKEN`."
            return
        }

        downloadDraft.secretId = parts.secretId
        downloadDraft.token = parts.token
    }

    func uploadDraft() async {
        do {
            try validateDraft()
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }

            isUploading = true
            defer { isUploading = false }

            let response = try await apiClient.uploadSecret(apiKey: apiKey, apiRootURL: apiRootURL, draft: draft)
            try persistUploadResponse(response, sourceDraft: draft)
            lastUploadSummary = routedShareURL(for: response).absoluteString
            draft = ShareDraft()
            await refreshRemoteHistory(secretId: response.id)
        } catch {
            isUploading = false
            presentUserFacingError(error)
        }
    }

    func quickShareDroppedFiles(_ urls: [URL]) {
        Task {
            let uniqueURLs = urls.filter { $0.isFileURL }
            guard !uniqueURLs.isEmpty else { return }

            let previousDraft = draft
            draft = ShareDraft(
                title: "",
                content: "",
                ttlPreset: previousDraft.ttlPreset,
                oneTime: false,
                password: "",
                selectedFiles: uniqueURLs
            )

            await uploadDraft()
        }
    }

    func refreshRemoteHistory(secretId: String? = nil) async {
        do {
            guard !apiKey.isEmpty else { return }
            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }

            isLoadingHistory = true
            defer { isLoadingHistory = false }

            let history = try await apiClient.loadHistory(apiKey: apiKey, apiRootURL: apiRootURL, secretId: secretId)

            if let secretId, !secretId.isEmpty {
                updateCachedHistory(history, for: secretId)
            } else {
                mergeServerHistoryIntoLocalRecords(history)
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

            var activeSecretIDs: [String] = []
            var seenSecretIDs = Set<String>()

            for record in records where !record.status.isDeleted {
                let secretId = record.response.id
                if seenSecretIDs.insert(secretId).inserted {
                    activeSecretIDs.append(secretId)
                }
            }

            if activeSecretIDs.isEmpty {
                let skippedCount = records.filter { $0.status.isDeleted }.count
                lastHistorySyncStatus = "Keine aktiven Secrets für Auto-Sync (\(skippedCount) gelöscht)."
                return
            }

            isLoadingHistory = true
            defer { isLoadingHistory = false }

            var syncedCount = 0
            var firstError: Error?

            for secretId in activeSecretIDs {
                do {
                    let history = try await apiClient.loadHistory(apiKey: apiKey, apiRootURL: apiRootURL, secretId: secretId)
                    updateCachedHistory(history, for: secretId)
                    syncedCount += 1
                } catch {
                    if firstError == nil {
                        firstError = error
                    }
                }
            }

            let skippedCount = records.filter { $0.status.isDeleted }.count
            let timestamp = Date().formatted(date: .numeric, time: .shortened)

            if let firstError {
                lastHistorySyncStatus = "Teilweise synchronisiert: \(syncedCount) aktiv, \(skippedCount) gelöscht (\(timestamp))"
                presentUserFacingError(firstError)
                return
            }

            lastHistorySyncStatus = "Synchronisiert: \(syncedCount) aktiv, \(skippedCount) gelöscht (\(timestamp))"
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

            try await apiClient.testConnection(apiKey: apiKey, apiRootURL: apiRootURL)
            connectionTestSummary = "Verbindung erfolgreich: \(resolvedHistoryEndpoint.absoluteString)"
        } catch {
            isTestingConnection = false
            connectionTestSummary = "Fehlgeschlagen: \(resolvedHistoryEndpoint.absoluteString)"
            presentUserFacingError(error)
        }
    }

    func downloadSecretBundle() async {
        do {
            guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ShareClientError.validation("Bitte zuerst einen API-Key eintragen.")
            }

            guard let apiRootURL else {
                throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
            }

            guard !downloadDraft.trimmedSecretId.isEmpty, !downloadDraft.trimmedToken.isEmpty else {
                throw ShareClientError.validation("Secret-ID und Share-Token sind erforderlich.")
            }

            let targetDirectory = try chooseTargetDirectory()

            isDownloadingSecret = true
            defer { isDownloadingSecret = false }

            let revealed = try await apiClient.revealSecret(apiKey: apiKey, apiRootURL: apiRootURL, draft: downloadDraft)
            let baseName = "secret-\(downloadDraft.trimmedSecretId)"

            if !revealed.content.isEmpty {
                let textURL = targetDirectory.appending(path: "\(baseName).txt")
                try revealed.content.write(to: textURL, atomically: true, encoding: .utf8)
            }

            if !revealed.attachments.isEmpty {
                let zipData = try await apiClient.downloadAttachmentZIP(apiKey: apiKey, apiRootURL: apiRootURL, draft: downloadDraft)
                let zipURL = targetDirectory.appending(path: "\(baseName).zip")
                try zipData.write(to: zipURL, options: .atomic)
            }

            lastDownloadSummary = targetDirectory.path()
        } catch {
            isDownloadingSecret = false
            presentUserFacingError(error)
        }
    }

    func routedShareURL(for response: SecretResponse) -> URL {
        routedURL(from: response.shareURL)
    }

    func routedDeleteURL(for response: SecretResponse) -> URL {
        routedURL(from: response.deleteURL)
    }

    func routedAttachmentURL(for attachment: AttachmentMetadata) -> URL? {
        guard let url = attachment.downloadURL else { return nil }
        return routedURL(from: url)
    }

    private func validateDraft() throws {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ShareClientError.validation("Bitte zuerst einen API-Key eintragen.")
        }

        guard !draft.trimmedContent.isEmpty || !draft.selectedFiles.isEmpty else {
            throw ShareClientError.validation("Es muss mindestens Text oder eine Datei vorhanden sein.")
        }

        if !draft.password.isEmpty && draft.password.count < 8 {
            throw ShareClientError.validation("Das Passwort muss mindestens 8 Zeichen lang sein.")
        }

        if draft.selectedFiles.count > 20 {
            throw ShareClientError.validation("Es sind maximal 20 Dateien erlaubt.")
        }
    }

    private func persistUploadResponse(_ response: SecretResponse, sourceDraft: ShareDraft) throws {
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
        try saveRecordsToDisk()
        try persistStructuredHistory()
    }

    private func updateCachedHistory(_ history: [AuditLogEntry], for secretId: String) {
        remoteHistory = history

        guard let index = records.firstIndex(where: { $0.response.id == secretId }) else {
            return
        }

        records[index].auditHistory = history
        try? saveRecordsToDisk()
        try? persistStructuredHistory()
    }

    private func mergeServerHistoryIntoLocalRecords(_ history: [AuditLogEntry]) {
        remoteHistory = history

        guard !records.isEmpty else { return }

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
            try? saveRecordsToDisk()
            try? persistStructuredHistory()
        }
    }

    private func persistStructuredHistory() throws {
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
                escapeCSV(routedShareURL(for: record.response).absoluteString),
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

    private func escapeCSV(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    private func normalizedFolderName(from value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func persistRecordMutations() {
        do {
            try saveRecordsToDisk()
            try persistStructuredHistory()
        } catch {
            presentedError = error.localizedDescription
        }
    }

    private func normalizedURL(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard var components = URLComponents(string: trimmed) else { return nil }
        if components.scheme == nil {
            components.scheme = "https"
        }
        return components.url
    }

    private func resolvedAPIEndpoint(path: String) -> URL {
        guard let apiRootURL else {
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

    private func routedURL(from originalURL: URL) -> URL {
        guard let publicBaseURL else { return originalURL }
        return publicBaseURL.appending(path: originalURL.path()).appending(queryItems: queryItems(from: originalURL))
    }

    private func queryItems(from url: URL) -> [URLQueryItem] {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    }

    private func parseSecretLink(_ string: String) -> (secretId: String, token: String)? {
        guard let url = URL(string: string) else { return nil }
        let path = url.path
        guard let shareRange = path.range(of: "/s/") else { return nil }
        let suffix = path[shareRange.upperBound...]
        let lastComponent = suffix.split(separator: "/").first.map(String.init) ?? ""
        let parts = lastComponent.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    private func chooseTargetDirectory() throws -> URL {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Herunterladen"

        guard panel.runModal() == .OK, let url = panel.url else {
            throw ShareClientError.validation("Kein Zielordner ausgewählt.")
        }

        return url
    }

    private func loadRecordsFromDisk() -> [ShareRecord] {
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

    private func saveRecordsToDisk() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)
        try data.write(to: storageURL, options: .atomic)
    }

    private static let apiKeyDefaultsKey = "share.apiKey"
    private static let apiRootURLDefaultsKey = "share.apiRootURL"
    private static let publicBaseURLDefaultsKey = "share.publicBaseURL"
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
