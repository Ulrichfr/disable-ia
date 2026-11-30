import Foundation

public enum ProcessMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case clean
    case visible
    case metadata
    case identify
    case spark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .clean: "Logo et infos"
        case .identify: "Seulement regarder"
        case .visible: "Seulement le logo"
        case .metadata: "Seulement les infos"
        case .spark: "L'autre ordinateur"
        }
    }

    public var subtitle: String {
        switch self {
        case .clean:
            "Enlève un logo ou un texte reconnu, puis les informations cachées du fichier. L'image n'est pas refaite."
        case .identify:
            "Lit ce que le fichier raconte, et n'écrit rien."
        case .visible:
            "Enlève un logo ou un texte reconnu. L'image autour est reconstruite à cet endroit."
        case .metadata:
            "Enlève les informations cachées du fichier. Les pixels de la photo ne changent pas."
        case .spark:
            "Envoie des copies à l'autre ordinateur pour qu'il refasse l'image, puis ramène le résultat ici."
        }
    }

    public var actionTitle: String {
        switch self {
        case .clean: "Lancer sur ce Mac"
        case .identify: "Regarder"
        case .visible: "Enlever le logo"
        case .metadata: "Enlever les infos"
        case .spark: "Envoyer à l'autre ordinateur"
        }
    }
}

public enum FillBackend: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case cv2
    case migan
    case lama

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: "Au choix"
        case .cv2: "Simple"
        case .migan: "Équilibré"
        case .lama: "Plus soigné"
        }
    }

    public var subtitle: String {
        switch self {
        case .auto:
            "Prend le plus soigné s'il est déjà là, sinon l'équilibré, sinon le simple."
        case .cv2:
            "Reconstruit la zone du logo sans rien télécharger. Le rendu est plus grossier."
        case .migan:
            "Reconstruit la zone du logo. Bon équilibre. Le premier usage télécharge un modèle."
        case .lama:
            "Reconstruit la zone avec plus de soin. Demande beaucoup de mémoire."
        }
    }
}
