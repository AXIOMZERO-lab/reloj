import SwiftUI
import Combine

enum ChronosPalette: String, CaseIterable, Identifiable {
    case pulse, cyan, amber, lime, red
    var id: String { rawValue }
    var label: String {
        switch self {
        case .pulse: return "Violeta / cian"
        case .cyan: return "Cian / lima"
        case .amber: return "Ámbar / turquesa"
        case .lime: return "Lima / azul"
        case .red: return "Coral / azul"
        }
    }
    var primary: Color {
        switch self {
        case .pulse: return Color(red: 0.77, green: 0.42, blue: 1)
        case .cyan: return Color(red: 0, green: 0.88, blue: 1)
        case .amber: return Color(red: 1, green: 0.65, blue: 0.16)
        case .lime: return Color(red: 0.71, green: 0.96, blue: 0.25)
        case .red: return Color(red: 1, green: 0.40, blue: 0.36)
        }
    }
    var secondary: Color {
        switch self {
        case .pulse: return Color(red: 0.12, green: 0.91, blue: 0.93)
        case .cyan: return Color(red: 0.71, green: 0.96, blue: 0.25)
        case .amber: return Color(red: 0.25, green: 0.88, blue: 0.76)
        case .lime, .red: return Color(red: 0.28, green: 0.72, blue: 1)
        }
    }
}

enum ChronosNight: String, CaseIterable, Identifiable {
    case day, night, automatic
    var id: String { rawValue }
    var label: String {
        switch self {
        case .day: return "Día"
        case .night: return "Noche"
        case .automatic: return "Automático"
        }
    }
}

enum ChronosModule: String, CaseIterable, Identifiable {
    case home, moto, explorer, log, environment, atlas
    var id: String { rawValue }
    var label: String {
        switch self {
        case .home: return "Inicio"
        case .moto: return "Moto"
        case .explorer: return "Explorer"
        case .log: return "Bitácora"
        case .environment: return "Entorno"
        case .atlas: return "Atlas"
        }
    }
    var icon: String {
        switch self {
        case .home: return "square.grid.2x2"
        case .moto: return "gauge"
        case .explorer: return "location.north.line"
        case .log: return "book.closed"
        case .environment: return "cloud.sun"
        case .atlas: return "map"
        }
    }
    var accent: Color {
        switch self {
        case .home, .moto: return ChronosPalette.pulse.primary
        case .explorer: return ChronosPalette.amber.secondary
        case .log: return ChronosPalette.amber.primary
        case .environment: return ChronosPalette.cyan.primary
        case .atlas: return ChronosPalette.cyan.secondary
        }
    }
}

final class ChronosAppearance: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var palette: ChronosPalette { didSet { defaults.set(palette.rawValue, forKey: "chronos.appearance.palette") } }
    @Published var night: ChronosNight { didSet { defaults.set(night.rawValue, forKey: "chronos.appearance.night") } }
    @Published var scale: Double { didSet { defaults.set(scale, forKey: "chronos.appearance.scale") } }
    @Published var speedScale: Double { didSet { defaults.set(speedScale, forKey: "chronos.appearance.speedScale") } }
    @Published var nightIntensity: Double { didSet { defaults.set(nightIntensity, forKey: "chronos.appearance.intensity") } }
    @Published var nightStart: Int { didSet { defaults.set(nightStart, forKey: "chronos.appearance.nightStart") } }
    @Published var nightEnd: Int { didSet { defaults.set(nightEnd, forKey: "chronos.appearance.nightEnd") } }
    @Published var launch: ChronosModule { didSet { defaults.set(launch.rawValue, forKey: "chronos.appearance.launch") } }
    @Published var rotation: Int { didSet { defaults.set(rotation, forKey: "chronos.moto.rotation") } }
    @Published var autoRide: Bool { didSet { defaults.set(autoRide, forKey: "chronos.moto.autoRide") } }
    @Published var showLean: Bool { didSet { defaults.set(showLean, forKey: "chronos.appearance.lean") } }
    @Published var showWind: Bool { didSet { defaults.set(showWind, forKey: "chronos.appearance.wind") } }
    @Published private var now = Date()

    init() {
        let d = UserDefaults.standard
        palette = ChronosPalette(rawValue: d.string(forKey: "chronos.appearance.palette") ?? "") ?? .pulse
        night = ChronosNight(rawValue: d.string(forKey: "chronos.appearance.night") ?? "") ?? .day
        scale = min(1.2, max(0.85, d.object(forKey: "chronos.appearance.scale") as? Double ?? 1))
        speedScale = min(1.25, max(0.8, d.object(forKey: "chronos.appearance.speedScale") as? Double ?? 1))
        nightIntensity = min(1, max(0.55, d.object(forKey: "chronos.appearance.intensity") as? Double ?? 0.8))
        nightStart = min(23, max(0, d.object(forKey: "chronos.appearance.nightStart") as? Int ?? 18))
        nightEnd = min(23, max(0, d.object(forKey: "chronos.appearance.nightEnd") as? Int ?? 6))
        launch = ChronosModule(rawValue: d.string(forKey: "chronos.appearance.launch") ?? "") ?? .home
        rotation = MotoMath.normalizedRotation(d.integer(forKey: "chronos.moto.rotation"))
        autoRide = d.bool(forKey: "chronos.moto.autoRide")
        showLean = d.object(forKey: "chronos.appearance.lean") as? Bool ?? true
        showWind = d.object(forKey: "chronos.appearance.wind") as? Bool ?? true
    }

    func refresh() { now = Date() }

    var isNight: Bool {
        if night == .night { return true }
        if night == .day { return false }
        return MotoMath.nightHour(Calendar.current.component(.hour, from: now), start: nightStart, end: nightEnd)
    }
    var accent: Color { isNight ? Color(red: 1, green: 0.43, blue: 0.17).opacity(nightIntensity) : palette.primary }
    var secondaryAccent: Color { isNight ? Color(red: 1, green: 0.65, blue: 0.28).opacity(nightIntensity) : palette.secondary }
    var ink: Color { isNight ? Color(red: 1, green: 0.66, blue: 0.37).opacity(nightIntensity) : .white }
    var muted: Color { isNight ? Color(red: 0.95, green: 0.52, blue: 0.30).opacity(max(0.7, nightIntensity)) : Color(red: 0.67, green: 0.72, blue: 0.79) }
    var line: Color { isNight ? accent.opacity(0.30) : Color(red: 0.17, green: 0.20, blue: 0.25) }
    var surface: Color { isNight ? Color(red: 0.10, green: 0.035, blue: 0.01) : Color(red: 0.065, green: 0.08, blue: 0.11) }
    func moduleColor(_ module: ChronosModule) -> Color {
        isNight ? accent : (module == .explorer || module == .atlas || module == .environment ? palette.secondary : palette.primary)
    }
    func reset() {
        palette = .pulse; night = .day; scale = 1; speedScale = 1; nightIntensity = 0.8
        nightStart = 18; nightEnd = 6; launch = .home; rotation = 0
        showLean = true; showWind = true; refresh()
    }
}
