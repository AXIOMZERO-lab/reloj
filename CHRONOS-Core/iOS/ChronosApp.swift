import SwiftUI
import AppIntents
import UniformTypeIdentifiers

@main
struct ChronosApp: App {
    @StateObject private var link = PhoneLink()
    @StateObject private var garage = GarageStore()
    @AppStorage("orvex.phone.theme") private var theme = "pulse"
    init() { ChronosPhoneShortcuts.updateAppShortcutParameters() }

    var body: some Scene {
        WindowGroup {
            OrvexPhone(link: link, garage: garage, theme: $theme)
                .preferredColorScheme(.dark)
        }
    }
}

private struct OrvexPhone: View {
    @ObservedObject var link: PhoneLink
    @ObservedObject var garage: GarageStore
    @Binding var theme: String
    @State private var tab = 0
    @State private var importer = false
    @State private var removeMap = false
    @State private var removePlaces = false
    @State private var importError: String?
    @State private var deleteTarget: TripSummary?
    @State private var clearTrips = false
    @State private var selected: TripSummary?
    @State private var showSettings = false
    @State private var period = 7

    private var accent: Color {
        switch theme {
        case "cyan": return Color(red: 0.12, green: 0.91, blue: 0.93)
        case "amber": return Color(red: 1, green: 0.65, blue: 0.16)
        case "lime": return Color(red: 0.71, green: 0.96, blue: 0.25)
        case "red": return Color(red: 1, green: 0.40, blue: 0.36)
        case "night": return Color(red: 1, green: 0.45, blue: 0.20)
        default: return Color(red: 0.77, green: 0.42, blue: 1)
        }
    }
    private var total: Double { link.totalDistance / 1000 }
    private var filtered: [TripSummary] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -(period - 1), to: Calendar.current.startOfDay(for: Date())) ?? Date()
        return link.trips.filter { $0.date >= cutoff }
    }
    private var movingKm: Double { filtered.reduce(0) { $0 + $1.distance / 1000 } }
    private struct DayDistance: Identifiable { let day: Date; let km: Double; var id: Date { day } }
    private var labels: [DayDistance] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let grouped = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.date) }
        return (0..<period).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayDistance(day: day, km: (grouped[day] ?? []).reduce(0) { $0 + $1.distance / 1000 })
        }
    }
    private static let mapImportTypes: [UTType] = [
        UTType(filenameExtension: "atlas") ?? .data,
        UTType(filenameExtension: "places") ?? .data,
        UTType(filenameExtension: "mbtiles") ?? .data,
        UTType(filenameExtension: "gpx") ?? .xml,
        UTType(filenameExtension: "routing") ?? .data
    ]

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            if url.pathExtension.lowercased() == "gpx" {
                link.importGuide(url)
            } else {
                link.importAtlas(url)
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            NavigationStack { page { dashboard } }
                .tabItem { Label("Inicio", systemImage: "gauge.with.dots.needle.67percent") }.tag(0)
            NavigationStack { page { history } }
                .tabItem { Label("Viajes", systemImage: "road.lanes") }.tag(1)
            NavigationStack { page { maps } }
                .tabItem { Label("Atlas", systemImage: "map") }.tag(2)
            NavigationStack { page { GaragePanel(store: garage, total: total, accent: accent) } }
                .tabItem { Label("Moto", systemImage: "wrench.and.screwdriver") }.tag(3)
        }
    }

    private var presentedTabs: some View {
        tabs
            .tint(accent)
            .sheet(isPresented: $showSettings) { settings }
            .sheet(item: $selected) { trip in
                NavigationStack { RouteReport(trip: trip, link: link, accent: accent) }
            }
            .fileImporter(isPresented: $importer, allowedContentTypes: Self.mapImportTypes, onCompletion: handleImport)
    }

    var body: some View {
        presentedTabs
        .onAppear { link.syncDeletions() }
        .alert("¿Eliminar calles y lugares del iPhone?", isPresented: $removePlaces) {
            Button("Eliminar", role: .destructive) { link.removeLocalAtlas(.places) }
            Button("Cancelar", role: .cancel) {}
        }
        .alert("¿Eliminar mapa del iPhone?", isPresented: $removeMap) {
            Button("Eliminar", role: .destructive) { link.removeLocalAtlas() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("El mapa del reloj y los viajes se conservan.") }
        .alert("¿Borrar viaje?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button("Eliminar", role: .destructive) { if let trip = deleteTarget { link.deleteTrip(trip.id) }; deleteTarget = nil }
            Button("Cancelar", role: .cancel) { deleteTarget = nil }
        } message: { Text("Elimina el recorrido de ambos dispositivos. El odómetro acumulado no cambia.") }
        .alert("¿Vaciar bitácora?", isPresented: $clearTrips) {
            Button("Eliminar", role: .destructive) { link.deleteAllTrips() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Los kilómetros acumulados se conservan.") }
    }

    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) { content() }
                .padding(16)
        }
        .background(Color(red: 0.035, green: 0.05, blue: 0.075))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 7) {
                    Image(systemName: "location.north.circle").foregroundStyle(accent)
                    Text("AXIORVAN").font(.system(size: 20, weight: .heavy, design: .rounded)).tracking(2)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape").font(.title3) }
                    .accessibilityLabel("Configuración")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                Circle().fill(link.reachable ? Color.green : Color.secondary).frame(width: 7, height: 7)
                Text(link.status).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "applewatch").foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(garage.vehicle).font(.headline)
                Text(garage.odometer(total).map { metric($0, decimals: 1) } ?? metric(total, decimals: 1))
                    .font(.system(size: 49, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(accent).minimumScaleFactor(0.6).lineLimit(1)
                Text(garage.odometer(total) == nil ? "km registrados" : "km · odómetro estimado").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Label("\(link.totalTrips) viajes", systemImage: "road.lanes")
                    Spacer()
                    Text(clockDuration(link.totalTime)).monospacedDigit()
                }.font(.subheadline)
            }.orvCard()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Distancia").font(.headline)
                    Spacer()
                    Picker("Período", selection: $period) {
                        Text("7 días").tag(7); Text("30 días").tag(30)
                    }.pickerStyle(.segmented).frame(width: 155)
                }
                Text(metric(movingKm, decimals: 1) + " km").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(accent)
                let days = labels
                let maximum = max(1, days.map(\.km).max() ?? 1)
                HStack(alignment: .bottom, spacing: period == 7 ? 8 : 2) {
                    ForEach(days) { day in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(day.km > 0 ? accent : Color.white.opacity(0.06))
                                .frame(height: max(3, CGFloat(day.km / maximum) * 84))
                            if period == 7 { Text(day.day.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 10)).foregroundStyle(.secondary) }
                        }.frame(maxWidth: .infinity)
                            .accessibilityLabel(day.day.formatted(date: .abbreviated, time: .omitted) + " " + metric(day.km, decimals: 1) + " km")
                    }
                }.frame(height: 105, alignment: .bottom)
            }.orvCard()
            HStack(spacing: 12) {
                stat("Viajes", "\(filtered.count)", "road.lanes")
                stat("Máxima GPS", metric(filtered.compactMap(\.maxSpeed).max()) + " km/h", "speedometer")
            }
            if let service = garage.services.min(by: { garage.remaining($0, total: total) < garage.remaining($1, total: total) }) {
                Button { tab = 3 } label: {
                    HStack {
                        Image(systemName: "wrench.and.screwdriver").foregroundStyle(accent).font(.title2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(service.name).font(.headline)
                            Text(garage.remaining(service, total: total) <= 0 ? "Vencido" : "En " + metric(garage.remaining(service, total: total)) + " km").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }.orvCard()
                }.buttonStyle(.plain)
            }
            if let first = link.trips.first {
                Text("Último viaje").font(.headline)
                tripCard(first)
            }
        }
    }
    private func stat(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
        }.orvCard()
    }
    private var history: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recorridos").font(.largeTitle.bold())
                Spacer()
                if !link.trips.isEmpty { Button("Borrar", role: .destructive) { clearTrips = true }.font(.caption) }
            }
            if link.trips.isEmpty { ContentUnavailableView("Sin viajes", systemImage: "road.lanes") }
            ForEach(link.trips) { trip in tripCard(trip) }
        }
    }
    private func tripCard(_ trip: TripSummary) -> some View {
        HStack {
            Button { selected = trip } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(trip.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        if trip.automatic == true { Text("AUTO").font(.caption2.bold()).foregroundStyle(accent) }
                    }
                    Text(metric(trip.distance / 1000, decimals: 2) + " km")
                        .font(.system(size: 31, weight: .bold, design: .rounded)).foregroundStyle(accent)
                    HStack {
                        Text(clockDuration(trip.wallDuration ?? trip.duration))
                        Text(metric(trip.averageSpeed, decimals: 1) + " km/h")
                        if (trip.routeCount ?? 0) > 0 { Image(systemName: "map") }
                    }.font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button(role: .destructive) { deleteTarget = trip } label: {
                Image(systemName: "trash").foregroundStyle(.secondary).frame(width: 44, height: 44)
            }.buttonStyle(.plain).accessibilityLabel("Borrar viaje")
        }.orvCard()
    }
    private var maps: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Atlas").font(.largeTitle.bold())
            if AtlasStore.installed { AtlasPhoneMap(link: link, accent: accent) }
            AtlasTransferPanel(link: link, sender: link.atlasSender, importError: importError,
                onImport: { importer = true; importError = nil }, onRemove: { removeMap = true }, onRemovePlaces: { removePlaces = true })
            routePanel
            Text("Recorridos").font(.headline)
            if link.trips.filter({ ($0.routeCount ?? 0) > 0 }).isEmpty {
                ContentUnavailableView("Sin rutas registradas", systemImage: "map")
            }
            ForEach(link.trips.filter { ($0.routeCount ?? 0) > 0 }) { trip in tripCard(trip) }
        }
    }
    private func maneuverRow(_ item: AtlasGuide.Maneuver) -> some View {
        let distance = metric(item.distance / 1000, decimals: 1)
        let road = item.road.map { " · " + $0 } ?? ""
        return Text(distance + " km · " + item.direction + road).font(.caption)
    }

    private var routePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
                Label("Ruta", systemImage: "point.topleft.down.to.point.bottomright.curvepath").font(.headline)
                if let guide = link.guide {
                    Text(guide.name).font(.subheadline)
                    if let meters=guide.routeMeters { Text(metric(meters/1000,decimals:1) + " km").font(.title2.bold()) }
                    if let a=guide.originSnap,let b=guide.destinationSnap {
                        Text("Ajuste al mapa · inicio " + metric(a) + " m · fin " + metric(b) + " m").font(.caption2).foregroundStyle(.secondary)
                    }
                    if let maneuvers=guide.maneuvers, !maneuvers.isEmpty {
                        DisclosureGroup("Giros previstos") {
                            ForEach(maneuvers.indices, id: \.self) { index in
                                maneuverRow(maneuvers[index])
                            }
                        }
                    }
                    Button("Enviar ruta al reloj") { link.sendGuide() }.buttonStyle(.borderedProminent)
                    Button("Quitar ruta del iPhone", role: .destructive) { link.clearGuide() }.font(.caption)
                }
                if link.guideBusy { ProgressView(); Button("Cancelar cálculo") { link.cancelRouteCalculation() }.font(.caption) }
                Button("Importar GPX") { importer = true }.buttonStyle(.bordered)
                if !link.guideStatus.isEmpty { Text(link.guideStatus).font(.caption).foregroundStyle(.secondary) }
            }.orvCard()
    }
    private var settings: some View {
        NavigationStack {
            Form {
                Section("Apariencia") {
                    Picker("Tema", selection: $theme) {
                        Text("Pulse").tag("pulse"); Text("Cian").tag("cyan"); Text("Ámbar").tag("amber")
                        Text("Lima").tag("lime"); Text("Coral").tag("red"); Text("Noche").tag("night")
                    }
                }
                Section("Conectividad") {
                    Text(link.syncStatus)
                    Button("Sincronizar borrados") { link.syncDeletions() }
                }
                Section("Atajos") {
                    ShortcutsLink()
                    Button("Actualizar registro") { ChronosPhoneShortcuts.updateAppShortcutParameters() }
                }
            }.navigationTitle("Configuración")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { showSettings = false } } }
        }
    }
}

