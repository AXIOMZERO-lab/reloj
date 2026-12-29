import Foundation
import Combine
import WatchConnectivity

final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var status = "Iniciando conexión…"
    @Published private(set) var reachable = false
    @Published private(set) var lastReply = "Sin respuesta"
    @Published private(set) var log: [String] = []
    @Published private(set) var trips: [TripSummary] = []
    @Published private(set) var syncStatus = "Sin sesiones"
    @Published private(set) var atlasStatus = AtlasStore.installed ? "Mapa local disponible" : "Sin mapa local"
    @Published private(set) var atlasRevision = 0
    @Published private(set) var atlasBusy = false
    @Published private(set) var totals = RideTotals()
    @Published private(set) var watchTotals: RideTotals?
    var totalDistance: Double { max(totals.meters, watchTotals?.meters ?? 0) }
    var totalTrips: Int { max(totals.count, watchTotals?.count ?? 0) }
    var totalTime: Double { max(totals.seconds, watchTotals?.seconds ?? 0) }
    private let historyKey = "chronos.history.v2"
    private let tripsKey = "chronos.trips.v1"
    private let watchTotalsKey = "chronos.totals.watch.v1"
    private let ackKey = "chronos.trips.ack.v1"
    private var acknowledged = Set(UserDefaults.standard.stringArray(forKey: "chronos.trips.ack.v1") ?? [])
    private var deletion = TripDeletion(
        deleted: UserDefaults.standard.stringArray(forKey: "chronos.trips.deleted.v1") ?? [],
        pending: UserDefaults.standard.stringArray(forKey: "chronos.trips.deletePending.v1") ?? [])
    private let session: WCSession? = WCSession.isSupported() ? .default : nil

    override init() {
        super.init()
        AtlasStore.cleanInterruptedImports()
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: historyKey), let history = try? JSONDecoder().decode(RideHistory.self, from: data) {
            trips = history.trips.filter { deletion.permits($0.id) }
            totals = history.totals
            if trips.count != history.trips.count { persistTrips() }
        } else if let data = defaults.data(forKey: tripsKey), let saved = try? JSONDecoder().decode([TripSummary].self, from: data) {
            trips = saved.filter { deletion.permits($0.id) }
            totals = RideTotals.from(trips)
            persistTrips()
        }
        #if os(iOS)
        if let data = defaults.data(forKey: watchTotalsKey) {
            watchTotals = try? JSONDecoder().decode(RideTotals.self, from: data)
        }
        #endif
        guard let session else {
            status = "WatchConnectivity no disponible"
            return
        }
        session.delegate = self
        session.activate()
    }

    private func onMain(_ work: @escaping () -> Void) {
        DispatchQueue.main.async(execute: work)
    }

    private func updateStatus(_ session: WCSession) {
        let active = session.activationState == .activated
        let reachable = active && session.isReachable
        #if os(iOS)
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        #endif
        onMain {
            self.reachable = reachable
            if !active {
                self.status = "Sesión no activada"
            } else {
                #if os(iOS)
                self.status = !paired ? "Reloj no emparejado" : !installed ? "App del reloj no instalada" : reachable ? "Reloj disponible" : "Reloj no disponible ahora"
                #else
                self.status = reachable ? "iPhone disponible" : "iPhone no disponible ahora"
                #endif
            }
        }
    }

    func saveTrip(_ trip: TripSummary) {
        guard deletion.permits(trip.id), !trips.contains(where: { $0.id == trip.id }) else { return }
        trips.insert(trip, at: 0)
        trips.sort { $0.date > $1.date }
        totals.add(trip)
        persistTrips()
        #if os(watchOS)
        publishOdometer()
        #endif
    }

    private func persistTrips() {
        if let data = try? JSONEncoder().encode(RideHistory(trips: trips, totals: totals)) {
            UserDefaults.standard.set(data, forKey: historyKey)
            UserDefaults.standard.removeObject(forKey: tripsKey)
        }
    }

    private func persistDeletion() {
        UserDefaults.standard.set(Array(deletion.deleted), forKey: "chronos.trips.deleted.v1")
        UserDefaults.standard.set(Array(deletion.pending), forKey: "chronos.trips.deletePending.v1")
        trips.removeAll { !deletion.permits($0.id) }
        // Acknowledgements for deleted trips are redundant with durable tombstones.
        acknowledged.subtract(deletion.deleted)
        UserDefaults.standard.set(Array(acknowledged), forKey: ackKey)
        persistTrips()
    }

    func deleteTrip(_ id: UUID) { deleteTrips([id]) }
    func deleteAllTrips() { deleteTrips(trips.map(\.id)) }

    private func deleteTrips(_ ids: [UUID]) {
        deletion.local(ids.map(\.uuidString))
        persistDeletion()
        syncDeletions()
    }

    func syncDeletions() {
        guard let session, session.activationState == .activated, !deletion.pending.isEmpty,
              !session.outstandingUserInfoTransfers.contains(where: { $0.userInfo["kind"] as? String == "deleteTrips" }) else { return }
        session.transferUserInfo(["kind": "deleteTrips", "ids": Array(deletion.pending.sorted().prefix(100))])
    }

    #if os(watchOS)
    private func publishOdometer() {
        guard let session, session.activationState == .activated,
              let data = try? JSONEncoder().encode(totals) else { return }
        if session.applicationContext["rideTotals"] as? Data != data {
            try? session.updateApplicationContext(["rideTotals": data])
        }
    }
    func syncTrips() {
        publishOdometer()
        syncDeletions()
        guard !trips.isEmpty else { syncStatus = "Sin sesiones"; return }
        guard let session, session.activationState == .activated else {
            syncStatus = "Guardadas en reloj"
            return
        }
        let pending = trips.filter { !acknowledged.contains($0.id.uuidString) }
        guard !pending.isEmpty else { syncStatus = "Guardadas en iPhone"; return }
        guard !session.outstandingUserInfoTransfers.contains(where: { $0.userInfo["kind"] as? String == "trips" }) else {
            syncStatus = "Envío en cola"; return
        }
        guard let data = try? JSONEncoder().encode(Array(pending.prefix(20))) else { return }
        session.transferUserInfo(["kind": "trips", "data": data])
        syncStatus = "Envío en cola"
    }
    #endif

    #if os(iOS)
    private func receiveOdometer(_ context: [String: Any]) {
        guard let data = context["rideTotals"] as? Data,
              let incoming = try? JSONDecoder().decode(RideTotals.self, from: data) else { return }
        watchTotals = incoming
        UserDefaults.standard.set(data, forKey: watchTotalsKey)
    }
    #endif
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        #if os(iOS)
        onMain { self.receiveOdometer(applicationContext) }
        #endif
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let kind = userInfo["kind"] as? String
        if kind == "atlasAck" {
            onMain { self.atlasStatus = userInfo["status"] as? String ?? "Respuesta del reloj"; self.atlasBusy = false }
            return
        }
        if kind == "deleteTrips", let ids = userInfo["ids"] as? [String] {
            onMain {
                self.deletion.remote(ids)
                self.persistDeletion()
                if session.activationState == .activated { session.transferUserInfo(["kind": "deleteAck", "ids": ids]) }
            }
            return
        }
        if kind == "deleteAck", let ids = userInfo["ids"] as? [String] {
            onMain {
                self.deletion.acknowledge(ids)
                self.persistDeletion()
                self.syncDeletions()
            }
            return
        }
        #if os(iOS)
        guard userInfo["kind"] as? String == "trips",
              let data = userInfo["data"] as? Data,
              let incoming = try? JSONDecoder().decode([TripSummary].self, from: data) else { return }
        onMain {
            incoming.forEach { self.saveTrip($0) }
            self.syncStatus = "Sesiones recibidas"
            let ids = incoming.map { $0.id.uuidString }
            if session.activationState == .activated { session.transferUserInfo(["kind": "tripAck", "ids": ids]) }
        }
        #else
        guard userInfo["kind"] as? String == "tripAck", let ids = userInfo["ids"] as? [String] else { return }
        onMain {
            self.acknowledged.formUnion(ids)
            UserDefaults.standard.set(Array(self.acknowledged), forKey: self.ackKey)
            self.syncTrips()
        }
        #endif
    }

    func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        if userInfoTransfer.userInfo["kind"] as? String == "deleteTrips" {
            onMain {
                if error == nil, let ids = userInfoTransfer.userInfo["ids"] as? [String],
                   ids.allSatisfy({ !self.deletion.pending.contains($0) }) { self.syncDeletions() }
            }
            return
        }
        guard userInfoTransfer.userInfo["kind"] as? String == "trips" else { return }
        #if os(watchOS)
        onMain {
            if error != nil { self.syncStatus = "Error de envío; vuelve a sincronizar" }
            else if let data = userInfoTransfer.userInfo["data"] as? Data,
                    let sent = try? JSONDecoder().decode([TripSummary].self, from: data),
                    sent.allSatisfy({ self.acknowledged.contains($0.id.uuidString) }) {
                self.syncTrips()
            } else { self.syncStatus = "Enviado; esperando confirmación" }
        }
        #endif
    }

    func removeLocalAtlas() {
        guard !atlasBusy, session?.outstandingFileTransfers.isEmpty != false else {
            atlasStatus = "Espera a que termine la transferencia"; return
        }
        atlasBusy = true
        atlasStatus = "Liberando espacio…"
        DispatchQueue.global(qos: .utility).async {
            do {
                try AtlasStore.remove()
                self.onMain {
                    self.atlasRevision += 1
                    self.atlasBusy = false
                    self.atlasStatus = "Mapa local eliminado"
                }
            } catch {
                self.onMain { self.atlasBusy = false; self.atlasStatus = error.localizedDescription }
            }
        }
    }

    #if os(iOS)
    func importAtlas(_ url: URL) {
        guard !atlasBusy, session?.outstandingFileTransfers.isEmpty != false else { return }
        atlasBusy = true
        atlasStatus = "Validando e importando…"
        DispatchQueue.global(qos: .utility).async {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try AtlasStore.install(url)
                self.onMain {
                    self.atlasRevision += 1
                    self.atlasBusy = false
                    self.atlasStatus = "Mapa importado · " + AtlasStore.size
                }
            } catch { self.onMain { self.atlasBusy = false; self.atlasStatus = error.localizedDescription } }
        }
    }

    func sendAtlas() {
        guard !atlasBusy, AtlasStore.installed else { return }
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            atlasStatus = "Conecta el reloj e instala CHRONOS"; return
        }
        guard !session.outstandingFileTransfers.contains(where: { $0.file.metadata?["kind"] as? String == "atlas" }) else {
            atlasStatus = "Transferencia pendiente"; return
        }
        atlasBusy = true
        atlasStatus = "Enviando mapa al reloj…"
        session.transferFile(AtlasStore.file, metadata: ["kind": "atlas"])
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard fileTransfer.file.metadata?["kind"] as? String == "atlas" else { return }
        onMain {
            self.atlasBusy = false
            if let error { self.atlasStatus = error.localizedDescription }
            else if self.atlasStatus == "Enviando mapa al reloj…" { self.atlasStatus = "Enviado; esperando validación del reloj" }
        }
    }
    #else
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?["kind"] as? String == "atlas" else { return }
        onMain { self.atlasBusy = true; self.atlasStatus = "Instalando mapa…" }
        let status: String
        var success = false
        do {
            try AtlasStore.install(file.fileURL)
            status = "Mapa instalado · " + AtlasStore.size
            success = true
        } catch { status = "Mapa rechazado: " + error.localizedDescription }
        onMain {
            self.atlasStatus = status
            self.atlasBusy = false
            if success { self.atlasRevision += 1 }
            if session.activationState == .activated { session.transferUserInfo(["kind":"atlasAck", "status":status]) }
        }
    }
    #endif

    func ping() {
        guard let session, session.activationState == .activated, session.isReachable else {
            lastReply = "iPhone no disponible"
            return
        }
        lastReply = "Enviando…"
        session.sendMessage(["kind": "ping"], replyHandler: { response in
            let reply = response["reply"] as? String ?? "Respuesta inesperada"
            self.onMain { self.lastReply = reply }
        }, errorHandler: { error in
            self.onMain { self.lastReply = error.localizedDescription }
        })
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let error {
            onMain { self.status = error.localizedDescription }
        } else {
            updateStatus(session)
            onMain { self.syncDeletions() }
            #if os(watchOS)
            onMain { self.syncTrips() }
            #else
            onMain { self.receiveOdometer(session.receivedApplicationContext) }
            #endif
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        updateStatus(session)
        onMain { self.syncDeletions() }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {
        updateStatus(session)
    }

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        updateStatus(session)
    }
    #endif

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["kind"] as? String == "ping" else {
            replyHandler(["reply": "Mensaje desconocido"])
            return
        }
        let time = Date().formatted(date: .omitted, time: .standard)
        replyHandler(["reply": "Pong · " + time])
        onMain {
            self.log.insert("Ping recibido · " + time, at: 0)
            if self.log.count > 30 { self.log.removeLast() }
        }
    }
}
