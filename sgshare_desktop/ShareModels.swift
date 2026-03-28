import Foundation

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

struct SecretDownloadDraft {
    var shareLink = ""
    var secretId = ""
    var token = ""
    var password = ""

    var trimmedShareLink: String {
        shareLink.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedSecretId: String {
        secretId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedToken: String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedPassword: String {
        password.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isReady: Bool {
        !trimmedSecretId.isEmpty && !trimmedToken.isEmpty
    }
}

struct ShareRecord: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var folder: String?
    var tags: [String]
    let content: String
    let ttl: Int
    let oneTime: Bool
    let passwordProtected: Bool
    let password: String?
    let fileNames: [String]
    let createdAt: Date
    let response: SecretResponse
    var auditHistory: [AuditLogEntry] = []

    var contentPreview: String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Kein Text"
        }
        return String(trimmed.prefix(120))
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case folder
        case tags
        case content
        case contentPreview
        case ttl
        case oneTime
        case passwordProtected
        case password
        case fileNames
        case createdAt
        case response
        case auditHistory
    }

    init(
        id: UUID,
        title: String,
        folder: String? = nil,
        tags: [String] = [],
        content: String,
        ttl: Int,
        oneTime: Bool,
        passwordProtected: Bool,
        password: String?,
        fileNames: [String],
        createdAt: Date,
        response: SecretResponse,
        auditHistory: [AuditLogEntry] = []
    ) {
        self.id = id
        self.title = title
        self.folder = Self.normalizedFolder(folder)
        self.tags = Self.normalizedTags(tags)
        self.content = content
        self.ttl = ttl
        self.oneTime = oneTime
        self.passwordProtected = passwordProtected
        self.password = password
        self.fileNames = fileNames
        self.createdAt = createdAt
        self.response = response
        self.auditHistory = auditHistory
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        folder = Self.normalizedFolder(try container.decodeIfPresent(String.self, forKey: .folder))
        tags = Self.normalizedTags(try container.decodeIfPresent([String].self, forKey: .tags) ?? [])
        content = try container.decodeIfPresent(String.self, forKey: .content)
            ?? container.decodeIfPresent(String.self, forKey: .contentPreview)
            ?? ""
        ttl = try container.decode(Int.self, forKey: .ttl)
        oneTime = try container.decode(Bool.self, forKey: .oneTime)
        passwordProtected = try container.decode(Bool.self, forKey: .passwordProtected)
        password = nil
        fileNames = try container.decodeIfPresent([String].self, forKey: .fileNames) ?? []
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        if let persistedResponse = try? container.decode(PersistedSecretResponse.self, forKey: .response) {
            response = persistedResponse.secretResponse
        } else {
            response = try container.decode(SecretResponse.self, forKey: .response)
        }
        auditHistory = try container.decodeIfPresent([AuditLogEntry].self, forKey: .auditHistory) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(folder, forKey: .folder)
        try container.encode(tags, forKey: .tags)
        try container.encode(content, forKey: .content)
        try container.encode(ttl, forKey: .ttl)
        try container.encode(oneTime, forKey: .oneTime)
        try container.encode(passwordProtected, forKey: .passwordProtected)
        try container.encodeNil(forKey: .password)
        try container.encode(fileNames, forKey: .fileNames)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(PersistedSecretResponse(secretResponse: response), forKey: .response)
        try container.encode(auditHistory, forKey: .auditHistory)
    }

    private static func normalizedFolder(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizedTags(_ value: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []

        for tag in value {
            let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let normalizedKey = trimmed.lowercased()
            guard seen.insert(normalizedKey).inserted else { continue }
            result.append(trimmed)
        }

        return result
    }
}

enum ShareRecordStatus: String, Equatable, CaseIterable, Identifiable {
    case created
    case revealed
    case downloaded
    case deletedManual
    case deletedOneTime
    case deletedExpired

    var id: String { rawValue }

    var label: String {
        switch self {
        case .created: "Aktiv"
        case .revealed: "Angezeigt"
        case .downloaded: "Download"
        case .deletedManual: "Gelöscht"
        case .deletedOneTime: "Einmalig verbraucht"
        case .deletedExpired: "Abgelaufen"
        }
    }