extension View {
    func orvCard() -> some View {
        self.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.075, green: 0.10, blue: 0.14), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.07), lineWidth: 1))
    }
}

private struct AtlasTransferPanel: View {
    @ObservedObject var link: PhoneLink
    @ObservedObject var sender: AtlasSender
    let importError: String?
    let onImport: () -> Void
    let onRemove: () -> Void
    let onRemovePlaces: () -> Void
    @State private var confirmCancel = false
    @State private var removeRaster: AtlasPackage?
    private let accent = Color(red: 0.25, green: 0.88, blue: 0.76)
    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Atlas · Mapas offline", systemImage: "map").font(.headline).foregroundStyle(accent)
            Text(link.atlasStatus).font(.caption).foregroundStyle(.secondary)
            if let importError { Text(importError).font(.caption).foregroundStyle(.orange) }
            if AtlasStore.installed { Text("Mapa vial · " + AtlasStore.size).font(.caption) }
            if AtlasStore.installed(.places) { Text("Calles y lugares · " + AtlasStore.size(.places)).font(.caption) }
            if let plan = sender.plan {
                HStack {
                    Text(plan.target.title).font(.headline)
                    Spacer()
                    Image(systemName: "applewatch").foregroundStyle(accent)
                }
                Text(String(Int(sender.fraction * 100)) + "%")
                    .font(.system(size: 38, weight: .heavy, design: .rounded)).monospacedDigit().foregroundStyle(accent)
                ProgressView(value: sender.fraction).tint(accent)
                HStack {
                    Text(size(sender.confirmed) + " / " + size(plan.total) + " confirmados")
                    Spacer()
                    if sender.rate > 0 && !sender.paused {
                        let remaining = Double(max(0, plan.total - sender.confirmed)) / sender.rate
                        Text("≈ " + clockDuration(min(remaining, 86400)))
                    }
                }.font(.caption2).foregroundStyle(.secondary)
                Label("Importación validada", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(accent)
                Label(sender.status, systemImage: sender.paused ? "pause.circle" : "arrow.right.arrow.left")
                    .font(.caption).foregroundStyle(.secondary)
                Label("Instalación final pendiente", systemImage: "circle").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(sender.paused ? "Reanudar" : "Pausar") {
                        if sender.paused { sender.start() } else { sender.pause() }
                    }.buttonStyle(.borderedProminent).tint(accent)
                    Button("Cancelar", role: .destructive) { confirmCancel = true }.buttonStyle(.bordered)
                }
            } else {
                if sender.done {
                    Label(sender.status, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(accent)
                } else { Text(sender.status).font(.caption).foregroundStyle(.secondary) }
                Button("Importar paquete", action: onImport)
                    .buttonStyle(.bordered).disabled(link.atlasBusy)
                Button("Enviar mapa vial al Apple Watch") { link.sendAtlas() }
                    .buttonStyle(.borderedProminent).tint(accent)
                    .disabled(!AtlasStore.installed || link.atlasBusy)
                if AtlasStore.installed {
                    Button("Eliminar copia del iPhone", role: .destructive, action: onRemove)
                        .font(.caption).disabled(link.atlasBusy)
                }
                if AtlasStore.installed(.places) {
                    Button("Enviar calles y lugares al Apple Watch") { link.sendAtlas(.places) }
                        .buttonStyle(.borderedProminent).tint(accent).disabled(link.atlasBusy)
                    Button("Eliminar calles y lugares del iPhone", role: .destructive, action: onRemovePlaces)
                        .font(.caption).disabled(link.atlasBusy)
                }
                ForEach(AtlasPackage.rasterPackages, id: \.rawValue) { item in
                    if AtlasStore.installed(item) {
                        Text(item.title + " · " + AtlasStore.size(item)).font(.caption)
                        Button("Enviar " + item.title.lowercased() + " al reloj") { link.sendAtlas(item) }
                            .buttonStyle(.bordered).disabled(link.atlasBusy)
                        Button("Eliminar " + item.title.lowercased(), role: .destructive) { removeRaster = item }
                            .font(.caption).disabled(link.atlasBusy)
                    }
                }
                if AtlasStore.installed(.routing) {
                    Text("Motor de rutas (iPhone) · " + AtlasStore.size(.routing)).font(.caption)
                    Button("Eliminar grafo de rutas",role:.destructive) { removeRaster = .routing }
                        .font(.caption).disabled(link.atlasBusy || link.guideBusy)
                }
                if link.atlasBusy { ProgressView() }
            }

        }.padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        .alert("¿Eliminar capa?", isPresented: Binding(get: { removeRaster != nil }, set: { if !$0 { removeRaster = nil } })) {
            Button("Eliminar", role: .destructive) { if let item = removeRaster { link.removeLocalAtlas(item) }; removeRaster = nil }
            Button("Cancelar", role: .cancel) { removeRaster = nil }
        }
        .alert("¿Cancelar y liberar descarga parcial?", isPresented: $confirmCancel) {
            Button("Cancelar envío", role: .destructive) { sender.cancel() }
            Button("Continuar", role: .cancel) {}
        } message: { Text("Se eliminan los bloques parciales cuando el reloj reciba la orden. No se elimina el mapa instalado.") }
    }
}



