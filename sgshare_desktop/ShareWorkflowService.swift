import Foundation

struct ShareWorkflowService {
    func validateUploadDraft(_ draft: ShareDraft, apiKey: String, apiRootURL: URL?) throws {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ShareClientError.validation("Bitte zuerst einen API-Key eintragen.")
        }
        guard apiRootURL != nil else {
            throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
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

    func validateDownloadDraft(_ draft: SecretDownloadDraft, apiKey: String, apiRootURL: URL?) throws {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ShareClientError.validation("Bitte zuerst einen API-Key eintragen.")
        }
        guard apiRootURL != nil else {
            throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
        }
        guard !draft.trimmedSecretId.isEmpty, !draft.trimmedToken.isEmpty else {
            throw ShareClientError.validation("Secret-ID und Share-Token sind erforderlich.")
        }
    }

    func validateDelete(record: ShareRecord, apiKey: String, apiRootURL: URL?) throws -> String {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ShareClientError.validation("Bitte zuerst einen API-Key eintragen.")
        }
        guard apiRootURL != nil else {
            throw ShareClientError.validation("Bitte eine gültige API-URL angeben.")
        }
        guard let deleteToken = record.response.deleteToken, !deleteToken.isEmpty else {
            throw ShareClientError.validation("Für dieses Secret ist lokal kein Delete-Token verfügbar.")
        }
        guard !record.status.isDeleted else {
            throw ShareClientError.validation("Dieses Secret ist bereits gelöscht.")
        }
        return deleteToken
    }

    func prepareDownloadDraft(from response: SecretResponse, shareLink: String, password: String?) -> SecretDownloadDraft {
        SecretDownloadDraft(
            shareLink: shareLink,
            secretId: response.id,
            token: response.shareToken,
            password: password ?? ""
        )
    }

    func applyShareLink(to draft: SecretDownloadDraft) throws -> SecretDownloadDraft {
        guard !draft.trimmedShareLink.isEmpty else { return draft }
        guard let parts = parseSecretLink(draft.trimmedShareLink) else {
            throw ShareClientError.validation("Der Share-Link konnte nicht gelesen werden. Erwartet wird ein Link wie `.../s/SECRET.TOKEN`.")
        }

        var updatedDraft = draft
        updatedDraft.secretId = parts.secretId
        updatedDraft.token = parts.token
        return updatedDraft
    }

    func quickShareDraft(from urls: [URL], ttlPreset: TTLPreset) -> ShareDraft? {
        let uniqueURLs = urls.filter { $0.isFileURL }
        guard !uniqueURLs.isEmpty else { return nil }

        return ShareDraft(
            title: "",
            content: "",
            ttlPreset: ttlPreset,
            oneTime: false,
            password: "",
            selectedFiles: uniqueURLs
        )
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
}
