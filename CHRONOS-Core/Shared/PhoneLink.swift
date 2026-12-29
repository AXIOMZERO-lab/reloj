import Foundation
import Combine
import WatchConnectivity

final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var status = "Iniciando conexión…"
    @Published private(set) var reachable = false
    @Published private(set) var lastReply = "Sin respuesta"
    @Published private(set) var log: [String] = []
    @Published private(set) var trips: [TripSummary] = []
    @Published private(set) var routeRevision = 0
    @Published private(set) var guide = AtlasGuide.read()
    @Published private(set) var guideStatus = ""
    @Published private(set) var guideBusy = false
    private let routeAckKey = "chronos.routes.ack.v1"
    private var routeAcknowledged = Set(UserDefaults.standard.stringArray(forKey: "chronos.routes.ack.v1") ?? [])
    @Published private(set) var syncStatus = "Sin sesiones"
    @Published private(set) var atlasStatus = AtlasStore.installed ? "Mapa local disponible" : "Sin mapa local"
    @Published private(set) var atlasRevision = 0
    @Published private(set) var atlasBusy = false
    @Published private(set) var atlasHasPartial = false
    @Published private(set) var totals = RideTotals()
    @Published private(set) var watchTotals: RideTotals?
    var totalDistance: Double { max(totals.meters, watchTotals?.meters ?? 0) }
    var totalTrips: Int { max(totals.count, watchTotals?.count ?? 0) }
    var totalTime: Double { max(totals.seconds, watchTotals?.seconds ?? 0) }
    private let historyKey = "chronos.history.v2"
    private var historyFile: URL { RouteArchive.directory.deletingLastPathComponent().appendingPathComponent("RideHistory.json") }
    private func storeHistory(_ data: Data) -> Bool {
        do {
            try FileManager.default.createDirectory(at: historyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: historyFile, options: .atomic)
            UserDefaults.standard.removeObject(forKey: historyKey)
            UserDefaults.standard.removeObject(forKey: tripsKey)
            return true
        } catch { return false }
    }
    private let tripsKey = "chronos.trips.v1"
    private let watchTotalsKey = "chronos.totals.watch.v1"
    private let ackKey = "chronos.trips.ack.v1"
    private var acknowledged = Set(UserDefaults.standard.stringArray(forKey: "chronos.trips.ack.v1") ?? [])
    private var deletion = TripDeletion(
        deleted: UserDefaults.standard.stringArray(forKey: "chronos.trips.deleted.v1") ?? [],
        pending: UserDefaults.standard.stringArray(forKey: "chronos.trips.deletePending.v1") ?? [])
    #if os(iOS)
    let atlasSender = AtlasSender()
    private var routeWork: Task<Void, Never>?
    #endif
    private let session: WCSession? = WCSession.isSupported() ? .default : nil

    override init() {
        super.init()
        AtlasStore.cleanInterruptedImports()
        #if os(watchOS)
        AtlasReceiver.recover()
        atlasHasPartial = AtlasReceiver.hasPartial
        #endif
        let defaults = UserDefaults.standard
        if let data = (try? Data(contentsOf: historyFile)) ?? defaults.data(forKey: historyKey), let history = try? JSONDecoder().decode(RideHistory.self, from: data) {
            trips = history.trips.filter { deletion.permits($0.id) }
            totals = history.totals
            if trips.count != history.trips.count || !FileManager.default.fileExists(atPath: historyFile.path) { persistTrips() }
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

    @discardableResult func saveTrip(_ trip: TripSummary) -> Bool { saveBatch([trip]) }

    // Commit the entire batch once, then acknowledge. No duplicate odometer increments.
    private func saveBatch(_ incoming: [TripSummary]) -> Bool {
        var known = Set(trips.map(\.id))
        var nextTrips = trips
        var nextTotals = totals
        for trip in incoming where deletion.permits(trip.id) && known.insert(trip.id).inserted {
            nextTrips.append(trip)
            nextTotals.add(trip)
        }
        guard nextTrips.count != trips.count else { return true }
        nextTrips.sort { $0.date > $1.date }
        guard let data = try? JSONEncoder().encode(RideHistory(trips: nextTrips, totals: nextTotals)) else {
            syncStatus = "No se pudo guardar el viaje; conservado para reintentar"
            return false
        }
        guard storeHistory(data) else { syncStatus = "No se pudo guardar el viaje"; return false }
        trips = nextTrips; totals = nextTotals
        #if os(watchOS)
        publishOdometer()
        #endif
        return true
    }

    private func persistTrips() {
        if let data = try? JSONEncoder().encode(RideHistory(trips: trips, totals: totals)) {
            if !storeHistory(data) { syncStatus = "No se pudo guardar la bitácora" }
        }
    }

    private func persistDeletion() {
        UserDefaults.standard.set(Array(deletion.deleted), forKey: "chronos.trips.deleted.v1")
        UserDefaults.standard.set(Array(deletion.pending), forKey: "chronos.trips.deletePending.v1")
        for id in deletion.deleted.compactMap({ UUID(uuidString: $0) }) { RouteArchive.remove(id) }
        routeRevision += 1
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
        syncRoutes()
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
    private func syncRoutes() {
        guard let session, session.activationState == .activated,
              !session.outstandingFileTransfers.contains(where: { $0.file.metadata?["kind"] as? String == "rideRoute" }) else { return }
        guard let trip = trips.first(where: { acknowledged.contains($0.id.uuidString) &&
            !routeAcknowledged.contains($0.id.uuidString) && RouteArchive.exists($0.id) }) else { return }
        session.transferFile(RouteArchive.url(trip.id), metadata: ["kind": "rideRoute", "id": trip.id.uuidString])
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
        #if os(iOS)
        if kind == "guideAck", let id = userInfo["id"] as? String {
            onMain { if self.guide?.id.uuidString == id { self.guideStatus = "Ruta disponible en el reloj" } }
            return
        }
        if kind == "atlasBlockAck" {
            onMain { self.atlasSender.acknowledge(userInfo) }
            return
        }
        #else
        if kind == "atlasBlockCancel", let id = userInfo["id"] as? String {
            AtlasReceiver.cancel(id)
            let partial = AtlasReceiver.hasPartial
            onMain { self.atlasBusy = false; self.atlasHasPartial = partial; self.atlasStatus = "Transferencia cancelada" }
            return
        }
        #endif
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
            guard self.saveBatch(incoming) else { return }
            self.syncStatus = "Sesiones recibidas"
            let ids = incoming.map { $0.id.uuidString }
            if session.activationState == .activated { session.transferUserInfo(["kind": "tripAck", "ids": ids]) }
        }
        #else
        if kind == "routeAck", let id = userInfo["id"] as? String {
            onMain {
                self.routeAcknowledged.insert(id)
                UserDefaults.standard.set(Array(self.routeAcknowledged), forKey: self.routeAckKey)
                self.syncRoutes()
            }
            return
        }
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

    func clearGuide() {
        guard !guideBusy, session?.outstandingFileTransfers.contains(where: { $0.file.metadata?["kind"] as? String == "atlasGuide" }) != true else { return }
        do { try AtlasGuide.remove(); guide = nil; guideStatus = "" }
        catch { guideStatus = error.localizedDescription }
    }

    func removeLocalAtlas(_ package: AtlasPackage = .roads) {
        guard !guideBusy else { return }
        #if os(iOS)
        guard atlasSender.plan == nil else { atlasStatus = "Cancela o termina el envío primero"; return }
        #else
        guard !AtlasReceiver.hasPartial else { atlasStatus = "Cancela la transferencia desde el iPhone"; return }
        #endif
        guard !atlasBusy, session?.outstandingFileTransfers.isEmpty != false else {
            atlasStatus = "Espera a que termine la transferencia"; return
        }
        atlasBusy = true
        atlasStatus = "Liberando espacio…"
        DispatchQueue.global(qos: .utility).async {
            do {
                try AtlasStore.remove(package)
                self.onMain {
                    self.atlasRevision += 1
                    self.atlasBusy = false
                    self.atlasStatus = package.title + " · eliminado"
                }
            } catch {
                self.onMain { self.atlasBusy = false; self.atlasStatus = error.localizedDescription }
            }
        }
    }

    #if os(iOS)
    func planGuide(from:AtlasRouter.Coordinate,to:AtlasRouter.Coordinate,preference:RoutePreference,name:String) {
        guard !guideBusy,!atlasBusy,session?.outstandingFileTransfers.contains(where:{$0.file.metadata?["kind"] as? String=="atlasGuide"}) != true else{return}
        guideBusy=true;guideStatus="Calculando ruta local…"
        routeWork=Task { @MainActor in
            let work=Task.detached(priority:.userInitiated) { try AtlasRouter.calculate(from:from,to:to,preference:preference,name:name) }
            do {
                let route=try await withTaskCancellationHandler(operation:{try await work.value},onCancel:{work.cancel()})
                try Task.checkCancellation()
                try route.save()
                self.guide=route;self.guideStatus="Ruta calculada"
            } catch is CancellationError { self.guideStatus="Cálculo cancelado" }
            catch { self.guideStatus=error.localizedDescription }
            self.guideBusy=false;self.routeWork=nil
        }
    }
    func cancelRouteCalculation() { routeWork?.cancel() }
    func importGuide(_ url: URL) {
        guard !guideBusy, !atlasBusy, session?.outstandingFileTransfers.contains(where: { $0.file.metadata?["kind"] as? String == "atlasGuide" }) != true else { return }
        guideBusy = true; guideStatus = "Importando GPX…"
        DispatchQueue.global(qos: .utility).async {
            let scoped=url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let value=try AtlasGuide.importGPX(url)
                try value.save()
                self.onMain { self.guide=value; self.guideBusy=false; self.guideStatus="Ruta importada" }
            } catch { self.onMain { self.guideBusy=false; self.guideStatus="GPX inválido o demasiado grande" } }
        }
    }
    func sendGuide() {
        guard !guideBusy, let guide, let session, session.activationState == .activated, session.isPaired,
              session.isWatchAppInstalled, session.outstandingFileTransfers.isEmpty, atlasSender.plan == nil else { guideStatus="Espera la conexión y el fin de otras transferencias"; return }
        session.transferFile(AtlasGuide.file, metadata:["kind":"atlasGuide","id":guide.id.uuidString])
        guideStatus="Ruta en cola"
    }
    func importAtlas(_ url: URL) {
        guard let package = AtlasPackage.from(filename: url.lastPathComponent) else { atlasStatus = "Formato o nombre de mapa no reconocido"; return }
        guard atlasSender.plan == nil, !atlasBusy, !guideBusy, session?.outstandingFileTransfers.isEmpty != false else { return }
        atlasBusy = true
        atlasStatus = "Validando e importando…"
        DispatchQueue.global(qos: .utility).async {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try AtlasStore.install(url, package: package)
                self.onMain {
                    self.atlasRevision += 1
                    self.atlasBusy = false
                    self.atlasStatus = package.title + " · " + AtlasStore.size(package)
                }
            } catch { self.onMain { self.atlasBusy = false; self.atlasStatus = error.localizedDescription } }
        }
    }

    func sendAtlas(_ package: AtlasPackage = .roads) {
        guard !atlasBusy, package != .routing else { return }
        atlasSender.start(package)
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        if fileTransfer.file.metadata?["kind"] as? String == "atlasGuide" {
            if error != nil { onMain { self.guideStatus="Error de envío; vuelve a enviar" } }
            return
        }
        onMain { self.atlasSender.finished(fileTransfer, error: error) }
    }
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?["kind"] as? String == "rideRoute",
              let raw = file.metadata?["id"] as? String, let id = UUID(uuidString: raw) else { return }
        do {
            // WCSession owns this temporary URL; copy it before the delegate returns.
            try RouteArchive.receive(file.fileURL, id: id)
            onMain {
                if !self.deletion.permits(id) { RouteArchive.remove(id) }
                self.routeRevision += 1
                if session.activationState == .activated { session.transferUserInfo(["kind": "routeAck", "id": raw]) }
            }
        } catch { onMain { self.syncStatus = "Ruta pendiente de sincronizar" } }
    }
    #else
    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard fileTransfer.file.metadata?["kind"] as? String == "rideRoute" else { return }
        onMain {
            if error != nil { self.syncStatus = "Ruta pendiente de sincronizar" }
            else if let id = fileTransfer.file.metadata?["id"] as? String, self.routeAcknowledged.contains(id) { self.syncRoutes() }
        }
    }
    func clearPartialAtlas() {
        guard !atlasBusy else { return }
        if let id = AtlasReceiver.cancelCurrent() {
            if let session, session.activationState == .activated {
                session.transferUserInfo(["kind":"atlasBlockAck", "id":id, "next":0, "error":"Descarga eliminada en el reloj; cancela el envío y comienza uno nuevo"])
            }
            atlasStatus = "Descarga parcial eliminada"
            atlasHasPartial = false
            atlasRevision += 1
        }
    }
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        if file.metadata?["kind"] as? String == "atlasGuide" {
            do {
                let value=try AtlasGuide.receive(file.fileURL)
                onMain { self.guide=value; self.guideStatus="Ruta recibida" }
                session.transferUserInfo(["kind":"guideAck","id":value.id.uuidString])
            } catch { onMain { self.guideStatus="Ruta inválida" } }
            return
        }
        guard file.metadata?["kind"] as? String == "atlasBlock",
              let data = file.metadata?["block"] as? Data,
              let block = try? JSONDecoder().decode(AtlasBlock.self, from: data) else { return }
        onMain { self.atlasBusy = true; self.atlasStatus = "Verificando bloque…" }
        var ack: [String: Any] = ["kind": "atlasBlockAck", "id": block.id, "index": block.index, "next": 0]
        let status: String
        var success = false
        do {
            let state = try AtlasReceiver.accept(block, url: file.fileURL)
            ack["next"] = state.next
            ack["installed"] = state.complete
            success = state.complete
            status = state.complete ? block.target.title + " · " + AtlasStore.size(block.target) :
                "Recibido " + String(Int(Double(state.committed) / Double(state.total) * 100)) + "%"
        } catch {
            ack["next"] = AtlasReceiver.cursor(block.id)
            ack["error"] = error.localizedDescription
            status = "Envío pausado: " + error.localizedDescription
        }
        if session.activationState == .activated {
            session.transferUserInfo(ack)
            if session.isReachable { session.sendMessage(ack, replyHandler: nil, errorHandler: nil) }
        }
        let partial = AtlasReceiver.hasPartial
        onMain {
            self.atlasStatus = status
            self.atlasBusy = false
            self.atlasHasPartial = partial
            if success { self.atlasRevision += 1 }
        }
    }
    #endif

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        #if os(iOS)
        if message["kind"] as? String == "atlasBlockAck" {
            onMain { self.atlasSender.acknowledge(message) }
        }
        #endif
    }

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
            onMain {
                self.receiveOdometer(session.receivedApplicationContext)
                self.atlasSender.activate(session)
            }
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
        if session.activationState == .activated { onMain { self.atlasSender.activate(session) } }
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



