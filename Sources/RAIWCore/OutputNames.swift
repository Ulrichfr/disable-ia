import Foundation

public enum OutputNames {
    /// Choisit un nom de fichier dans le dossier de sortie.
    ///
    /// `existingLowercased` décrit ce qui est déjà sur le disque.
    /// `reservedLowercased` décrit les noms déjà attribués dans ce lot :
    /// deux sources homonymes ne doivent pas écrire le même fichier.
    /// `avoidLowercased` ne doit jamais être écrasé (le fichier source, s'il
    /// se trouve dans le dossier de sortie).
    public static func fileName(
        stem: String,
        extension ext: String,
        existingLowercased: Set<String>,
        reservedLowercased: Set<String>,
        overwrite: Bool,
        avoidLowercased: Set<String>
    ) -> String {
        let cleanStem = stem.isEmpty ? "image" : stem
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        func compose(_ number: Int?) -> String {
            if let number {
                return "\(cleanStem)-\(number)\(suffix)"
            }
            return "\(cleanStem)\(suffix)"
        }

        let preferred = compose(nil)
        let preferredKey = preferred.lowercased()
        let blocked = avoidLowercased.contains(preferredKey) || reservedLowercased.contains(preferredKey)
        if !blocked && (overwrite || !existingLowercased.contains(preferredKey)) {
            return preferred
        }

        var number = 2
        while number < 10_000 {
            let name = compose(number)
            let key = name.lowercased()
            if !avoidLowercased.contains(key)
                && !reservedLowercased.contains(key)
                && !existingLowercased.contains(key) {
                return name
            }
            number += 1
        }
        return "\(cleanStem)-\(UUID().uuidString)\(suffix)"
    }
}
