import Foundation
import UniformTypeIdentifiers

struct ShareAPIClient {
    func testConnection(apiKey: String, apiRootURL: URL) async throws {
        _ = try await loadHistory(apiKey: apiKey, apiRootURL: apiRootURL)
    }

    func uploadSecret(apiKey: String, apiRootURL: URL, draft: ShareDraft) async throws -> SecretResponse {
        var request = URLRequest(url: endpointURL(root: apiRootURL, path: "secrets/create-upload"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "X-API-KEY")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = try createMultipartBody(boundary: boundary, draft: draft)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        let decoder = JSONDecoder.shareDecoder
        return try decoder.decode(SecretResponse.self, from: data)
    }

    func loadHistory(apiKey: String, apiRootURL: URL, secretId: String? = nil) async throws -> [AuditLogEntry] {
        var components = URLComponents(url: endpointURL(root: apiRootURL, path: "history"), resolvingAgainstBaseURL: false)
        if let secretId, !secretId.isEmpty {
            components?.queryItems = [URLQueryItem(name: "secretId", value: secretId)]
        }

        guard let url = components?.url else {
            throw ShareClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(apiKey, forHTTPHeaderField: "X-API-KEY")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        let decoder = JSONDecoder.shareDecoder
        return try decoder.decode([AuditLogEntry].self, from: data)
    }

    func revealSecret(apiKey: String, apiRootURL: URL, draft: SecretDownloadDraft) async throws -> RevealResponse {
        let requestBody = RevealRequest(
            token: draft.trimmedToken,
            password: draft.trimmedPassword.isEmpty ? nil : draft.trimmedPassword
        )

        var request = URLRequest(url: endpointURL(root: apiRootURL, path: "secrets/\(draft.trimmedSecretId)/reveal"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "X-API-KEY")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        let decoder = JSONDecoder.shareDecoder
        return try decoder.decode(RevealResponse.self, from: data)
    }

    func downloadAttachmentZIP(apiKey: String, apiRootURL: URL, draft: SecretDownloadDraft) async throws -> Data {
        let requestBody = RevealRequest(
            token: draft.trimmedToken,
            password: draft.trimmedPassword.isEmpty ? nil : draft.trimmedPassword
        )

        var request = URLRequest(url: endpointURL(root: apiRootURL, path: "secrets/\(draft.trimmedSecretId)/attachments/download-zip"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "X-API-KEY")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return data
    }

    func deleteSecret(apiKey: String, apiRootURL: URL, secretId: String, deleteToken: String) async throws {
        let requestBody = DeleteRequest(deleteToken: deleteToken)

        var request = URLRequest(url: endpointURL(root: apiRootURL, path: "secrets/\(secretId)"))
        request.httpMethod = "DELETE"
        request.setValue(apiKey, forHTTPHeaderField: "X-API-KEY")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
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
            let fileName = fileURL.lastPathComponent
            let contentType = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            appendFile(
                named: "attachments[]",
                fileName: fileName,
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
                ?? extractServerMessage(from: data)
            throw ShareClientError.serverError(httpResponse.statusCode, message ?? "HTTP \(httpResponse.statusCode)")
        }
    }

    private func extractServerMessage(from data: Data) -> String? {
        let body = String(decoding: data, as: UTF8.self)

        if let titleRange = body.range(of: "<title>"),
           let endTitleRange = body.range(of: "</title>") {
            let title = String(body[titleRange.upperBound..<endTitleRange.lowerBound])
            return cleanupServerMessage(title)
        }

        let firstLine = body
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        return firstLine.map(cleanupServerMessage)
    }

    private func cleanupServerMessage(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&quot;", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)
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

enum ShareClientError: LocalizedError {
    case invalidURL
    case invalidResponse
    case validation(String)
    case serverError(Int, String)
    case networkUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Die API-URL ist ungültig."
        case .invalidResponse:
            return "Die Server-Antwort war ungültig."
        case .validation(let message):
            return message
        case .serverError(let statusCode, let message):
            return localizedServerMessage(statusCode: statusCode, fallback: message)
        case .networkUnavailable(let message):
            return message
        }
    }

    private func localizedServerMessage(statusCode: Int, fallback: String) -> String {
        switch statusCode {
        case 400:
            return "Die Anfrage ist ungültig. \(fallback)"
        case 401:
            return "Der API-Key ist ungültig oder fehlt."
        case 404:
            return "Das Secret wurde nicht gefunden oder ist bereits abgelaufen."
        case 422:
            return "Die Eingaben wurden vom Server abgelehnt. Bitte Secret-ID, Token, Passwort oder Upload-Daten prüfen."
        case 429:
            return "Zu viele Anfragen in kurzer Zeit. Bitte warte einen Moment und versuche es erneut."
        case 500:
            return "Der Server konnte die Anfrage intern nicht verarbeiten. \(fallback)"
        default:
            return fallback
        }
    }
}

private extension JSONDecoder {
    static var shareDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
