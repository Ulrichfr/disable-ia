import Foundation

public struct IdentifySummary: Equatable, Sendable {
    public var isAIGenerated: Bool?
    public var platform: String?
    public var confidence: String
    public var sourceKind: String?
    public var watermarks: [String]
    public var caveats: [String]
    public var clashes: [String]

    public var verdictText: String {
        switch isAIGenerated {
        case true:
            if sourceKind == "enhanced" {
                return "Photo réelle avec une zone générée"
            }
            if sourceKind == "generated" {
                return "Image générée par une IA"
            }
            return "Signal d'IA détecté"
        case false:
            return "Aucun signal d'IA lu"
        case nil:
            return "Provenance inconnue"
        }
    }

    public var confidenceText: String {
        switch confidence {
        case "high": "Haute"
        case "medium": "Moyenne"
        case "none": "Aucune"
        default: confidence.isEmpty ? "—" : confidence
        }
    }

    public var platformText: String {
        let value = platform?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "Non déterminée" : value
    }
}

public enum IdentifyParse {
    public static func parse(stdout: String) -> IdentifySummary? {
        guard let json = firstJSONObject(in: stdout),
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        var watermarks = stringList(object["watermarks"])
        if watermarks.isEmpty, let signals = object["signals"] as? [[String: Any]] {
            watermarks = signals.compactMap { signal in
                guard let name = signal["name"] as? String, !name.isEmpty else { return nil }
                if let detail = signal["detail"] as? String {
                    let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        return "\(name) — \(trimmed)"
                    }
                }
                return name
            }
        }

        return IdentifySummary(
            isAIGenerated: optionalBool(object["is_ai_generated"]),
            platform: object["platform"] as? String,
            confidence: object["confidence"] as? String ?? "",
            sourceKind: object["ai_source_kind"] as? String,
            watermarks: watermarks,
            caveats: stringList(object["caveats"]),
            clashes: stringList(object["integrity_clashes"])
        )
    }

    static func firstJSONObject(in text: String) -> String? {
        guard let start = text.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else if character == "\"" {
                inString = true
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(text[start...index])
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func optionalBool(_ value: Any?) -> Bool? {
        if value == nil || value is NSNull { return nil }
        if let bool = value as? Bool { return bool }
        return nil
    }

    private static func stringList(_ value: Any?) -> [String] {
        (value as? [Any])?.compactMap { $0 as? String } ?? []
    }
}
