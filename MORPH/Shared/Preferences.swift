import Foundation

enum FaceStyle: String, CaseIterable, Codable, Identifiable {
    case orbital, pulse, monolith, kinetic
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum FacePalette: String, CaseIterable, Codable, Identifiable {
    case ultraviolet, aurora, solar, ice, nocturne
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ultraviolet: return "Ultravioleta"
        case .aurora: return "Aurora"
        case .solar: return "Solar"
        case .ice: return "Hielo"
        case .nocturne: return "Nocturna"
        }
    }
}

struct FacePreferences: Codable, Equatable {
    var style: FaceStyle = .orbital
    var palette: FacePalette = .ultraviolet
    var showSeconds = true
    var use24Hour = true
    var revision: Double = 0

    func newer(than other: FacePreferences) -> Bool { revision > other.revision }
}
