import AppKit
import ImageIO
import RAIWCore
import SwiftUI

struct WorkspaceView: View {
    @Environment(AppModel.self) private var model
    @State private var dropTargeted = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                queue
                    .frame(minWidth: 320, idealWidth: 380, maxWidth: 520)
                inspector
                    .frame(minWidth: 460)
            }
            Divider()
            footer
        }
        .onChange(of: model.mode) { _, _ in model.persistPreferences() }
        .onChange(of: model.backend) { _, _ in model.persistPreferences() }
        .onChange(of: model.stripMetadata) { _, _ in model.persistPreferences() }
        .onChange(of: model.keepStandardMetadata) { _, _ in model.persistPreferences() }
        .onChange(of: model.overwrite) { _, _ in model.persistPreferences() }
        .onChange(of: model.outputDirectory) { _, _ in model.persistPreferences() }
        .onChange(of: model.sparkAddress) { _, _ in model.persistPreferences() }
        .onChange(of: model.sparkToken) { _, _ in model.persistPreferences() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RAIW")
                    .font(.title2.weight(.semibold))
                Text("Vos photos restent ici, sauf si vous les envoyez à l'autre ordinateur.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(model.engineSummary)
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Mettre à jour") {
                Task { await model.updateFromGitHub() }
            }
            .help("Télécharge la dernière version du traitement. Vos photos ne partent pas.")
            .disabled(model.isBusy)
            Button("Page sur ce Mac") {
                model.openWebService()
            }
            .help("Ouvre la même chose dans le navigateur. La page écoute seulement ce Mac.")
            .disabled(!model.engine.ready || model.phase != .ready)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var queue: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.items.count == 1 ? "1 image" : "\(model.items.count) images")
                    .font(.headline)
                Spacer()
                Button("Ajouter") { addFromPanel() }
                    .disabled(model.isBusy)
                Button("Retirer") { model.removeSelected() }
                    .disabled(model.isBusy || model.selection.isEmpty)
            }
            .padding(12)

            List(selection: Binding(
                get: { model.selection },
                set: { model.selection = $0 }
            )) {
                ForEach(model.items) { item in
                    QueueRow(item: item)
                        .tag(item.id)
                        .onTapGesture { model.highlightedID = item.id }
                }
            }
            .listStyle(.inset)
            .overlay {
                if model.items.isEmpty {
                    dropHint
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                accept(providers)
            }
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.blue, lineWidth: 2)
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var dropHint: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo.stack")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text("Déposez vos photos, un dossier ou un zip")
                .foregroundStyle(.secondary)
        }
        .allowsHitTesting(false)
    }

    private var inspector: some View {
        @Bindable var model = model
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
            howItWorks
            Picker("Où travailler", selection: Binding(
                get: { model.mode == .spark ? ProcessMode.spark : ProcessMode.clean },
                set: { choice in
                    if choice == .spark {
                        model.mode = .spark
                    } else if model.mode == .spark {
                        model.mode = .clean
                    }
                }
            )) {
                Text("Ce Mac").tag(ProcessMode.clean)
                Text("L'autre ordinateur").tag(ProcessMode.spark)
            }
            .pickerStyle(.radioGroup)
            .disabled(model.isBusy)

            if model.mode == .spark {
                sparkFields
            } else {
                Picker("Quoi faire", selection: $model.mode) {
                    Text(ProcessMode.clean.title).tag(ProcessMode.clean)
                    Text(ProcessMode.visible.title).tag(ProcessMode.visible)
                    Text(ProcessMode.metadata.title).tag(ProcessMode.metadata)
                    Text(ProcessMode.identify.title).tag(ProcessMode.identify)
                }
                .pickerStyle(.radioGroup)
                .disabled(model.isBusy)
            }
            Text(model.mode.subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.mode == .visible || model.mode == .clean {
                Picker("Reconstruire la zone du logo", selection: $model.backend) {
                    ForEach(FillBackend.allCases) { backend in
                        Text(backend.title).tag(backend)
                    }
                }
                .disabled(model.isBusy)
                Text(model.backend.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.mode == .visible {
                    Toggle("Enlever aussi les informations cachées du fichier", isOn: $model.stripMetadata)
                        .disabled(model.isBusy)
                }
            }
            if model.mode == .metadata {
                Toggle("Garder l'auteur et le titre", isOn: $model.keepStandardMetadata)
                    .disabled(model.isBusy)
            }
            if model.mode != .identify {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.mode == .spark ? "Les photos reviennent ici" : "Dossier de sortie")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(model.outputDirectory.path)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button("Choisir…") { chooseOutput() }
                        .disabled(model.isBusy)
                    Button("Ouvrir") { model.reveal(model.outputDirectory) }
                }
                Toggle("Remplacer un résultat déjà présent dans ce dossier", isOn: $model.overwrite)
                    .disabled(model.isBusy)
            }

            preview
            LogView(text: model.log, empty: "Le détail de chaque photo s'affichera ici.")
                .frame(minHeight: 120)
            }
            .padding(16)
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Comment ça marche")
                .font(.headline)
            Text("Vous déposez des copies. Les photos d'origine ne sont pas modifiées.")
            Text("Sur ce Mac, le programme enlève un logo ou un texte qu'il reconnaît, et les informations cachées dans le fichier. Il ne refait pas la photo. Une marque invisible dans l'image peut donc rester.")
            Text("L'autre ordinateur, le RTX Spark, peut refaire la photo pour viser cette marque. Les copies partent seulement vers l'adresse que vous collez, sur votre réseau. Elles ne vont pas sur un site internet. Le résultat revient dans le dossier de sortie. Le premier envoi est long : le Spark télécharge de gros modèles.")
            Text("Dans tous les cas, le programme dit ce qu'il a pu faire. Il ne peut pas prouver que la marque invisible a disparu.")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sparkFields: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            Text("Adresse affichée dans la fenêtre du Spark")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("http://192.168.1.20:8765/?token=…", text: $model.sparkAddress)
                .textFieldStyle(.roundedBorder)
                .disabled(model.isBusy)
            Text("Jeton, s'il n'est pas déjà dans l'adresse")
                .font(.caption)
                .foregroundStyle(.secondary)
            SecureField("Le jeton", text: $model.sparkToken)
                .textFieldStyle(.roundedBorder)
                .disabled(model.isBusy)
            Text("Sur le Spark : installez RAIW, lancez RAIW.bat, et copiez l'adresse que la fenêtre affiche. Laissez cette fenêtre ouverte pendant l'envoi.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let problem = model.sparkProblem, !model.items.isEmpty {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let item = model.highlighted {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(item.source.lastPathComponent)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text(item.state.title)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(color(for: item.state).opacity(0.15), in: Capsule())
                        .foregroundStyle(color(for: item.state))
                }
                HStack(alignment: .top, spacing: 12) {
                    PreviewFrame(title: "Source", url: item.source)
                    if let output = item.output {
                        PreviewFrame(title: "Résultat", url: output)
                    } else if let report = item.report {
                        reportCard(report)
                    }
                }
                .frame(minHeight: 180, maxHeight: 240)
                if !item.detail.isEmpty {
                    Text(item.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .textSelection(.enabled)
                }
            }
        } else {
            Text("Ajoutez des images pour voir le détail ici.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func reportCard(_ report: IdentifySummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(report.verdictText).font(.headline)
            Text("Plateforme : \(report.platformText)")
            Text("Confiance : \(report.confidenceText)")
            if !report.watermarks.isEmpty {
                Text(report.watermarks.joined(separator: "\n"))
            }
            if !report.clashes.isEmpty {
                Text(report.clashes.joined(separator: "\n"))
                    .foregroundStyle(.orange)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .textSelection(.enabled)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button(model.mode.actionTitle) { model.startBatch() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canStart)
            if model.isBusy {
                Button("Arrêter") { model.cancel() }
                ProgressView(value: Double(model.processedCount), total: Double(max(model.items.count, 1)))
                    .frame(width: 140)
                Text(model.busyTitle)
                    .foregroundStyle(.secondary)
            }
            if model.hasResults {
                Button("Zip des résultats") { model.exportResults() }
                    .disabled(model.isBusy)
            }
            Spacer()
            Text(model.statusLine)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func color(for state: ItemState) -> Color {
        switch state {
        case .queued, .cancelled: .secondary
        case .running: .blue
        case .cleaned, .identified: .green
        case .noMark, .residual: .orange
        case .failed: .red
        }
    }

    private func addFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Ajouter"
        panel.message = "Photos, dossiers ou zip à traiter"
        guard panel.runModal() == .OK else { return }
        model.add(urls: panel.urls)
    }

    private func chooseOutput() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choisir"
        panel.message = "Dossier où écrire les photos traitées"
        panel.directoryURL = model.outputDirectory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.outputDirectory = url
    }

    private func accept(_ providers: [NSItemProvider]) -> Bool {
        let supported = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !supported.isEmpty else { return false }
        for provider in supported {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    model.add(urls: [url])
                }
            }
        }
        return true
    }
}

private struct QueueRow: View {
    var item: QueueItem

    var body: some View {
        HStack(spacing: 10) {
            Thumb(url: item.output ?? item.source)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.source.lastPathComponent)
                    .lineLimit(1)
                Text(item.state == .queued ? item.source.deletingLastPathComponent().path : item.state.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct PreviewFrame: View {
    var title: String
    var url: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Thumb(url: url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private struct Thumb: View {
    var url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: url) {
            let loaded = Thumbnails.image(at: url, maxPixel: 480)
            image = loaded
        }
    }
}

private enum Thumbnails {
    static func image(at url: URL, maxPixel: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
