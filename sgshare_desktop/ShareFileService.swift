import AppKit
import Foundation

struct ShareDownloadResult {
    let targetDirectory: URL
}

struct ShareFileService {
    func chooseTargetDirectory() throws -> URL {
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

    func writeDownloadBundle(
        revealed: RevealResponse,
        secretId: String,
        zipData: Data?
    ) throws -> ShareDownloadResult {
        let targetDirectory = try chooseTargetDirectory()
        let baseName = "secret-\(secretId)"

        if !revealed.content.isEmpty {
            let textURL = targetDirectory.appending(path: "\(baseName).txt")
            try revealed.content.write(to: textURL, atomically: true, encoding: .utf8)
        }

        if let zipData, !revealed.attachments.isEmpty {
            let zipURL = targetDirectory.appending(path: "\(baseName).zip")
            try zipData.write(to: zipURL, options: .atomic)
        }

        return ShareDownloadResult(targetDirectory: targetDirectory)
    }
}