    var isDeleted: Bool {
        switch self {
        case .deletedManual, .deletedOneTime, .deletedExpired: true
        case .created, .revealed, .downloaded: false
        }
    }
}

extension ShareRecord {
    var status: ShareRecordStatus {
        guard let latestEntry = auditHistory.max(by: { $0.createdAt < $1.createdAt }) else {
            if response.expiresAt < Date() {
                return .deletedExpired
            }
            return .created
        }

        if latestEntry.type != .delete, response.expiresAt < Date() {
            return .deletedExpired
        }

        switch latestEntry.type {
        case .create:
            return .created
        case .reveal:
            return .revealed
        case .download:
            return .downloaded
        case .delete:
            let reason = latestEntry.reason?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch reason {
            case "one-time":
                return .deletedOneTime
            case "expired":
                return .deletedExpired
            default:
                return .deletedManual
            }
        }
    }
}

struct SecretResponse: Codable, Equatable {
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

struct AttachmentMetadata: Codable, Equatable, Identifiable {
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

struct RevealRequest: Codable, Equatable {
    let token: String
    let password: String?
}

struct DeleteRequest: Codable, Equatable {
    let deleteToken: String
}

struct RevealResponse: Codable, Equatable {
    let content: String
    let contentSHA512: String?
    let combinedSHA512: String?
    let attachments: [AttachmentMetadata]

    enum CodingKeys: String, CodingKey {
        case content
        case contentSHA512 = "contentSha512"
        case combinedSHA512 = "combinedSha512"
        case attachments
    }
}

struct AuditLogEntry: Codable, Equatable, Identifiable {
    let type: AuditLogEntryType
    let secretId: String
    let createdAt: Date
    let reason: String?

    var id: String {
        "\(type.rawValue)-\(secretId)-\(createdAt.timeIntervalSince1970)"
    }

    enum CodingKeys: String, CodingKey {
        case type
        case secretId
        case createdAt
        case reason
    }

    init(type: AuditLogEntryType, secretId: String, createdAt: Date, reason: String?) {
        self.type = type
        self.secretId = secretId
        self.createdAt = createdAt
        self.reason = reason
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(AuditLogEntryType.self, forKey: .type)
        secretId = try container.decode(String.self, forKey: .secretId)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)

        if let isoString = try? container.decode(String.self, forKey: .createdAt),
           let parsedDate = FlexibleDateParser.parseISO8601(isoString) {
            createdAt = parsedDate
            return
        }

        if let payload = try? container.decode(ServerDatePayload.self, forKey: .createdAt),
           let parsedDate = FlexibleDateParser.parseServerDate(payload) {
            createdAt = parsedDate
            return
        }

        throw DecodingError.dataCorruptedError(
            forKey: .createdAt,
            in: container,
            debugDescription: "Unsupported history date format."
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        try container.encode(secretId, forKey: .secretId)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(reason, forKey: .reason)
    }
}

enum AuditLogEntryType: String, Codable, Equatable {
    case create
    case reveal
    case delete
    case download

    var displayName: String {
        switch self {
        case .create: "Create"
        case .reveal: "Reveal"
        case .delete: "Delete"
        case .download: "Download"
        }
    }
}

struct APIProblemResponse: Codable {
    let message: String?
    let title: String?
    let detail: String?

    var displayMessage: String {
        message ?? detail ?? title ?? "Unbekannter API-Fehler"
    }
}

private struct PersistedSecretResponse: Codable {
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

    init(secretResponse: SecretResponse) {
        id = secretResponse.id
        shareToken = secretResponse.shareToken
        deleteToken = secretResponse.deleteToken
        shareURL = secretResponse.shareURL
        deleteURL = secretResponse.deleteURL
        expiresAt = secretResponse.expiresAt
        contentSHA512 = secretResponse.contentSHA512
        combinedSHA512 = secretResponse.combinedSHA512
        attachmentCount = secretResponse.attachmentCount
        attachments = secretResponse.attachments
    }

    var secretResponse: SecretResponse {
        SecretResponse(
            id: id,
            shareToken: shareToken,
            deleteToken: deleteToken,
            shareURL: shareURL,
            deleteURL: deleteURL,
            expiresAt: expiresAt,
            contentSHA512: contentSHA512,
            combinedSHA512: combinedSHA512,
            attachmentCount: attachmentCount,
            attachments: attachments
        )
    }
}

private struct ServerDatePayload: Codable {
    let date: String
    let timezoneType: Int?
    let timezone: String?

    enum CodingKeys: String, CodingKey {
        case date
        case timezoneType = "timezone_type"
        case timezone
    }
}

private enum FlexibleDateParser {
    private static let iso8601WithFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parseISO8601(_ string: String) -> Date? {
        iso8601WithFractionalSeconds.date(from: string) ?? iso8601.date(from: string)
    }

    static func parseServerDate(_ payload: ServerDatePayload) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSS"

        if let timezoneIdentifier = payload.timezone,
           let timeZone = TimeZone(identifier: timezoneIdentifier) {
            formatter.timeZone = timeZone
        }

        return formatter.date(from: payload.date)
    }
}
