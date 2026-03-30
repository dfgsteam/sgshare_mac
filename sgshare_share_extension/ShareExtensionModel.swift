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
            let itemText = loadText(from: item)
            if let itemText, !itemText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                textParts.append(itemText)
            }

            for provider in item.attachments ?? [] {
                if let url = try await loadFileURL(from: provider) {
                    fileURLs.append(url)
                    continue
                }

                guard itemText == nil else { continue }

                if let text = try await loadText(from: provider), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    textParts.append(text)
                }
            }
        }

        let uniqueTextParts = Array(NSOrderedSet(array: textParts.compactMap(normalizeTextPart(_:)))) as? [String] ?? textParts
        let uniqueFiles = Array(NSOrderedSet(array: fileURLs)) as? [URL] ?? fileURLs
        return ExtractedShareContent(text: uniqueTextParts.joined(separator: "\n\n"), fileURLs: uniqueFiles)
    }

    private func loadText(from item: NSExtensionItem) -> String? {
        if let attributedContentText = item.attributedContentText?.string,
           let normalized = normalizeTextPart(attributedContentText) {
            return normalized
        }

        if let attributedContentText = item.userInfo?[NSExtensionItemAttributedContentTextKey] as? NSAttributedString,
           let normalized = normalizeTextPart(attributedContentText.string) {
            return normalized
        }

        return nil
    }

    private func loadText(from provider: NSItemProvider) async throws -> String? {
        let supportedTextTypes: [UTType] = [.url, .plainText, .utf8PlainText, .text]

        for type in supportedTextTypes where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            let loadedText = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String?, Error>) in
                provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { item, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }

                    continuation.resume(returning: self.coerceText(from: item))
                }
            }

            if let normalized = normalizeTextPart(loadedText) {
                return normalized
            }
        }

        return nil
    }

    private func loadFileURL(from provider: NSItemProvider) async throws -> URL? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
           let sourceFileURL = try await loadSourceFileURL(from: provider) {
            return try copyProviderFileToTemporaryLocation(from: sourceFileURL, suggestedName: provider.suggestedName)
        }

        let supportedFileTypes: [UTType] = [.item, .content, .data, .fileURL]

        for type in supportedFileTypes where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            if let representedFileURL = try await loadRepresentedFile(from: provider, type: type) {
                return representedFileURL
            }
        }

        return nil
    }

    private func loadSourceFileURL(from provider: NSItemProvider) async throws -> URL? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL?, Error>) in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                if let sourceURL = self.coerceURL(from: item) {
                    continuation.resume(returning: sourceURL)
                    return
                }

                continuation.resume(returning: nil)
            }
        }
    }

    private func loadRepresentedFile(from provider: NSItemProvider, type: UTType) async throws -> URL? {
        if type != .fileURL {
            if let fileURL = try await withCheckedThrowingContinuation({ (continuation: CheckedContinuation<URL?, Error>) in
                provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }

                    guard let url else {
                        continuation.resume(returning: nil)
                        return
                    }

                    do {
                        continuation.resume(returning: try self.copyProviderFileToTemporaryLocation(from: url, suggestedName: provider.suggestedName))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }) {
                return fileURL
            }
        }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL?, Error>) in
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { item, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                if let sourceURL = self.coerceURL(from: item) {
                    do {
                        continuation.resume(returning: try self.copyProviderFileToTemporaryLocation(from: sourceURL, suggestedName: provider.suggestedName))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                    return
                }

                continuation.resume(returning: nil)
            }
        }
    }

    private func copyProviderFileToTemporaryLocation(from sourceURL: URL, suggestedName: String?) throws -> URL {
        let fileManager = FileManager.default
        let temporaryDirectory = try SharedConfig.pendingComposeDraftDirectory(fileManager: fileManager)
            .appendingPathComponent("ImportedFiles", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)

        let preferredName = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseFileName = preferredName?.isEmpty == false ? preferredName! : sourceURL.lastPathComponent
        let destinationURL = temporaryDirectory.appendingPathComponent(
            baseFileName.isEmpty ? UUID().uuidString : baseFileName,
            isDirectory: false
        )

        if fileManager.fileExists(atPath: destinationURL.path()) {
            try fileManager.removeItem(at: destinationURL)
        }

        let requiresScopedAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if requiresScopedAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
        } catch {
            // Fallback for file reference URLs like file:///.file/id=... where copyItem may fail.
            let data = try Data(contentsOf: sourceURL)
            try data.write(to: destinationURL, options: .atomic)
        }
        return destinationURL
    }

    private func coerceURL(from item: NSSecureCoding?) -> URL? {
        if let url = item as? URL {
            return url.isFileURL ? url : nil
        }

        if let data = item as? Data {
            if let url = NSURL(absoluteURLWithDataRepresentation: data, relativeTo: nil) as URL? {
                return url.isFileURL ? url : nil
            }
            if let rawString = String(data: data, encoding: .utf8) {
                let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
                if let url = URL(string: trimmed), url.isFileURL {
                    return url
                }
            }
        }

        if let rawString = item as? String {
            let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed), url.isFileURL {
                return url
            }
        }

        return nil
    }

    private func coerceText(from item: NSSecureCoding?) -> String? {
        if let text = item as? String {
            return text
        }

        if let attributedString = item as? NSAttributedString {
            return attributedString.string
        }

        if let url = item as? URL {
            return url.absoluteString
        }

        if let data = item as? Data {
            return String(data: data, encoding: .utf8)
        }

        return nil
    }

    private func normalizeTextPart(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
