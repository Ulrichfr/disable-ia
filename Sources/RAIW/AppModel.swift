import AppKit
import Foundation
import RAIWCore

enum AppPhase: Equatable {
    case loading
    case needsSetup
    case ready
}

enum ItemState: Equatable {
    case queued
    case running
    case cleaned
    case residual
    case noMark
    case identified
    case failed
    case cancelled

    var title: String {
        switch self {
        case .queued: "En attente"
        case .running: "En cours"
        case .cleaned: "Fait"
        case .residual: "Il reste quelque chose"
        case .noMark: "Pas de logo trouvé"
        case .identified: "Regardé"
        case .failed: "Échec"
        case .cancelled: "Annulé"
        }
    }
}

struct QueueItem: Identifiable, Equatable {
    let id: UUID
    let source: URL
    var state: ItemState
    var detail: String
    var output: URL?
    var report: IdentifySummary?

    init(source: URL) {
        id = UUID()
        self.source = source
        state = .queued
        detail = ""
    }
}

struct EngineStatus: Equatable {
    var version: String?
    var commit: String?
    var subject: String?
    var ready: Bool
}

struct SupportPaths: Equatable {
    var root: URL

    var engine: URL { root.appendingPathComponent("engine", isDirectory: true) }
    var venv: URL { root.appendingPathComponent("venv", isDirectory: true) }
    var cache: URL { root.appendingPathComponent("cache", isDirectory: true) }
    var huggingface: URL { root.appendingPathComponent("huggingface", isDirectory: true) }
    var cli: URL { venv.appendingPathComponent("bin/remove-ai-watermarks") }
    var python: URL { venv.appendingPathComponent("bin/python") }

    static let upstream = "https://github.com/wiltodelta/remove-ai-watermarks.git"
    static let extras = "visible,heif,lama,migan"

    static func current() -> SupportPaths {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return SupportPaths(root: base.appendingPathComponent("RAIW", isDirectory: true))
    }

    var ownsEngine: Bool {
        engine.standardizedFileURL.path.contains("/Application Support/RAIW/engine")
    }
}

@MainActor
@Observable
final class AppModel {
    var phase: AppPhase = .loading
    var items: [QueueItem] = []
    var selection: Set<UUID> = []
    var mode: ProcessMode
    var backend: FillBackend
    var stripMetadata: Bool
    var keepStandardMetadata: Bool
    var overwrite: Bool
    var outputDirectory: URL
    var sparkAddress: String
    var sparkToken: String
    var log = ""
    var statusLine = ""
    var isBusy = false
    var busyTitle = ""
    var processedCount = 0
    var engine = EngineStatus(version: nil, commit: nil, subject: nil, ready: false)
    var highlightedID: UUID?

    let paths = SupportPaths.current()
    let webURL = URL(string: "http://127.0.0.1:8765/")!
    private let job = CancellableProcess()
    private let webSession = WebSession()
    private let sparkSession = SparkSession()
    private var sparkJobID: String?
    private var cancelRequested = false
    private var didBootstrap = false
    private let defaults = UserDefaults.standard

    init() {
        mode = ProcessMode(rawValue: UserDefaults.standard.string(forKey: "raiw.mode") ?? "") ?? .clean
        backend = FillBackend(rawValue: UserDefaults.standard.string(forKey: "raiw.backend") ?? "") ?? .migan
        stripMetadata = UserDefaults.standard.object(forKey: "raiw.stripMetadata") as? Bool ?? true
        keepStandardMetadata = UserDefaults.standard.object(forKey: "raiw.keepStandard") as? Bool ?? true
        overwrite = UserDefaults.standard.object(forKey: "raiw.overwrite") as? Bool ?? false
        sparkAddress = UserDefaults.standard.string(forKey: "raiw.sparkAddress") ?? ""
        sparkToken = UserDefaults.standard.string(forKey: "raiw.sparkToken") ?? ""
        if let stored = UserDefaults.standard.string(forKey: "raiw.outputDirectory") {
            outputDirectory = URL(fileURLWithPath: stored, isDirectory: true)
        } else {
            let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
            outputDirectory = pictures.appendingPathComponent("RAIW", isDirectory: true)
        }
    }

