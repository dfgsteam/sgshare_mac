import SwiftUI

struct ShareExtensionView: View {
    @Bindable var model: ShareExtensionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Mit sgShare teilen")
                .font(.title2.weight(.semibold))

            Form {
                Section("Inhalt") {
                    TextField("Titel", text: $model.draft.title)

                    TextEditor(text: $model.draft.content)
                        .frame(minHeight: 120)
                }

                Section("Optionen") {
                    Picker("Ablauf", selection: $model.draft.ttlPreset) {
                        ForEach(TTLPreset.allCases) { preset in
                            Text(preset.label).tag(preset)
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle("Nach dem ersten Abruf löschen", isOn: $model.draft.oneTime)
                    SecureField("Passwort optional", text: $model.draft.password)
                }

                Section("Anhänge") {
                    if model.draft.selectedFiles.isEmpty {
                        Text("Keine Dateien erkannt")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.draft.selectedFiles, id: \.self) { url in
                            Text(url.lastPathComponent)
                        }
                    }
                }

                if !model.statusMessage.isEmpty {
                    Section("Status") {
                        Text(model.statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                if model.isLoading || model.isUploading {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()

                Button("Abbrechen") {
                    model.cancel()
                }

                Button("Hochladen") {
                    Task {
                        await model.upload()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isLoading || model.isUploading || !model.draft.hasPayload)
            }
        }
        .padding(20)
        .frame(width: 540, height: 460)
        .alert("Fehler", isPresented: errorBinding, actions: {
            Button("OK") {
                model.errorMessage = nil
            }
        }, message: {
            Text(model.errorMessage ?? "")
        })
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { newValue in
                if !newValue {
                    model.errorMessage = nil
                }
            }
        )
    }
}
