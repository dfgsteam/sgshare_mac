import Foundation
import UniformTypeIdentifiers

enum SharedConfig {
    static let appGroupIdentifier = "group.t.sgshare-desktop"
    static let mainAppBundleIdentifier = "t.sgshare-desktop"
    static let apiKeyKey = "share.apiKey"
    static let apiRootURLKey = "share.apiRootURL"
    static let extensionOutboxKey = "share.extensionOutbox"
    static let extensionComposeDraftKey = "share.extensionComposeDraft"

    static func appGroupDefaults() -> UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }

    static func pendingComposeDraftDirectory(fileManager: FileManager = .default) throws -> URL {
        guard let containerURL = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            throw ShareClientError.validation("Der gemeinsame App-Container ist nicht verfügbar.")
        }

        return containerURL.appendingPathComponent("PendingComposeDraft", isDirectory: true)
    }

    static func normalizedAPIRootURL(from string: String) -> URL? {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }

        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }

        var path = components.path
        if path.hasSuffix("/") {
            path.removeLast()
        }
        if path.hasSuffix("/v1") {
            path = String(path.dropLast(3))
        }
        if path.isEmpty {
            path = "/api"
        }

        components.path = path
        return components.url ?? url
    }
}

enum TTLPreset: String, CaseIterable, Codable, Identifiable {
    case minutes15
    case minutes60
    case hours12
    case hours24
    case days2
    case days3
    case days4
    case days7

    var id: String { rawValue }

    var seconds: Int {
        switch self {
        case .minutes15: 900
        case .minutes60: 3_600
        case .hours12: 43_200
        case .hours24: 86_400
        case .days2: 172_800
        case .days3: 259_200
        case .days4: 345_600
        case .days7: 604_800
        }
    }

    var label: String {
        switch self {
        case .minutes15: "15 min"
        case .minutes60: "60 min"
        case .hours12: "12 h"
        case .hours24: "24 h"
        case .days2: "2 d"
        case .days3: "3 d"
        case .days4: "4 d"
        case .days7: "7 d"
        }
    }
}

struct ShareDraft {
    var title = ""
    var content = ""
    var ttlPreset: TTLPreset = .hours24
    var oneTime = false
    var password = ""
    var selectedFiles: [URL] = []

    var trimmedContent: String {
        content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var ttl: Int {
        ttlPreset.seconds
    }

    var hasPayload: Bool {
        !trimmedContent.isEmpty || !selectedFiles.isEmpty
    }

    var normalizedTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }

        if !trimmedContent.isEmpty {
            return String(trimmedContent.prefix(40))
        }

        if let firstFile = selectedFiles.first {
            return firstFile.lastPathComponent
        }

        return "Unbenannter Share"
    }
}

struct SecretResponse: Codable {
    let id: String
    let shareToken: String
    let deleteToken: String?
    let shareURL: URL
    let deleteURL: URL?
    let expiresAt: Date
    let contentSHA512: String?
    let combinedSHA512: String?
    let attachmentCount: Int
    let attachments: [AttachmentMetadata]

    enum CodingKeys: String, CodingKey {
        case id
        case shareToken
        case deleteToken
        case shareURL = "shareUrl"
        case deleteURL = "deleteUrl"
        case expiresAt
        case contentSHA512 = "contentSha512"
        case combinedSHA512 = "combinedSha512"
        case attachmentCount
        case attachments
    }
}

struct AttachmentMetadata: Codable {
    let id: String
    let filename: String?
    let size: Int?
    let mimeType: String?
    let sha512: String?
    let downloadURL: URL?

    enum CodingKeys: String, CodingKey {
        case id
        case filename
        case size
        case mimeType
        case sha512
        case downloadURL = "downloadUrl"
    }
}

struct ExtensionShareSubmission: Codable {
    let title: String
    let content: String
    let ttl: Int
    let oneTime: Bool
    let password: String?
    let fileNames: [String]
    let createdAt: Date
    let response: SecretResponse
}

struct ShareExtensionOutboxStore {
    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = SharedConfig.appGroupDefaults() ?? .standard) {
        self.defaults = defaults
    }

    func append(_ submission: ExtensionShareSubmission) throws {
        var submissions = loadAll()
        submissions.removeAll { $0.response.id == submission.response.id }
        submissions.insert(submission, at: 0)
        let data = try encoder.encode(submissions)
        defaults.set(data, forKey: SharedConfig.extensionOutboxKey)
    }

    private func loadAll() -> [ExtensionShareSubmission] {
        guard let data = defaults.data(forKey: SharedConfig.extensionOutboxKey) else {
            return []
        }

        return (try? decoder.decode([ExtensionShareSubmission].self, from: data)) ?? []
    }
}

struct PendingExtensionComposeDraft: Codable {
    let title: String
    let content: String
    let ttlPreset: TTLPreset
    let oneTime: Bool
    let password: String
    let selectedFilePaths: [String]
}

struct ShareExtensionComposeOutboxStore {
    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let encoder = JSONEncoder()

    init(
        defaults: UserDefaults = SharedConfig.appGroupDefaults() ?? .standard,
        fileManager: FileManager = .default
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
    }