    func persistPreferences() {
        defaults.set(mode.rawValue, forKey: "raiw.mode")
        defaults.set(backend.rawValue, forKey: "raiw.backend")
        defaults.set(stripMetadata, forKey: "raiw.stripMetadata")
        defaults.set(keepStandardMetadata, forKey: "raiw.keepStandard")
        defaults.set(overwrite, forKey: "raiw.overwrite")
        defaults.set(outputDirectory.path, forKey: "raiw.outputDirectory")
        defaults.set(sparkAddress, forKey: "raiw.sparkAddress")
        defaults.set(sparkToken, forKey: "raiw.sparkToken")
    }

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await refreshEngine()
        phase = engine.ready ? .ready : .needsSetup
        if engine.ready {
            statusLine = engineSummary
        } else {
            statusLine = "Le traitement n'est pas encore installé sur ce Mac."
        }
    }

    var engineSummary: String {
        if let version = engine.version { return "Version \(version)" }
        return "Prêt sur ce Mac"
    }

    var sparkProblem: String? {
        guard mode == .spark else { return nil }
        if items.count > SparkLimits.maxFiles {
            return "40 photos au maximum par envoi. Retirez-en, ou faites deux passages."
        }
        if let tooBig = items.first(where: { fileSize($0.source) > SparkLimits.maxBytes }) {
            return "\(tooBig.source.lastPathComponent) dépasse 80 Mo. Retirez-la de la liste."
        }
        if case .failure(let error) = SparkAddress.parse(address: sparkAddress, token: sparkToken) {
            return error.message
        }
        return nil
    }

    var canStart: Bool {
        guard !isBusy, !items.isEmpty, phase == .ready else { return false }
        if mode == .spark { return sparkProblem == nil }
        return engine.ready
    }

    var hasResults: Bool {
        items.contains { $0.output != nil }
    }

    func install() async {
        guard !isBusy else { return }
        isBusy = true
        busyTitle = "Installation du traitement"
        log = ""
        defer {
            isBusy = false
            busyTitle = ""
        }
        do {
            try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
            let uv = try await ensureUV()
            try await ensurePython(uv)
            try await ensureClone()
            try await installPackages(uv)
            await refreshEngine()
            if engine.ready {
                phase = .ready
                statusLine = "Traitement prêt sur ce Mac. \(engineSummary)"
                note("Installation terminée.")
            } else {
                phase = .needsSetup
                statusLine = "L'installation s'est terminée, mais la commande est introuvable."
            }
        } catch {
            phase = .needsSetup
            statusLine = error.localizedDescription
            note(error.localizedDescription)
        }
    }

    func updateFromGitHub() async {
        guard !isBusy else { return }
        guard paths.ownsEngine, FileManager.default.fileExists(atPath: paths.engine.appendingPathComponent(".git").path) else {
            statusLine = "Installez d'abord le traitement sur ce Mac."
            return
        }
        isBusy = true
        busyTitle = "Mise à jour depuis GitHub"
        defer {
            isBusy = false
            busyTitle = ""
        }
        do {
            let uv = try await ensureUV()
            note("Recherche des nouveaux commits…")
            let fetch = await run("/usr/bin/git", ["-C", paths.engine.path, "fetch", "--depth=1", "origin", "main"])
            guard fetch.status == 0 else {
                throw EngineError.command("git fetch a échoué.\n\(tail(fetch.combined))")
            }
            let local = await gitLine(["rev-parse", "HEAD"])
            let remote = await gitLine(["rev-parse", "FETCH_HEAD"])
            guard let local, let remote else {
                throw EngineError.command("Impossible de lire la version Git du moteur.")
            }
            if local == remote {
                await refreshEngine()
                statusLine = "Déjà à jour. \(engineSummary)"
                note("Déjà à jour (\(engine.commit ?? String(local.prefix(8)))).")
                return
            }
            note("Nouveau commit \(remote.prefix(8)). Remplacement de la copie locale…")
            let reset = await run(
                "/usr/bin/git",
                ["-C", paths.engine.path, "reset", "--hard", "FETCH_HEAD"]
            )
            guard reset.status == 0 else {
                throw EngineError.command("git reset a échoué.\n\(tail(reset.combined))")
            }
            _ = await run(
                "/usr/bin/git",
                ["-C", paths.engine.path, "sparse-checkout", "set", "--skip-checks", "src", "pyproject.toml", "README.md", "LICENSE"]
            )
            try await installPackages(uv)
            await refreshEngine()
            statusLine = "Traitement mis à jour. \(engineSummary)"
            note("Mise à jour terminée.")
        } catch {
            statusLine = "La mise à jour a échoué. Le détail est dans le journal."
            note(error.localizedDescription)
        }
    }

    func reinstallPackages() async {
        guard !isBusy else { return }
        isBusy = true
        busyTitle = "Réinstallation des bibliothèques"
        defer {
            isBusy = false
            busyTitle = ""
        }
        do {
            let uv = try await ensureUV()
            try await ensurePython(uv)
            try await installPackages(uv)
            await refreshEngine()
            statusLine = engine.ready ? "Bibliothèques réinstallées. \(engineSummary)" : "La commande est introuvable après réinstallation."
        } catch {
            statusLine = error.localizedDescription
            note(error.localizedDescription)
        }
    }

    func add(urls: [URL]) {
        let existing = Set(items.map { $0.source.standardizedFileURL.path })
        let fresh = ImageFiles.collect(from: urls).filter {
            !existing.contains($0.standardizedFileURL.path)
        }
        if fresh.isEmpty, urls.contains(where: { $0.pathExtension.lowercased() == "zip" }) {
            statusLine = "Aucune image dans l'archive."
        } else if !fresh.isEmpty, urls.contains(where: { $0.pathExtension.lowercased() == "zip" }) {
            statusLine = fresh.count == 1 ? "1 image ajoutée depuis l'archive." : "\(fresh.count) images ajoutées depuis l'archive."
        }
        items.append(contentsOf: fresh.map(QueueItem.init(source:)))
        if selection.isEmpty, let first = items.first?.id {
            selection = [first]
            highlightedID = first
        }
    }

    func exportResults() {
        guard !isBusy else { return }
        let outputs = items.compactMap(\.output).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !outputs.isEmpty else {
            statusLine = "Aucun résultat à archiver."
            return
        }
        let destination = uniqueArchiveURL()
        isBusy = true
        busyTitle = "Archive zip"
        Task {
            let outcome = await ProcessRunner.run(
                executable: "/usr/bin/zip",
                arguments: ["-j", "-q", destination.path] + outputs.map(\.path),
                currentDirectory: outputDirectory
            )
            isBusy = false
            busyTitle = ""
            if outcome.status == 0, FileManager.default.fileExists(atPath: destination.path) {
                statusLine = "Archive : \(destination.lastPathComponent)"
                reveal(destination)
            } else {
                statusLine = "L'archive n'a pas pu être créée."
            }
        }
    }

    private func uniqueArchiveURL() -> URL {
        let stamp = Self.archiveStamp.string(from: Date())
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: outputDirectory.path)) ?? []
        let taken = Set(existing.map { $0.lowercased() })
        var name = "RAIW-\(stamp).zip"
        var number = 2
        while taken.contains(name.lowercased()) {
            name = "RAIW-\(stamp)-\(number).zip"
            number += 1
        }
        return outputDirectory.appendingPathComponent(name)
    }

    private static let archiveStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    func removeSelected() {
        guard !isBusy else { return }
        items.removeAll { selection.contains($0.id) }
        selection = []
        highlightedID = items.first?.id
    }

    func clearQueue() {
        guard !isBusy else { return }
        items = []
        selection = []
        highlightedID = nil
    }

    func startBatch() {
        guard canStart else { return }
        persistPreferences()
        if mode != .identify {
            do {
                try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            } catch {
                statusLine = "Dossier de sortie inaccessible : \(error.localizedDescription)"
                return
            }
        }
        isBusy = true
        busyTitle = mode.actionTitle
        cancelRequested = false
        processedCount = 0
        for index in items.indices {
            items[index].state = .queued
            items[index].detail = ""
            items[index].output = nil
            items[index].report = nil
        }
        Task { await runQueue() }
    }

    func cancel() {
        guard isBusy else { return }
        cancelRequested = true
        job.cancel()
        sparkSession.cancelActive()
        statusLine = "Arrêt demandé…"
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openWebService() {
        guard engine.ready, !webSession.starting else { return }
        webSession.starting = true
        Task {
            defer { webSession.starting = false }
            if await webIsUp() {
                NSWorkspace.shared.open(webURL)
                statusLine = "Page ouverte sur ce Mac : \(webURL.absoluteString)"
                return
            }
            guard FileManager.default.isExecutableFile(atPath: paths.python.path) else {
                statusLine = "Installez d'abord le traitement sur ce Mac."
                return
            }
            guard let script = locateWebScript() else {
                statusLine = "La page est introuvable. Recompilez l'application."
                return
            }
            do {
                try launchWebScript(script)
            } catch {
                statusLine = "La page n'a pas démarré. \(error.localizedDescription)"
                return
            }
            for _ in 0..<25 {
                if await webIsUp() {
                    NSWorkspace.shared.open(webURL)
                    statusLine = "Page ouverte sur ce Mac : \(webURL.absoluteString)"
                    return
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            let logURL = paths.root.appendingPathComponent("web.log")
            let tail = ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "").suffix(280)
            statusLine = "La page n'a pas répondu. \(tail)"
        }
    }

    private func webIsUp() async -> Bool {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8765/api/health")!)
        request.timeoutInterval = 1.2
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return false }
            let payload = try JSONDecoder().decode(WebHealth.self, from: data)
            return payload.ok && payload.service == "raiw"
        } catch {
            return false
        }
    }

    private func locateWebScript() -> URL? {
        if let bundled = Bundle.main.url(forResource: "server", withExtension: "py", subdirectory: "web"),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        let dev = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("raiw-mac/web/server.py")
        return FileManager.default.fileExists(atPath: dev.path) ? dev : nil
    }

    private func launchWebScript(_ script: URL) throws {
        let logURL = paths.root.appendingPathComponent("web.log")
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: logURL)
        try handle.seekToEnd()
        let process = Process()
        process.executableURL = paths.python
        process.arguments = [script.path, "--host", "127.0.0.1", "--port", "8765"]
        process.currentDirectoryURL = script.deletingLastPathComponent()
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PYTHONIOENCODING"] = "utf-8"
        environment["HF_HOME"] = paths.huggingface.path
        environment["HUGGINGFACE_HUB_CACHE"] = paths.huggingface.appendingPathComponent("hub").path
        environment["XDG_CACHE_HOME"] = paths.cache.path
        environment["VIRTUAL_ENV"] = paths.venv.path
        let home = NSHomeDirectory()
        let path = environment["PATH"] ?? "/usr/bin:/bin"
        environment["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:\(path)"
        process.environment = environment
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        webSession.process = process
        webSession.output = handle
    }

    var highlighted: QueueItem? {
        let preferred = selection.count == 1 ? selection.first : highlightedID
        if let preferred, let item = items.first(where: { $0.id == preferred }) {
            return item
        }
        return items.first
    }

    private func runQueue() async {
        defer {
            isBusy = false
            busyTitle = ""
            let done = items.filter { $0.state == .cleaned || $0.state == .identified || $0.state == .noMark }.count
            let failed = items.filter { $0.state == .failed }.count
            if cancelRequested {
                statusLine = "Traitement interrompu. \(done) terminé(s), \(failed) échec(s)."
            } else {
                statusLine = "Terminé. \(done) traité(s), \(failed) échec(s)."
            }
        }

        if mode == .spark {
            await runSpark()
            return
        }

        var reserved = Set<String>()
        let existing = existingOutputNames()
        for index in items.indices {
            if cancelRequested {
                if items[index].state == .queued {
                    items[index].state = .cancelled
                }
                continue
            }
            items[index].state = .running
            highlightedID = items[index].id
            selection = [items[index].id]
            let source = items[index].source
            note("\n\(source.lastPathComponent)")
            let outcome = await runOne(source: source, reserved: &reserved, existing: existing)
            items[index].state = outcome.state
            items[index].detail = outcome.detail
            items[index].output = outcome.output
            items[index].report = outcome.report
            if !outcome.detail.isEmpty {
                note(outcome.detail)
            }
            processedCount += 1
        }
    }

    private struct ItemOutcome {
        var state: ItemState
        var detail: String
        var output: URL?
        var report: IdentifySummary?
    }

    private func runOne(source: URL, reserved: inout Set<String>, existing: Set<String>) async -> ItemOutcome {
        switch mode {
        case .clean:
            return await runClean(source: source, reserved: &reserved, existing: existing)
        case .identify:
            let result = await run(paths.cli.path, ["identify", source.path, "--json"], currentDirectory: paths.engine)
            let text = result.combined
            if cancelRequested { return ItemOutcome(state: .cancelled, detail: "Annulé.", output: nil, report: nil) }
            if result.status == 0, let summary = IdentifyParse.parse(stdout: text) {
                return ItemOutcome(state: .identified, detail: summary.verdictText, output: nil, report: summary)
            }
            return ItemOutcome(state: .failed, detail: tail(text), output: nil, report: nil)
        case .visible:
            let output = allocateOutput(for: source, reserved: &reserved, existing: existing)
            var arguments = ["visible", source.path, "-o", output.path, "--backend", backend.rawValue, "--mark", "auto"]
            arguments.append(stripMetadata ? "--strip-metadata" : "--keep-metadata")
            let result = await run(paths.cli.path, arguments, currentDirectory: paths.engine)
            return classifyVisible(result, output: output)
        case .spark:
            return ItemOutcome(state: .failed, detail: "L'envoi vers l'autre ordinateur se lance à part.", output: nil, report: nil)
        case .metadata:
            let output = allocateOutput(for: source, reserved: &reserved, existing: existing)
            var arguments = ["metadata", source.path, "--remove", "-o", output.path]
            arguments.append(keepStandardMetadata ? "--keep-standard" : "--remove-all")
            let result = await run(paths.cli.path, arguments, currentDirectory: paths.engine)
            if cancelRequested { return ItemOutcome(state: .cancelled, detail: "Annulé.", output: nil, report: nil) }
            if result.status == 0, FileManager.default.fileExists(atPath: output.path) {
                return ItemOutcome(state: .cleaned, detail: "Les informations cachées du fichier ont été enlevées. La photo n'a pas été refaite.", output: output, report: nil)
            }
            return ItemOutcome(state: .failed, detail: tail(result.combined), output: nil, report: nil)
        }
    }

    private func runClean(source: URL, reserved: inout Set<String>, existing: Set<String>) async -> ItemOutcome {
        let output = allocateOutput(for: source, reserved: &reserved, existing: existing)
        let scratch = output.deletingLastPathComponent().appendingPathComponent(".\(output.lastPathComponent).part")
        defer { removeFile(scratch) }
        let visible = await run(
            paths.cli.path,
            ["visible", source.path, "-o", scratch.path, "--backend", backend.rawValue, "--mark", "auto", "--strip-metadata"],
            currentDirectory: paths.engine
        )
        if cancelRequested, visible.status != 0, visible.status != 2 {
            return ItemOutcome(state: .cancelled, detail: "Annulé.", output: nil, report: nil)
        }
        let metadataSource: URL
        if visible.status == 0, FileManager.default.fileExists(atPath: scratch.path) {
            metadataSource = scratch
        } else if visible.status == 2 {
            metadataSource = source
        } else {
            return ItemOutcome(state: .failed, detail: tail(visible.combined), output: nil, report: nil)
        }
        let metadata = await run(
            paths.cli.path,
            ["metadata", metadataSource.path, "--remove", "-o", output.path, "--remove-all"],
            currentDirectory: paths.engine
        )
        if cancelRequested, metadata.status != 0 {
            return ItemOutcome(state: .cancelled, detail: "Annulé.", output: nil, report: nil)
        }
        guard metadata.status == 0, FileManager.default.fileExists(atPath: output.path) else {
            return ItemOutcome(state: .failed, detail: tail(metadata.combined), output: nil, report: nil)
        }
        let check = await run(paths.cli.path, ["identify", output.path, "--json"], currentDirectory: paths.engine)
        let summary = check.status == 0 ? IdentifyParse.parse(stdout: check.combined) : nil
        let outcome = cleanOutcome(summary)
        return ItemOutcome(state: outcome.state, detail: outcome.detail, output: output, report: summary)
    }

    private func cleanOutcome(_ summary: IdentifySummary?) -> (state: ItemState, detail: String) {
        let limit = "La marque invisible dans l'image, s'il y en a une, est encore là. Ce Mac ne refait pas la photo, et il ne peut pas lire cette marque."
        guard let summary else {
            return (.cleaned, "Fichier écrit. La relecture n'a pas pu relire le résultat. \(limit)")
        }
        if summary.isAIGenerated == true || !summary.watermarks.isEmpty {
            let listed = summary.watermarks.isEmpty ? summary.verdictText : summary.watermarks.joined(separator: ", ")
            return (.residual, "Fichier écrit. Il reste quelque chose de lisible : \(listed). \(limit)")
        }
        return (.cleaned, "Le logo reconnu et les informations cachées du fichier ont été enlevés. \(limit)")
    }

    private func removeFile(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func classifyVisible(_ result: ProcessOutcome, output: URL) -> ItemOutcome {
        if cancelRequested {
            return ItemOutcome(state: .cancelled, detail: "Annulé.", output: nil, report: nil)
        }
        if result.status == 0, FileManager.default.fileExists(atPath: output.path) {
            return ItemOutcome(state: .cleaned, detail: "Le logo ou le texte reconnu a été enlevé.", output: output, report: nil)
        }
        if result.status == 2 {
            return ItemOutcome(state: .noMark, detail: plain(tail(result.combined)), output: nil, report: nil)
        }
        return ItemOutcome(state: .failed, detail: tail(result.combined), output: nil, report: nil)
    }

    private func runSpark() async {
        guard case .success(let address) = SparkAddress.parse(address: sparkAddress, token: sparkToken) else {
            note(SparkAddressError.badAddress.message)
            return
        }
        var uploads: [SparkUpload] = []
        var uploadIndexes: [Int] = []
        for index in items.indices {
            if cancelRequested {
                items[index].state = .cancelled
                items[index].detail = "Annulé."
                processedCount += 1
                continue
            }
            items[index].state = .running
            highlightedID = items[index].id
            do {
                let data = try Data(contentsOf: items[index].source)
                uploads.append(SparkUpload(name: items[index].source.lastPathComponent, data: data))
                uploadIndexes.append(index)
            } catch {
                items[index].state = .failed
                items[index].detail = "Cette photo n'a pas pu être lue."
                processedCount += 1
            }
        }
        guard !uploads.isEmpty else { return }
        if cancelRequested {
            markSpark(uploadIndexes, state: .cancelled, detail: "Annulé.")
            return
        }
        busyTitle = uploads.count == 1 ? "Envoi d'une photo" : "Envoi de \(uploads.count) photos"
        note("Envoi vers \(address.display). Les originaux restent sur ce Mac.")
        let submitted: SparkSnapshot
        do {
            let (data, http) = try await sparkSession.send(SparkWire.submitRequest(address: address, files: uploads))
            guard (200..<300).contains(http.statusCode), let parsed = SparkReply.snapshot(data: data) else {
                markSpark(uploadIndexes, state: .failed, detail: SparkReply.message(status: http.statusCode, data: data))
                return
            }
            submitted = parsed
        } catch {
            let detail = cancelRequested
                ? "Annulé."
                : "L'autre ordinateur n'a pas répondu. Vérifiez qu'il est allumé, que sa fenêtre RAIW est ouverte, et que l'adresse est celle qu'elle affiche."
            markSpark(uploadIndexes, state: cancelRequested ? .cancelled : .failed, detail: detail)
            return
        }
        sparkJobID = submitted.id
        var latest = submitted
        while !latest.isFinished && !cancelRequested {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if cancelRequested { break }
            guard let poll = SparkWire.pollRequest(address: address, jobID: latest.id) else { break }
            do {
                let (data, http) = try await sparkSession.send(poll)
                guard (200..<300).contains(http.statusCode),
                      let parsed = SparkReply.snapshot(data: data),
                      parsed.id == latest.id
                else {
                    markSpark(uploadIndexes, state: .failed, detail: SparkReply.message(status: http.statusCode, data: data))
                    sparkJobID = nil
                    return
                }
                latest = parsed
                showSparkProgress(uploadIndexes, snapshot: latest)
                busyTitle = "Sur l'autre ordinateur, \(latest.processed) sur \(max(latest.total, 1))"
            } catch {
                if cancelRequested { break }
                markSpark(uploadIndexes, state: .failed, detail: "La liaison avec l'autre ordinateur s'est coupée.")
                sparkJobID = nil
                return
            }
        }
        if cancelRequested, !latest.isFinished, let cancelRequest = SparkWire.cancelRequest(address: address, jobID: latest.id) {
            if let (data, http) = try? await sparkSession.send(cancelRequest),
               (200..<300).contains(http.statusCode),
               let parsed = SparkReply.snapshot(data: data) {
                latest = parsed
            }
        }
        await collectSparkResults(address: address, localIndexes: uploadIndexes, snapshot: latest)
        sparkJobID = nil
    }

    private func showSparkProgress(_ localIndexes: [Int], snapshot: SparkSnapshot) {
        let expected = SparkNames.batchNames(localIndexes.map { items[$0].source.lastPathComponent })
        for (offset, index) in localIndexes.enumerated() {
            guard items[index].output == nil, let remote = snapshot.items.first(where: { $0.name == expected[offset] }) else { continue }
            if remote.state == "queued" || remote.state == "running" {
                items[index].state = .running
                items[index].detail = "En cours sur l'autre ordinateur."
            }
        }
    }

    private func collectSparkResults(address: SparkAddress, localIndexes: [Int], snapshot: SparkSnapshot) async {
        var reserved = Set<String>()
        let existing = existingOutputNames()
        let expected = SparkNames.batchNames(localIndexes.map { items[$0].source.lastPathComponent })
        for (offset, index) in localIndexes.enumerated() {
            guard let remote = snapshot.items.first(where: { $0.name == expected[offset] }) else {
                items[index].state = .failed
                items[index].detail = "L'autre ordinateur n'a pas renvoyé cette photo."
                processedCount += 1
                continue
            }
            let unfinished = remote.state == "queued" || remote.state == "running" || remote.state == "cancelled"
            if cancelRequested, unfinished || !remote.hasOutput {
                items[index].state = .cancelled
                items[index].detail = "Annulé."
                processedCount += 1
                continue
            }
            if remote.hasOutput, let request = SparkWire.outputRequest(address: address, jobID: snapshot.id, itemID: remote.id) {
                do {
                    let (data, http) = try await sparkSession.send(request)
                    guard (200..<300).contains(http.statusCode), !data.isEmpty else {
                        items[index].state = .failed
                        items[index].detail = "Le résultat n'a pas pu être récupéré."
                        processedCount += 1
                        continue
                    }
                    let output = allocateOutput(for: items[index].source, reserved: &reserved, existing: existing)
                    try data.write(to: output, options: .atomic)
                    items[index].output = output
                    items[index].state = sparkState(remote.state)
                    items[index].detail = sparkDetail(remote)
                } catch {
                    items[index].state = cancelRequested ? .cancelled : .failed
                    items[index].detail = cancelRequested ? "Annulé." : "Le résultat n'a pas pu être récupéré."
                }
            } else {
                items[index].state = sparkState(remote.state)
                items[index].detail = sparkDetail(remote)
            }
            if !items[index].detail.isEmpty { note("\(items[index].source.lastPathComponent) : \(items[index].detail)") }
            highlightedID = items[index].id
            processedCount += 1
        }
    }

    private func markSpark(_ indexes: [Int], state: ItemState, detail: String) {
        for index in indexes where items[index].state == .running || items[index].state == .queued {
            items[index].state = state
            items[index].detail = detail
            items[index].output = nil
            processedCount += 1
        }
        note(detail)
    }

    private func sparkState(_ remote: String) -> ItemState {
        switch remote {
        case "cleaned": .cleaned
        case "residual": .residual
        case "no_mark": .noMark
        case "identified": .identified
        case "cancelled": .cancelled
        default: .failed
        }
    }

    private func sparkDetail(_ item: SparkItem) -> String {
        let text = item.detail
        if text.contains("SynthID") || text.contains("Régénération CUDA") || text.contains("CUDA") {
            return "L'autre ordinateur a refait l'image et a enlevé les informations du fichier. Il ne peut pas vérifier que la marque invisible a disparu."
        }
        if text.isEmpty, item.state == "cleaned" {
            return "L'autre ordinateur a renvoyé une image. Il ne peut pas vérifier que la marque invisible a disparu."
        }
        return text
    }

    private func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    private func allocateOutput(for source: URL, reserved: inout Set<String>, existing: Set<String>) -> URL {
        let parent = source.deletingLastPathComponent().standardizedFileURL
        let outputDir = outputDirectory.standardizedFileURL
        let avoid = parent == outputDir ? [source.lastPathComponent.lowercased()] : []
        let name = OutputNames.fileName(
            stem: source.deletingPathExtension().lastPathComponent,
            extension: source.pathExtension,
            existingLowercased: existing,
            reservedLowercased: reserved,
            overwrite: overwrite,
            avoidLowercased: Set(avoid)
        )
        reserved.insert(name.lowercased())
        let destination = outputDirectory.appendingPathComponent(name)
        if destination.standardizedFileURL == source.standardizedFileURL {
            let fallback = OutputNames.fileName(
                stem: source.deletingPathExtension().lastPathComponent,
                extension: source.pathExtension,
                existingLowercased: existing,
                reservedLowercased: reserved,
                overwrite: false,
                avoidLowercased: [name.lowercased(), source.lastPathComponent.lowercased()]
            )
            reserved.insert(fallback.lowercased())
            return outputDirectory.appendingPathComponent(fallback)
        }
        return destination
    }

    private func existingOutputNames() -> Set<String> {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: outputDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        return Set(urls.map { $0.lastPathComponent.lowercased() })
    }

    private func refreshEngine() async {
        let cliReady = FileManager.default.isExecutableFile(atPath: paths.cli.path)
        let sourceReady = FileManager.default.fileExists(
            atPath: paths.engine.appendingPathComponent("src/remove_ai_watermarks/cli.py").path
        )
        var version = readVersion(from: paths.engine.appendingPathComponent("pyproject.toml"))
        if cliReady {
            let shown = await run(paths.cli.path, ["--version"])
            if shown.status == 0 {
                let line = shown.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if let found = line.split(separator: " ").last, found.contains(".") {
                    version = String(found)
                }
            }
        }
        engine = EngineStatus(
            version: version,
            commit: await gitLine(["rev-parse", "--short=8", "HEAD"]),
            subject: await gitLine(["log", "-1", "--format=%s"]),
            ready: cliReady && sourceReady
        )
    }

    private func readVersion(from file: URL) -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("version = \"") && trimmed.hasSuffix("\"") {
                return String(trimmed.dropFirst("version = \"".count).dropLast())
            }
        }
        return nil
    }

    private func ensureUV() async throws -> URL {
        let candidates = [
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin/uv"),
            URL(fileURLWithPath: "/opt/homebrew/bin/uv"),
            URL(fileURLWithPath: "/usr/local/bin/uv")
        ]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) {
            return found
        }
        note("Installation de uv…")
        let install = await run(
            "/bin/bash",
            ["-lc", "curl -LsSf https://astral.sh/uv/install.sh | env INSTALLER_NO_MODIFY_PATH=1 sh"]
        )
        let installed = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin/uv")
        guard install.status == 0, FileManager.default.isExecutableFile(atPath: installed.path) else {
            throw EngineError.command("uv n'a pas pu être installé.\n\(tail(install.combined))")
        }
        return installed
    }

    private func ensurePython(_ uv: URL) async throws {
        note("Python 3.12…")
        let result = await run(uv.path, ["python", "install", "3.12"])
        guard result.status == 0 else {
            throw EngineError.command("Python 3.12 n'a pas pu être installé.\n\(tail(result.combined))")
        }
        if !FileManager.default.isExecutableFile(atPath: paths.python.path) {
            note("Création de l'environnement…")
            try? FileManager.default.removeItem(at: paths.venv)
            let venv = await run(uv.path, ["venv", paths.venv.path, "--python", "3.12"])
            guard venv.status == 0 else {
                throw EngineError.command("L'environnement Python n'a pas pu être créé.\n\(tail(venv.combined))")
            }
        }
    }

    private func ensureClone() async throws {
        let gitDir = paths.engine.appendingPathComponent(".git")
        if FileManager.default.fileExists(atPath: gitDir.path) {
            return
        }
        note("Téléchargement du dépôt GitHub…")
        try? FileManager.default.removeItem(at: paths.engine)
        let clone = await run(
            "/usr/bin/git",
            [
                "clone", "--filter=blob:none", "--depth", "1", "--sparse",
                SupportPaths.upstream, paths.engine.path
            ]
        )
        guard clone.status == 0 else {
            throw EngineError.command("Le clone GitHub a échoué.\n\(tail(clone.combined))")
        }
        let sparse = await run(
            "/usr/bin/git",
            ["-C", paths.engine.path, "sparse-checkout", "set", "--skip-checks", "src", "pyproject.toml", "README.md", "LICENSE"]
        )
        guard sparse.status == 0 else {
            throw EngineError.command("La sélection des fichiers du dépôt a échoué.\n\(tail(sparse.combined))")
        }
    }

    private func installPackages(_ uv: URL) async throws {
        note("Installation des bibliothèques (\(SupportPaths.extras))…")
        note("La première fois, cela télécharge OpenCV, ONNX Runtime et Pillow.")
        let result = await run(
            uv.path,
            ["pip", "install", "--python", paths.python.path, "-e", ".[\(SupportPaths.extras)]"],
            currentDirectory: paths.engine
        )
        guard result.status == 0 else {
            throw EngineError.command("L'installation des bibliothèques a échoué.\n\(tail(result.combined))")
        }
        let check = await run(paths.cli.path, ["--version"])
        guard check.status == 0 else {
            throw EngineError.command("La commande remove-ai-watermarks ne démarre pas.\n\(tail(check.combined))")
        }
    }

    private func gitLine(_ arguments: [String]) async -> String? {
        guard FileManager.default.fileExists(atPath: paths.engine.appendingPathComponent(".git").path) else {
            return nil
        }
        let result = await run("/usr/bin/git", ["-C", paths.engine.path] + arguments)
        guard result.status == 0 else { return nil }
        let line = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? nil : line
    }

    @discardableResult
    private func run(
        _ executable: String,
        _ arguments: [String],
        currentDirectory: URL? = nil
    ) async -> ProcessOutcome {
        let environment: [String: String] = [
            "HF_HOME": paths.huggingface.path,
            "HUGGINGFACE_HUB_CACHE": paths.huggingface.appendingPathComponent("hub").path,
            "XDG_CACHE_HOME": paths.cache.path,
            "VIRTUAL_ENV": paths.venv.path
        ]
        return await ProcessRunner.run(
            executable: executable,
            arguments: arguments,
            currentDirectory: currentDirectory,
            extraEnvironment: environment,
            job: job
        ) { [weak self] chunk in
            let text = chunk
            Task { @MainActor in
                self?.appendLog(text)
            }
        }
    }

    private func note(_ text: String) {
        appendLog("\n— \(text)\n")
    }

    private func appendLog(_ chunk: String) {
        log += LogText.normalize(chunk)
        if log.count > 120_000 {
            log.removeFirst(log.count - 100_000)
        }
    }

    private func tail(_ text: String) -> String {
        let clean = LogText.normalize(text).trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.count <= 1_200 { return clean }
        return String(clean.suffix(1_200))
    }

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct WebHealth: Decodable {
    var ok: Bool
    var service: String
}

private final class WebSession {
    var process: Process?
    var output: FileHandle?
    var starting = false
}

enum EngineError: LocalizedError {
    case command(String)

    var errorDescription: String? {
        switch self {
        case .command(let message): message
        }
    }
}
