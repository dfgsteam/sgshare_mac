import Foundation
import Observation
import AppKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class ShareExtensionModel {
    var draft = ShareDraft()
    var isLoading = false
    var isUploading = false
    var statusMessage = ""
    var errorMessage: String?

    private let client = ShareAPIClient()
    private let outboxStore = ShareExtensionOutboxStore()
    private let composeOutboxStore = ShareExtensionComposeOutboxStore()
    private var extensionContext: NSExtensionContext?
    private var hasLoaded = false

    func attach(extensionContext: NSExtensionContext?) {
        self.extensionContext = extensionContext
    }

    func loadInputItems() async {
        guard !hasLoaded else { return }
        hasLoaded = true

        isLoading = true
        defer { isLoading = false }

        do {
            let extracted = try await ShareExtensionExtractor().extract(from: extensionContext?.inputItems ?? [])
            draft.content = extracted.text
            draft.selectedFiles = extracted.fileURLs
            statusMessage = summary(for: extracted)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancel() {
        extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
    }

    func upload() async {
        do {
            let apiKey = (SharedConfig.appGroupDefaults()?.string(forKey: SharedConfig.apiKeyKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !apiKey.isEmpty else {
                throw ShareClientError.validation("Kein API-Key verfügbar. Bitte zuerst die Haupt-App öffnen und den API-Key in den Einstellungen speichern.")
            }

            let apiRootURLString = SharedConfig.appGroupDefaults()?.string(forKey: SharedConfig.apiRootURLKey) ?? "https://share.sgalinski.de/api"
            guard let apiRootURL = SharedConfig.normalizedAPIRootURL(from: apiRootURLString) else {
                throw ShareClientError.validation("Die konfigurierte API-URL ist ungültig.")
            }

            guard draft.hasPayload else {
                throw ShareClientError.validation("Es wurden keine unterstützten Inhalte zum Teilen gefunden.")
            }

            isUploading = true
            defer { isUploading = false }

            let response = try await client.uploadSecret(apiKey: apiKey, apiRootURL: apiRootURL, draft: draft)
            try? outboxStore.append(
                ExtensionShareSubmission(
                    title: draft.normalizedTitle,
                    content: draft.trimmedContent,
                    ttl: draft.ttl,
                    oneTime: draft.oneTime,
                    password: draft.password.isEmpty ? nil : draft.password,
                    fileNames: draft.selectedFiles.map(\.lastPathComponent),
                    createdAt: Date(),
                    response: response
                )
            )
            statusMessage = "Secret erstellt: \(response.shareURL.absoluteString)"
            extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openInMainApp() async {
        do {
            guard draft.hasPayload else {
                throw ShareClientError.validation("Es wurden keine unterstützten Inhalte zum Teilen gefunden.")
            }

            try composeOutboxStore.save(draft)
            try await launchMainApp()
            extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func summary(for extracted: ExtractedShareContent) -> String {
        let textPart = extracted.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : "Text"
        let fileCount = extracted.fileURLs.count
        let filePart: String?
        switch fileCount {
        case 0:
            filePart = nil
        case 1:
            filePart = "1 Datei"
        default:
            filePart = "\(fileCount) Dateien"
        }

        let parts = [textPart, filePart].compactMap { $0 }
        if parts.isEmpty {
            return "Keine unterstützten Inhalte erkannt"
        }
        return parts.joined(separator: " • ")
    }

    private func launchMainApp() async throws {
        guard let appURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: SharedConfig.mainAppBundleIdentifier
        ) else {
            throw ShareClientError.validation("Die Haupt-App konnte nicht gefunden werden.")
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}

private struct ExtractedShareContent {
    var text: String
    var fileURLs: [URL]
}

private struct ShareExtensionExtractor {
    func extract(from items: [Any]) async throws -> ExtractedShareContent {
        let extensionItems = items.compactMap { $0 as? NSExtensionItem }
        var textParts: [String] = []
        var fileURLs: [URL] = []

        for item in extensionItems {
            for provider in item.attachments ?? [] {
                if let url = try await loadFileURL(from: provider) {
                    fileURLs.append(url)
                    continue
                }

                if let text = try await loadText(from: provider), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    textParts.append(text)
                }
            }
        }

        let uniqueFiles = Array(NSOrderedSet(array: fileURLs)) as? [URL] ?? fileURLs
        return ExtractedShareContent(text: textParts.joined(separator: "\n\n"), fileURLs: uniqueFiles)
    }

    private func loadText(from provider: NSItemProvider) async throws -> String? {
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            return try await withCheckedThrowingContinuation { continuation in
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    if let text = item as? String {
                        continuation.resume(returning: text)
                        return
                    }
                    if let data = item as? Data, let text = String(data: data, encoding: .utf8) {
                        continuation.resume(returning: text)
                        return
                    }
                    continuation.resume(returning: nil)
                }
            }
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            return try await withCheckedThrowingContinuation { continuation in
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    if let url = item as? URL {
                        continuation.resume(returning: url.absoluteString)
                        return
                    }
                    if let string = item as? String {
                        continuation.resume(returning: string)
                        return
                    }
                    continuation.resume(returning: nil)
                }
            }
        }

        return nil
    }

    private func loadFileURL(from provider: NSItemProvider) async throws -> URL? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else {
            return nil
        }

        return try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                if let url = item as? URL {
                    continuation.resume(returning: url)
                    return
                }

                if let data = item as? Data,
                   let url = NSURL(absoluteURLWithDataRepresentation: data, relativeTo: nil) as URL? {
                    continuation.resume(returning: url)
                    return
                }

                continuation.resume(returning: nil)
            }
        }
    }
}
