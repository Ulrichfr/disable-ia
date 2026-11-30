import SwiftUI

struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 16) {
                Text("RAIW")
                    .font(.largeTitle.weight(.semibold))
                Text("Pour les photos que vous avez générées vous-même.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    Label("L'installation télécharge le traitement sur ce Mac.", systemImage: "arrow.down.circle")
                    Label("Ensuite, ce Mac enlève un logo reconnu et les informations cachées du fichier.", systemImage: "photo")
                    Label("Il ne refait pas la photo. Pour ça, l'autre ordinateur, le RTX Spark, le fera.", systemImage: "desktopcomputer")
                    Label("Rien ne part tout seul. Vous choisissez l'envoi, vers une adresse de votre réseau.", systemImage: "lock")
                }
                .labelStyle(.titleAndIcon)
                Text("Ce programme ne vise pas les filigranes d'agences photo, ni les photos qui ne vous appartiennent pas. Même après un passage, il ne peut pas prouver qu'une marque invisible a disparu de l'image.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await model.install() }
                } label: {
                    Text(model.isBusy ? "Installation…" : "Installer le traitement")
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isBusy)
                if model.isBusy {
                    ProgressView(model.busyTitle.isEmpty ? "Installation…" : model.busyTitle)
                        .controlSize(.small)
                }
                if !model.statusLine.isEmpty && !model.isBusy {
                    Text(model.statusLine)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
                Spacer()
            }
            .frame(width: 380, alignment: .leading)

            LogView(text: model.log, empty: "Le journal d'installation s'affichera ici.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(28)
    }
}

struct LogView: View {
    var text: String
    var empty: String

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(text.isEmpty ? empty : text)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(12)
                    .id("log-end")
            }
            .background(.background.secondary)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.separator, lineWidth: 1)
            }
            .onChange(of: text) { _, _ in
                proxy.scrollTo("log-end", anchor: .bottom)
            }
        }
    }
}
