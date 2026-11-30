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
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RAIW")
                    .font(.title2.weight(.semibold))
                Text(model.engine.subject ?? "Marques d'IA")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(model.engineSummary)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
            Button("Mettre à jour") {
                Task { await model.updateFromGitHub() }
            }
            .disabled(model.isBusy)
            Button("Service web") {
                model.openWebService()
            }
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
            Text("Déposez des images, un dossier ou un zip")
                .foregroundStyle(.secondary)
        }
        .allowsHitTesting(false)
    }

    private var inspector: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            Picker("Traitement", selection: $model.mode) {
                ForEach(ProcessMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.isBusy)
            Text(model.mode.subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Pour les images que vous avez générées. Nettoyer retire les marques visibles connues et les métadonnées d'IA, puis relit le fichier. Le SynthID dans les pixels demande un GPU NVIDIA et reste en place sur ce Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.mode == .visible || model.mode == .clean {
                Picker("Remplissage", selection: $model.backend) {
                    ForEach(FillBackend.allCases) { backend in
                        Text(backend.title).tag(backend)
                    }
                }
                .disabled(model.isBusy)
                Text(model.backend.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Retirer aussi les métadonnées d'IA", isOn: $model.stripMetadata)
                    .disabled(model.isBusy)
            }
            if model.mode == .metadata {
                Toggle("Conserver l'auteur, le titre et les champs ordinaires", isOn: $model.keepStandardMetadata)
                    .disabled(model.isBusy)
            }
            if model.mode != .identify {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dossier de sortie")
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
                Toggle("Écraser les fichiers déjà présents dans ce dossier", isOn: $model.overwrite)
                    .disabled(model.isBusy)
            }

            preview
            LogView(text: model.log, empty: "Le détail de chaque image s'affichera ici.")
                .frame(minHeight: 140)
        }
        .padding(16)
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
        panel.message = "Images, dossiers ou archives zip à traiter"
        guard panel.runModal() == .OK else { return }
        model.add(urls: panel.urls)
    }

    private func chooseOutput() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choisir"
        panel.message = "Dossier où écrire les images traitées"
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
