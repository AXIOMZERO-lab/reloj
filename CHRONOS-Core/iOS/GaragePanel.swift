import SwiftUI
import Foundation

struct ServiceRecord: Codable, Identifiable {
    var id = UUID()
    var name: String
    var interval: Double
    var at: Double // AXIORVAN kilometers at completion
    var date: Date
}
struct MaintenanceEvent: Codable, Identifiable {
    var id = UUID()
    let name: String
    let date: Date
    let odometer: Double?
    let trackedKm: Double
}
struct FuelRecord: Codable, Identifiable {
    var id = UUID()
    var liters: Double
    var cost: Double
    var date: Date
    var odometer: Double?
}
final class GarageStore: ObservableObject {
    struct State: Codable {
        var vehicle = "TVS Apache RTR 160 4V"
        var baseline: Double?
        var recordedAtCalibration: Double = 0
        var services: [ServiceRecord] = []
        var fuel: [FuelRecord] = []
        var maintenanceHistory: [MaintenanceEvent]? = nil
    }
    private let key = "orvex.garage.v1"
    @Published private(set) var state: State
    init() {
        state = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }
    var vehicle: String { state.vehicle }
    var services: [ServiceRecord] { state.services }
    var fuel: [FuelRecord] { state.fuel }
    var maintenanceHistory: [MaintenanceEvent] { state.maintenanceHistory ?? [] }
    func odometer(_ total: Double) -> Double? { state.baseline.map { $0 + total - state.recordedAtCalibration } }
    func remaining(_ service: ServiceRecord, total: Double) -> Double { service.interval - (total - service.at) }
    private func update(_ next: State) {
        guard let data = try? JSONEncoder().encode(next) else { return }
        UserDefaults.standard.set(data, forKey: key); state = next
    }
    func calibrate(_ name: String, odometer: Double, total: Double) {
        guard odometer.isFinite, odometer >= 0 else { return }
        var next = state; next.vehicle = name.isEmpty ? state.vehicle : name
        next.baseline = odometer; next.recordedAtCalibration = total; update(next)
    }
    func addService(name: String, interval: Double, kmSince: Double, total: Double) {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, interval.isFinite, interval > 0,
              kmSince.isFinite, kmSince >= 0 else { return }
        var next = state
        next.services.append(ServiceRecord(name: name, interval: interval, at: total - kmSince, date: Date()))
        update(next)
    }
    func complete(_ id: UUID, total: Double) {
        var next = state
        guard let i = next.services.firstIndex(where: { $0.id == id }) else { return }
        let event=MaintenanceEvent(name:next.services[i].name,date:Date(),odometer:odometer(total),trackedKm:total)
        next.maintenanceHistory=(next.maintenanceHistory ?? []) + [event]
        next.services[i].at = total; next.services[i].date = event.date; update(next)
    }
    func removeMaintenanceEvent(_ id: UUID) { var next=state; next.maintenanceHistory?.removeAll { $0.id == id }; update(next) }
    func removeService(_ id: UUID) { var next = state; next.services.removeAll { $0.id == id }; update(next) }
    func addFuel(liters: Double, cost: Double, total: Double) {
        guard liters.isFinite, liters > 0, cost.isFinite, cost >= 0 else { return }
        var next = state; next.fuel.insert(FuelRecord(liters: liters, cost: cost, date: Date(), odometer: odometer(total)), at: 0); update(next)
    }
    func removeFuel(_ id: UUID) { var next = state; next.fuel.removeAll { $0.id == id }; update(next) }
}

