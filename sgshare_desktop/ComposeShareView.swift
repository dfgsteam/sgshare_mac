import SwiftUI
import UniformTypeIdentifiers

struct ComposeShareView: View {
    @Environment(ShareAppModel.self) private var model
    @State private var isImportingFiles = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                GroupBox {
                    VStack(alignment: .leading, spacing: 16) {
                        TextField("Titel für den Verlauf", text: titleBinding)
                        editor
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                } label: {
                    Label("Inhalt", systemImage: "text.alignleft")
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            Picker("Ablauf", selection: ttlBinding) {
                                ForEach(TTLPreset.allCases) { preset in
                                    Text(preset.label).tag(preset)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: 180, alignment: .leading)

                            SecureField("Passwort optional", text: passwordBinding)
                        }

                        Toggle("Nach erstem Abruf löschen", isOn: oneTimeBinding)
                    }
                    .padding(.top, 4)
                } label: {
                    Label("Optionen", systemImage: "slider.horizontal.3")
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(fileSummary)
                                .foregroundStyle(model.draft.selectedFiles.isEmpty ? .secondary : .primary)

                            Spacer()

                            Button("Dateien auswählen") {
                                isImportingFiles = true
                            }
                            .buttonStyle(.bordered)
                        }

                        if !model.draft.selectedFiles.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(model.draft.selectedFiles, id: \.self) { url in
                                    HStack(spacing: 10) {
                                        Label(url.lastPathComponent, systemImage: "doc")
                                            .lineLimit(1)
                                        Spacer()
                                        Button("Entfernen") {
                                            model.removeDraftFile(url)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Label("Anhänge", systemImage: "paperclip")
                }

                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        summaryRow("Profil", value: model.profileName.isEmpty ? "Nicht gesetzt" : model.profileName)
                        summaryRow("Titel", value: model.draft.normalizedTitle)
                        summaryRow("Ablauf", value: model.draft.ttlPreset.label)
                        summaryRow("Inhalt", value: model.draft.trimmedContent.isEmpty ? "Kein Text" : "\(model.draft.trimmedContent.count) Zeichen")
                        summaryRow("Dateien", value: "\(model.draft.selectedFiles.count)")
                    }
                    .padding(.top, 4)
                } label: {
                    Label("Zusammenfassung", systemImage: "checklist")
                }

                footer
            }
            .padding(24)
        }
        .fileImporter(
            isPresented: $isImportingFiles,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                model.addDraftFiles(urls)
            case .failure(let error):
                model.presentedError = error.localizedDescription
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Neues Secret erstellen")
                .font(.largeTitle.bold())

            Text("Text, Dateien oder beides in einem Schritt hochladen. Der Upload nutzt die konfigurierte API und zeigt danach direkt den erzeugten Share-Link.")
                .foregroundStyle(.secondary)
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nachricht")
                .font(.headline)

            TextEditor(text: contentBinding)
                .font(.body)
                .frame(minHeight: 180)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text(model.draft.trimmedContent.isEmpty ? "Optional. Du kannst auch nur Dateien teilen." : "\(model.draft.trimmedContent.count) Zeichen")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()

            HStack {
                if model.isUploading {
                    ProgressView("Secret wird erstellt …")
                        .controlSize(.small)
                } else {
                    Text(uploadHint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Zurücksetzen") {
                    model.clearDraft()
                }
                .buttonStyle(.bordered)
                .disabled(model.isUploading || !model.draft.hasPayload)

                Button("Secret erstellen") {
                    Task {
                        await model.uploadDraft()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canUploadDraft)
            }

            if !model.lastUploadSummary.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Erstellt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(model.lastUploadSummary)
                        .font(.footnote)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var uploadHint: String {
        if model.apiKey.isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        if model.profileName.isEmpty {
            return "Optional: Profil in den Einstellungen ergänzen."
        }
        if !model.draft.hasPayload {
            return "Füge Text oder mindestens eine Datei hinzu."
        }
        return "Nach dem Upload erscheint der Share-Link hier."
    }

    private var fileSummary: String {
        switch model.draft.selectedFiles.count {
        case 0: return "Keine Dateien ausgewählt"
        case 1: return "1 Datei ausgewählt"
        default: return "\(model.draft.selectedFiles.count) Dateien ausgewählt"
        }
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

    private var titleBinding: Binding<String> {
        Binding(
            get: { model.draft.title },
            set: { model.draft.title = $0 }
        )
    }

    private var passwordBinding: Binding<String> {
        Binding(
            get: { model.draft.password },
            set: { model.draft.password = $0 }
        )
    }

    private var ttlBinding: Binding<TTLPreset> {
        Binding(
            get: { model.draft.ttlPreset },
            set: { model.draft.ttlPreset = $0 }
        )
    }

    private var oneTimeBinding: Binding<Bool> {
        Binding(
            get: { model.draft.oneTime },
            set: { model.draft.oneTime = $0 }
        )
    }

    private var contentBinding: Binding<String> {
        Binding(
            get: { model.draft.content },
            set: { model.draft.content = $0 }
        )
    }
}

#Preview {
    ComposeShareView()
        .environment(ShareAppModel())
}
