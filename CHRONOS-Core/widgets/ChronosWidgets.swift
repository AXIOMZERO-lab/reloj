import SwiftUI
import WidgetKit

private enum Module: String {
    case moto, explorer, log, environment
    var command: ShortcutCommand {
        switch self {
        case .moto: return .moto
        case .explorer: return .explorer
        case .log: return .log
        case .environment: return .environment
        }
    }
    var title: String {
        switch self {
        case .moto: return "Moto"
        case .explorer: return "Explorer"
        case .log: return "Bitácora"
        case .environment: return "Entorno"
        }
    }
    var detail: String {
        switch self {
        case .moto: return "Telemetría GPS"
        case .explorer: return "Brújula y puntos"
        case .log: return "Viajes y estadísticas"
        case .environment: return "Altitud y presión"
        }
    }
    var symbol: String {
        switch self {
        case .moto: return "gauge"
        case .explorer: return "location.north.circle"
        case .log: return "book.closed"
        case .environment: return "cloud.sun"
        }
    }
    var accent: Color {
        switch self {
        case .moto: return Color(red: 0.73, green: 0.55, blue: 1)
        case .explorer: return Color(red: 0.24, green: 0.90, blue: 0.80)
        case .log: return Color(red: 1, green: 0.68, blue: 0.30)
        case .environment: return Color(red: 0.53, green: 0.78, blue: 1)
        }
    }
}

private struct ModuleEntry: TimelineEntry { let date: Date }
private struct ModuleProvider: TimelineProvider {
    func placeholder(in context: Context) -> ModuleEntry { ModuleEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (ModuleEntry) -> Void) {
        completion(ModuleEntry(date: Date()))
    }
    // A launcher has no stale telemetry: never spend background refreshes on static content.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ModuleEntry>) -> Void) {
        completion(Timeline(entries: [ModuleEntry(date: Date())], policy: .never))
    }
}

private struct ModuleComplication: View {
    @Environment(\.widgetFamily) private var family
    let module: Module

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(module.title, systemImage: module.symbol)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 2) {
                        Image(systemName: module.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .widgetAccentable()
                        Text(module == .log ? "LOG" : module == .environment ? "ENV" : module == .explorer ? "EXP" : "MOTO")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .minimumScaleFactor(0.6).lineLimit(1)
                    }
                }
            case .accessoryCorner:
                Image(systemName: module.symbol)
                    .font(.system(size: 21, weight: .semibold))
                    .widgetAccentable()
                    .widgetLabel { Text(module.title) }
            default:
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9).fill(module.accent.opacity(0.16))
                        Image(systemName: module.symbol)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(module.accent)
                            .widgetAccentable()
                    }.frame(width: 41, height: 41)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(module.title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                        Text(module.detail).font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.65)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(module.command.widgetURL)
        .accessibilityLabel("Abrir " + module.title + " en AXIORVAN")
    }
}

@MainActor
private func moduleConfiguration(_ module: Module) -> some WidgetConfiguration {
    StaticConfiguration(kind: "chronos." + module.rawValue, provider: ModuleProvider()) { _ in
        ModuleComplication(module: module)
    }
    .configurationDisplayName("AXIORVAN · " + module.title)
    .description(module.detail)
    .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
}

// Widget requires init(); distinct concrete types also keep the four kinds stable.
private struct MotoWidget: Widget {
    var body: some WidgetConfiguration { moduleConfiguration(.moto) }
}
private struct ExplorerWidget: Widget {
    var body: some WidgetConfiguration { moduleConfiguration(.explorer) }
}
private struct LogWidget: Widget {
    var body: some WidgetConfiguration { moduleConfiguration(.log) }
}
private struct EnvironmentWidget: Widget {
    var body: some WidgetConfiguration { moduleConfiguration(.environment) }
}

@main
struct ChronosWidgetBundle: WidgetBundle {
    var body: some Widget {
        MotoWidget()
        ExplorerWidget()
        LogWidget()
        EnvironmentWidget()
    }
}
