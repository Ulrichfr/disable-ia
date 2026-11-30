import Foundation

public struct SparkAddress: Equatable, Sendable {
    public var origin: URL
    public var token: String

    public var display: String { origin.absoluteString }

    public static func parse(address: String, token: String) -> Result<SparkAddress, SparkAddressError> {
        let rawAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        var rawToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawAddress.isEmpty else { return .failure(.emptyAddress) }
        guard let pieces = URLComponents(string: rawAddress),
              let scheme = pieces.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = pieces.host, !host.isEmpty,
              pieces.user == nil,
              pieces.path.isEmpty || pieces.path == "/",
              pieces.fragment == nil
        else {
            return .failure(.badAddress)
        }
        if rawToken.isEmpty, let found = pieces.queryItems?.first(where: { $0.name == "token" })?.value {
            rawToken = found.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let local = host == "localhost" || host == "127.0.0.1"
        if rawToken.isEmpty, !local { return .failure(.emptyToken) }
        if rawToken.contains(where: { $0.isNewline || $0 == "\"" }) { return .failure(.badAddress) }

        var origin = URLComponents()
        origin.scheme = scheme
        origin.host = host
        origin.port = pieces.port ?? 8765
        guard let url = origin.url else { return .failure(.badAddress) }
        return .success(SparkAddress(origin: url, token: rawToken))
    }
}

public enum SparkAddressError: Error, Equatable, Sendable {
    case emptyAddress
    case emptyToken
    case badAddress

    public var message: String {
        switch self {
        case .emptyAddress:
            "Indiquez l'adresse affichée sur l'autre ordinateur. Elle ressemble à http://192.168.1.20:8765."
        case .emptyToken:
            "Indiquez le jeton. Il est dans l'adresse affichée sur l'autre ordinateur, après token=."
        case .badAddress:
            "Cette adresse n'est pas celle de la page. Collez l'adresse affichée dans la fenêtre de l'autre ordinateur."
        }
    }
}

public struct SparkUpload: Equatable, Sendable {
    public var name: String
    public var data: Data

    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

public struct SparkItem: Equatable, Sendable {
    public var id: String
    public var name: String
    public var state: String
    public var detail: String
    public var hasOutput: Bool
}

public struct SparkSnapshot: Equatable, Sendable {
    public var id: String
    public var status: String
    public var processed: Int
    public var total: Int
    public var items: [SparkItem]

    public var isFinished: Bool { status == "done" || status == "cancelled" }
}

public enum SparkLimits {
    public static let maxFiles = 40
    public static let maxBytes = 80 * 1024 * 1024
}

public enum SparkNames {
    public static func storedName(_ name: String) -> String {
        let base = URL(fileURLWithPath: name).lastPathComponent.replacingOccurrences(of: "\0", with: "")
        var cleaned = ""
        for character in base {
            if character.isLetter || character.isNumber || "._- ".contains(character) {
                cleaned.append(character)
            } else {
                cleaned.append("_")
            }
        }
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return trimmed.isEmpty ? "image" : trimmed
    }

    /// Même renommage que le service : un doublon devient photo-2.png.
    public static func batchNames(_ names: [String]) -> [String] {
        var used = Set<String>()
        return names.map { name in
            var candidate = storedName(name)
            let url = URL(fileURLWithPath: candidate)
            let stem = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
            var number = 2
            while used.contains(candidate.lowercased()) {
                candidate = "\(stem)-\(number)\(ext)"
                number += 1
            }
            used.insert(candidate.lowercased())
            return candidate
        }
    }
}

public enum SparkReply {
    public static func snapshot(data: Data) -> SparkSnapshot? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = object["id"] as? String,
              isJobID(id),
              let status = object["status"] as? String,
              let processed = object["processed"] as? Int,
              let total = object["total"] as? Int,
              let rawItems = object["items"] as? [[String: Any]]
        else { return nil }
        var items: [SparkItem] = []
        for raw in rawItems {
            guard let itemID = raw["id"] as? String, isItemID(itemID),
                  let name = raw["name"] as? String, !name.isEmpty, !name.contains("/"), !name.contains("\\")
            else { return nil }
            items.append(SparkItem(
                id: itemID,
                name: name,
                state: raw["state"] as? String ?? "failed",
                detail: raw["detail"] as? String ?? "",
                hasOutput: raw["has_output"] as? Bool ?? false
            ))
        }
        return SparkSnapshot(id: id, status: status, processed: processed, total: total, items: items)
    }

    public static func message(status: Int, data: Data) -> String {
        if status == 401 {
            return "L'autre ordinateur a refusé le jeton. Copiez à nouveau l'adresse affichée dans sa fenêtre."
        }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = object["error"] as? String {
            let text = error.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        if (300..<400).contains(status) {
            return "L'autre ordinateur a renvoyé ailleurs. Utilisez l'adresse exacte affichée dans sa fenêtre."
        }
        return "L'autre ordinateur n'a pas répondu correctement."
    }

    public static func isJobID(_ value: String) -> Bool {
        value.count == 32 && value.allSatisfy(\.isHexDigit)
    }

    public static func isItemID(_ value: String) -> Bool {
        (1...4).contains(value.count) && value.allSatisfy(\.isNumber)
    }
}

public enum SparkWire {
    public static func submitRequest(address: SparkAddress, files: [SparkUpload]) -> URLRequest {
        let boundary = "raiw-\(UUID().uuidString)"
        var request = authorized(address, path: "api/jobs")
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        func append(_ text: String) { body.append(Data(text.utf8)) }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"mode\"\r\n\r\nsynthid\r\n")
        for file in files {
            let filename = file.name.replacingOccurrences(of: "\"", with: "")
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: application/octet-stream\r\n\r\n")
            body.append(file.data)
            append("\r\n")
        }
        append("--\(boundary)--\r\n")
        request.httpBody = body
        return request
    }

    public static func pollRequest(address: SparkAddress, jobID: String) -> URLRequest? {
        guard SparkReply.isJobID(jobID) else { return nil }
        return authorized(address, path: "api/jobs/\(jobID)")
    }

    public static func cancelRequest(address: SparkAddress, jobID: String) -> URLRequest? {
        guard SparkReply.isJobID(jobID) else { return nil }
        var request = authorized(address, path: "api/jobs/\(jobID)/cancel")
        request.httpMethod = "POST"
        return request
    }

    public static func outputRequest(address: SparkAddress, jobID: String, itemID: String) -> URLRequest? {
        guard SparkReply.isJobID(jobID), SparkReply.isItemID(itemID) else { return nil }
        var url = address.origin
        for piece in ["api", "jobs", jobID, "items", itemID, "output"] {
            url.append(path: piece)
        }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.query = "download=1"
        guard let url = parts?.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        authorize(&request, token: address.token)
        return request
    }

    private static func authorized(_ address: SparkAddress, path: String) -> URLRequest {
        var url = address.origin
        for piece in path.split(separator: "/") {
            url.append(path: String(piece))
        }
        var request = URLRequest(url: url)
        authorize(&request, token: address.token)
        return request
    }

    private static func authorize(_ request: inout URLRequest, token: String) {
        if !token.isEmpty {
            request.setValue(token, forHTTPHeaderField: "X-RAIW-Token")
        }
    }
}
