import SwiftUI

struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 16) {
                Text("RAIW")
                    .font(.largeTitle.weight(.semibold))
                Text("Traitement par lots des marques d'IA sur les images que vous avez générées.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    Label("Copie locale de wiltodelta/remove-ai-watermarks", systemImage: "arrow.down.circle")
                    Label("Python 3.12, installé à côté de l'application", systemImage: "shippingbox")
                    Label("Marques visibles, HEIC, LaMa et MI-GAN", systemImage: "photo")
                    Label("Mise à jour depuis GitHub, quand vous le demandez", systemImage: "arrow.triangle.2.circlepath")
                }
                .labelStyle(.titleAndIcon)
                Text("Nettoyer retire les marques visibles connues et les métadonnées d'IA. Le SynthID dans les pixels demande un GPU NVIDIA : ce Mac le laisse en place. Le moteur ne vise pas les filigranes d'agences photo ni les contenus qui ne vous appartiennent pas.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await model.install() }
                } label: {
                    Text(model.isBusy ? "Installation…" : "Installer le moteur")
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isBusy)
                if model.isBusy {
                    ProgressView(model.busyTitle)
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