    func save(_ draft: ShareDraft) throws {
        let copiedFiles = try copyDraftFiles(from: draft.selectedFiles)
        let pendingDraft = PendingExtensionComposeDraft(
            title: draft.title,
            content: draft.content,
            ttlPreset: draft.ttlPreset,
            oneTime: draft.oneTime,
            password: draft.password,
            selectedFilePaths: copiedFiles.map(\.path)
        )
        let data = try encoder.encode(pendingDraft)
        defaults.set(data, forKey: SharedConfig.extensionComposeDraftKey)
    }

    private func copyDraftFiles(from urls: [URL]) throws -> [URL] {
        guard !urls.isEmpty else { return [] }

        let rootDirectory = try SharedConfig.pendingComposeDraftDirectory(fileManager: fileManager)
        let destinationDirectory = rootDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        return try urls.map { sourceURL in
            if sourceURL.path().hasPrefix(rootDirectory.path() + "/") {
                return sourceURL
            }

            let destinationURL = uniqueDestinationURL(for: sourceURL, in: destinationDirectory)
            let requiresScopedAccess = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if requiresScopedAccess {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
            return destinationURL
        }
    }

    private func uniqueDestinationURL(for sourceURL: URL, in directory: URL) -> URL {
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let pathExtension = sourceURL.pathExtension
        var candidateURL = directory.appendingPathComponent(sourceURL.lastPathComponent, isDirectory: false)
        var duplicateIndex = 2

        while fileManager.fileExists(atPath: candidateURL.path()) {
            let candidateName = pathExtension.isEmpty
                ? "\(baseName)-\(duplicateIndex)"
                : "\(baseName)-\(duplicateIndex).\(pathExtension)"
            candidateURL = directory.appendingPathComponent(candidateName, isDirectory: false)
            duplicateIndex += 1
        }

        return candidateURL
    }
}

struct APIProblemResponse: Decodable {
    let message: String?
    let title: String?
    let detail: String?

    var displayMessage: String {
        message ?? detail ?? title ?? "Unbekannter API-Fehler"
    }
}

enum ShareClientError: LocalizedError {
    case invalidURL
    case validation(String)
    case invalidResponse
    case serverError(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Die API-URL ist ungültig."
        case .validation(let message):
            return message
        case .invalidResponse:
            return "Die Server-Antwort war ungültig."
        case .serverError(let statusCode, let message):
            if statusCode == 401 {
                return "Der API-Key ist ungültig oder fehlt."
            }
            if statusCode == 500 {
                return "Der Server konnte die Anfrage intern nicht verarbeiten. \(message)"
            }
            return message
        }
    }
}

struct ShareAPIClient {
    func uploadSecret(apiKey: String, apiRootURL: URL, draft: ShareDraft) async throws -> SecretResponse {
        var request = URLRequest(url: endpointURL(root: apiRootURL, path: "secrets/create-upload"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "X-API-KEY")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = try createMultipartBody(boundary: boundary, draft: draft)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        return try JSONDecoder().decode(SecretResponse.self, from: data)
    }

    private func createMultipartBody(boundary: String, draft: ShareDraft) throws -> Data {
        var body = Data()

        if !draft.trimmedContent.isEmpty {
            appendField(named: "content", value: draft.trimmedContent, boundary: boundary, to: &body)
        }

        appendField(named: "ttl", value: String(draft.ttl), boundary: boundary, to: &body)
        appendField(named: "oneTime", value: draft.oneTime ? "true" : "false", boundary: boundary, to: &body)

        if !draft.password.isEmpty {
            appendField(named: "password", value: draft.password, boundary: boundary, to: &body)
        }

        for fileURL in draft.selectedFiles {
            let data = try Data(contentsOf: fileURL)
            let contentType = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            appendFile(
                named: "attachments[]",
                fileName: fileURL.lastPathComponent,
                mimeType: contentType,
                data: data,
                boundary: boundary,
                to: &body
            )
        }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }

    private func appendField(named name: String, value: String, boundary: String, to body: inout Data) {
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(value)\r\n".data(using: .utf8)!)
    }

    private func appendFile(named name: String, fileName: String, mimeType: String, data: Data, boundary: String, to body: inout Data) {
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n".data(using: .utf8)!)
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ShareClientError.invalidResponse
        }

        guard (200 ... 299).contains(httpResponse.statusCode) else {
            let message = (try? JSONDecoder().decode(APIProblemResponse.self, from: data).displayMessage)
                ?? String(decoding: data, as: UTF8.self)
            throw ShareClientError.serverError(httpResponse.statusCode, message)
        }
    }

    private func endpointURL(root: URL, path: String) -> URL {
        let normalizedRoot = normalizeAPIRoot(root)
        return normalizedRoot.appending(path: "v1/\(path)")
    }

    private func normalizeAPIRoot(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }

        var path = components.path
        if path.hasSuffix("/") {
            path.removeLast()
        }
        if path.hasSuffix("/v1") {
            path = String(path.dropLast(3))
        }
        if path.isEmpty {
            path = "/api"
        }
        components.path = path
        return components.url ?? url
    }
}