struct GaragePanel: View {
    @ObservedObject var store: GarageStore
    let total: Double
    let accent: Color
    @State private var edit = false
    @State private var addService = false
    @State private var addFuel = false
    @State private var completeService: ServiceRecord?
    @State private var removeService: ServiceRecord?
    @State private var removeEvent: MaintenanceEvent?
    @State private var name = ""
    @State private var value = ""
    @State private var interval = ""
    @State private var since = ""
    @State private var liters = ""
    @State private var cost = ""
    private func number(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Mi moto").font(.largeTitle.bold())
            VStack(alignment: .leading, spacing: 8) {
                Text(store.vehicle).font(.headline)
                Text(store.odometer(total).map { metric($0, decimals: 1) + " km" } ?? "Sin calibrar")
                    .font(.system(size: 38, weight: .heavy, design: .rounded)).foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.6)
                Button("Calibrar odómetro") {
                    name = store.vehicle; value = store.odometer(total).map { metric($0, decimals: 1) } ?? ""
                    edit = true
                }
                Text("Distancia GPS de AXIORVAN: " + metric(total, decimals: 1) + " km").font(.caption).foregroundStyle(.secondary)
            }.orvCard()
            HStack {
                Text("Mantenimiento").font(.headline)
                Spacer()
                Button { name = ""; interval = ""; since = "0"; addService = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }.accessibilityLabel("Añadir mantenimiento")
            }
            if store.services.isEmpty { Text("Añade aceite, filtro, cadena o llantas con su intervalo real.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(store.services) { service in
                let remaining = store.remaining(service, total: total)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(service.name).font(.headline)
                        Spacer()
                        Text(remaining <= 0 ? "Vencido" : remaining <= service.interval*0.15 ? "Próximo · " + metric(remaining) + " km" : metric(remaining) + " km").font(.subheadline.bold()).foregroundStyle(remaining <= service.interval*0.15 ? Color.orange : accent)
                    }
                    ProgressView(value: min(1, max(0, 1 - remaining / service.interval))).tint(remaining <= 0 ? .orange : accent)
                    HStack {
                        Text("Intervalo " + metric(service.interval) + " km").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Servicio hecho") { completeService = service }.font(.caption.bold())
                        Button(role: .destructive) { removeService = service } label: { Image(systemName: "trash").frame(width: 35, height: 35) }.buttonStyle(.plain)
                    }
                }.orvCard()
            }
            if !store.maintenanceHistory.isEmpty {
                Text("Historial de mantenimiento").font(.headline)
                ForEach(store.maintenanceHistory.reversed()) { event in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(event.name).font(.headline)
                            Text(event.date.formatted(date:.abbreviated,time:.omitted) + " · " + metric(event.odometer ?? event.trackedKm,decimals:1) + " km")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role:.destructive) { removeEvent=event } label: { Image(systemName:"trash").frame(width:44,height:44) }
                            .buttonStyle(.plain)
                    }.orvCard()
                }
            }
            HStack {
                Text("Combustible").font(.headline)
                Spacer()
                Button { liters = ""; cost = ""; addFuel = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }.accessibilityLabel("Registrar combustible")
            }
            let fuelSum = store.fuel.reduce(0) { $0 + $1.cost }
            let litersSum = store.fuel.reduce(0) { $0 + $1.liters }
            HStack {
                VStack(alignment: .leading) {
                    Text("Gasto COP").font(.caption).foregroundStyle(.secondary)
                    Text("$" + metric(fuelSum)).font(.title3.bold())
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("Litros").font(.caption).foregroundStyle(.secondary)
                    Text(metric(litersSum, decimals: 1)).font(.title3.bold())
                }
            }.orvCard()
            ForEach(store.fuel) { record in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        Text(metric(record.liters, decimals: 1) + " L · $" + metric(record.cost)).font(.headline)
                    }
                    Spacer()
                    Button(role: .destructive) { store.removeFuel(record.id) } label: { Image(systemName: "trash").frame(width: 44, height: 44) }.buttonStyle(.plain)
                }.orvCard()
            }
        }
        .sheet(isPresented: $edit) {
            NavigationStack {
                Form { TextField("Motocicleta", text: $name); TextField("Odómetro real (km)", text: $value).keyboardType(.decimalPad) }
                    .navigationTitle("Calibración")
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Guardar") { if let km = number(value) { store.calibrate(name, odometer: km, total: total); edit = false } }.disabled(!(number(value).map { $0.isFinite && $0 >= 0 } ?? false))
                    } }
            }
        }
        .sheet(isPresented: $addService) {
            NavigationStack {
                Form {
                    TextField("Servicio", text: $name)
                    Menu("Elegir servicio") {
                        ForEach(["Aceite","Filtro de aire","Cadena","Llantas","Frenos","Bujía"],id:\.self) { item in Button(item) { name=item } }
                    }
                    TextField("Intervalo (km)", text: $interval).keyboardType(.decimalPad)
                    TextField("Km desde el último servicio", text: $since).keyboardType(.decimalPad)
                }.navigationTitle("Mantenimiento")
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Guardar") {
                            if let n = number(interval), let age = number(since) { store.addService(name: name, interval: n, kmSince: age, total: total); addService = false }
                        }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !(number(interval).map { $0.isFinite && $0 > 0 } ?? false) || !(number(since).map { $0.isFinite && $0 >= 0 } ?? false))
                    } }
            }
        }
        .sheet(isPresented: $addFuel) {
            NavigationStack {
                Form { TextField("Litros", text: $liters).keyboardType(.decimalPad); TextField("Costo COP", text: $cost).keyboardType(.decimalPad) }
                    .navigationTitle("Combustible")
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Guardar") { if let l = number(liters), let c = number(cost) { store.addFuel(liters: l, cost: c, total: total); addFuel = false } }
                            .disabled(!(number(liters).map { $0.isFinite && $0 > 0 } ?? false) || !(number(cost).map { $0.isFinite && $0 >= 0 } ?? false))
                    } }
            }
        }
        .alert("¿Registrar servicio realizado?", isPresented: Binding(get: { completeService != nil }, set: { if !$0 { completeService = nil } })) {
            Button("Registrar") { if let item = completeService { store.complete(item.id, total: total) }; completeService = nil }
            Button("Cancelar", role: .cancel) { completeService = nil }
        } message: { Text("Reinicia el intervalo de este servicio.") }
        .alert("¿Eliminar registro?", isPresented: Binding(get: { removeEvent != nil }, set: { if !$0 { removeEvent = nil } })) {
            Button("Eliminar", role:.destructive) { if let event=removeEvent { store.removeMaintenanceEvent(event.id) }; removeEvent=nil }
            Button("Cancelar",role:.cancel) { removeEvent=nil }
        }
        .alert("¿Eliminar mantenimiento?", isPresented: Binding(get: { removeService != nil }, set: { if !$0 { removeService = nil } })) {
            Button("Eliminar", role: .destructive) { if let item = removeService { store.removeService(item.id) }; removeService = nil }
            Button("Cancelar", role: .cancel) { removeService = nil }
        }
    }
}

