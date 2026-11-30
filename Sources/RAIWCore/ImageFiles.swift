import Foundation

public enum ImageFiles {
    public static let extensions: Set<String> = [
        "png", "jpg", "jpeg", "jfif", "webp", "tif", "tiff",
        "heic", "heif", "bmp", "gif", "avif", "jxl", "dng"
    ]

    public static func isImage(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    /// Fichiers image trouvés dans la sélection. Les dossiers sont parcourus,
    /// les fichiers cachés sont ignorés.
    public static func collect(from urls: [URL], fileManager: FileManager = .default) -> [URL] {
        var found: [URL] = []
        var seen = Set<String>()
        for url in urls {
            append(url, into: &found, seen: &seen, fileManager: fileManager)
        }
        return found.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    private static func append(
        _ url: URL,
        into found: inout [URL],
        seen: inout Set<String>,
        fileManager: FileManager
    ) {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        if isDirectory.boolValue {
            guard let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { return }
            for case let item as URL in enumerator {
                guard isImage(item) else { continue }
                let key = item.standardizedFileURL.path
                if seen.insert(key).inserted {
                    found.append(item)
                }
            }
        } else if url.pathExtension.lowercased() == "zip" {
            appendZip(url, into: &found, seen: &seen, fileManager: fileManager)
        } else if isImage(url) {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted {
                found.append(url)
            }
        }
    }

    /// Ouvre une archive dans un dossier temporaire et y reprend les images.
    /// Les liens, les fichiers cachés et `__MACOSX` sont ignorés. Au-delà de
    /// 400 images, le reste de l'archive est laissé de côté.
    private static func appendZip(
        _ url: URL,
        into found: inout [URL],
        seen: inout Set<String>,
        fileManager: FileManager
    ) {
        let destination = fileManager.temporaryDirectory
            .appendingPathComponent("raiw-zip-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-qq", "-o", url.path, "-d", destination.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return
        }
        guard process.terminationStatus == 0 || process.terminationStatus == 1 else { return }
        let root = destination.standardizedFileURL.path
        guard let enumerator = fileManager.enumerator(
            at: destination,
            includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return }
        for case let item as URL in enumerator {
            if item.pathComponents.contains("__MACOSX") { continue }
            let path = item.standardizedFileURL.path
            guard path.hasPrefix(root + "/") else { continue }
            let values = try? item.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            if values?.isSymbolicLink == true || values?.isRegularFile == false { continue }
            guard isImage(item) else { continue }
            if found.count >= 400 { return }
            if seen.insert(path).inserted {
                found.append(item)
            }
        }
    }
}
