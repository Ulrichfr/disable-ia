import Foundation

public enum ProcessMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case clean
    case visible
    case metadata
    case identify

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .clean: "Nettoyer"
        case .identify: "Identifier"
        case .visible: "Marques"
        case .metadata: "Métadonnées"
        }
    }

    public var subtitle: String {
        switch self {
        case .clean:
            "Retire une marque visible connue, puis toutes les métadonnées d'IA, et relit le fichier."
        case .identify:
            "Repère les marques et la provenance, sans modifier les fichiers."
        case .visible:
            "Retire les marques visibles connues. Les métadonnées d'IA partent avec, si l'option est cochée."
        case .metadata:
            "Retire C2PA, EXIF, XMP, IPTC et les étiquettes AIGC, sans toucher aux pixels."
        }
    }

    public var actionTitle: String {
        switch self {
        case .clean: "Nettoyer"
        case .identify: "Identifier"
        case .visible: "Retirer les marques"
        case .metadata: "Retirer les métadonnées"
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
        case .auto: "Automatique"
        case .cv2: "OpenCV"
        case .migan: "MI-GAN"
        case .lama: "LaMa"
        }
    }

    public var subtitle: String {
        switch self {
        case .auto:
            "Le meilleur modèle déjà installé. LaMa passe avant MI-GAN, puis OpenCV."
        case .cv2:
            "Remplissage classique. Aucun téléchargement, moins fidèle sur les textures."
        case .migan:
            "Modèle léger. Bon compromis, environ 1 Go de mémoire au traitement."
        case .lama:
            "Meilleur remplissage. Environ 4,7 Go de mémoire au traitement."
        }
    }
}
