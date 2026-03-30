import SwiftUI

struct SecretDownloadView: View {
    @Environment(ShareAppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                overviewStrip

                SectionCard("Zugangsdaten", systemImage: "key") {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            TextField("Share-Link optional", text: shareLinkBinding)
                                .textFieldStyle(.roundedBorder)
                            Button("Aufteilen") {
                                model.consumeDownloadLink()
                            }
                            .buttonStyle(.bordered)
                            .disabled(model.downloadDraft.trimmedShareLink.isEmpty)
                            .help(splitLinkButtonHelpText)
                        }

                        LabeledContent("Secret-ID") {
                            TextField("Erforderlich", text: secretIDBinding)
                                .textFieldStyle(.roundedBorder)
                        }
                        LabeledContent("Share-Token") {
                            TextField("Erforderlich", text: tokenBinding)
                                .textFieldStyle(.roundedBorder)
                        }
                        LabeledContent("Passwort") {
                            SecureField("Optional", text: passwordBinding)
                                .textFieldStyle(.roundedBorder)
                        }

                        validationRow(
                            downloadDraftValidationMessage,
                            isValid: model.downloadDraft.isReady
                        )
                    }
                }

                SectionCard("Prüfung", systemImage: "checklist") {
                    VStack(alignment: .leading, spacing: 8) {
                        summaryRow("Link", value: model.downloadDraft.trimmedShareLink.isEmpty ? "Nicht gesetzt" : "Vorhanden")
                        summaryRow("Secret-ID", value: model.downloadDraft.trimmedSecretId.isEmpty ? "Nicht gesetzt" : model.downloadDraft.trimmedSecretId)
                        summaryRow("Token", value: model.downloadDraft.trimmedToken.isEmpty ? "Nicht gesetzt" : "Vorhanden")
                        summaryRow("Passwort", value: model.downloadDraft.trimmedPassword.isEmpty ? "Kein Passwort" : "Vorhanden")
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Divider()

                    HStack {
                        if model.isDownloadingSecret {
                            ProgressView("Secret wird geladen …")
                                .controlSize(.small)
                        } else {
                            SubtleNote(text: downloadHint)
                        }

                        Spacer()

                        Button("Leeren") {
                            model.clearDownloadDraft()
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.isDownloadingSecret && !model.downloadDraft.isReady)
                        .help(clearDraftButtonHelpText)

                        Button("Abrufen") {
                            Task {
                                await model.downloadSecretBundle()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canDownloadSecret)
                        .help(downloadButtonHelpText)
                    }

                    if !model.lastDownloadSummary.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Gespeichert in")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(model.lastDownloadSummary)
                                .font(.footnote)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .task {
            await model.load()
        }
    }

    private var header: some View {
        PageHeader(
            title: "Secret abrufen",
            subtitle: "Lädt den Secret-Text als `.txt` und vorhandene Anhänge als `.zip` in einen Zielordner."
        )
    }

    private var overviewStrip: some View {
        MetricStrip {
            downloadMetric("Link", value: model.downloadDraft.trimmedShareLink.isEmpty ? "Nein" : "Ja")
            downloadMetric("Secret-ID", value: model.downloadDraft.trimmedSecretId.isEmpty ? "Offen" : "Bereit")
            downloadMetric("Token", value: model.downloadDraft.trimmedToken.isEmpty ? "Offen" : "Bereit")
            downloadMetric("Passwort", value: model.downloadDraft.trimmedPassword.isEmpty ? "Nein" : "Ja")
        }
    }

    private var downloadHint: String {
        if model.apiKey.isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        if !model.downloadDraft.isReady {
            return "Secret-ID und Share-Token eingeben, um den Abruf zu starten."
        }
        return "Beim Abruf wählst du im nächsten Schritt den Zielordner."
    }

    private var splitLinkButtonHelpText: String {
        if model.downloadDraft.trimmedShareLink.isEmpty {
            return "Füge zuerst einen Share-Link ein."
        }
        return "Liest Secret-ID und Token aus dem Link."
    }

    private var clearDraftButtonHelpText: String {
        if model.isDownloadingSecret && !model.downloadDraft.isReady {
            return "Während laufendem Abruf nur möglich, wenn Secret-ID und Token vorhanden sind."
        }
        return "Eingaben leeren"
    }

    private var downloadButtonHelpText: String {
        if model.isDownloadingSecret {
            return "Abruf läuft bereits."
        }
        if model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        if !model.downloadDraft.isReady {
            return "Secret-ID und Share-Token sind erforderlich."
        }
        return "Secret abrufen"
    }

    private var downloadDraftValidationMessage: String {
        let missingSecretId = model.downloadDraft.trimmedSecretId.isEmpty
        let missingToken = model.downloadDraft.trimmedToken.isEmpty

        if !missingSecretId && !missingToken {
            return "Pflichtfelder vollständig."
        }
        if missingSecretId && missingToken {
            return "Secret-ID und Share-Token fehlen."
        }
        if missingSecretId {
            return "Secret-ID fehlt."
        }
        return "Share-Token fehlt."
    }

    private func validationRow(_ text: String, isValid: Bool) -> some View {
        Label(text, systemImage: isValid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(isValid ? .green : .red)
    }

    private func summaryRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .lineLimit(1)
        }
    }

    private func downloadMetric(_ title: String, value: String) -> some View {
        MetricItem(title: title, value: value)
    }

    private var secretIDBinding: Binding<String> {
        Binding(
            get: { model.downloadDraft.secretId },
            set: { model.downloadDraft.secretId = $0 }
        )
    }

    private var shareLinkBinding: Binding<String> {
        Binding(
            get: { model.downloadDraft.shareLink },
            set: { model.downloadDraft.shareLink = $0 }
        )
    }

    private var tokenBinding: Binding<String> {
        Binding(
            get: { model.downloadDraft.token },
            set: { model.downloadDraft.token = $0 }
        )
    }

    private var passwordBinding: Binding<String> {
        Binding(
            get: { model.downloadDraft.password },
            set: { model.downloadDraft.password = $0 }
        )
    }
}

#Preview {
    SecretDownloadView()
        .environment(ShareAppModel())
}
