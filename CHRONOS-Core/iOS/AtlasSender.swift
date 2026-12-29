import Foundation
import Combine
import WatchConnectivity

// Main-queue controller; disk I/O/compression runs off the main queue.
final class AtlasSender: ObservableObject {
    @Published private(set) var plan: AtlasCheckpoint?
    @Published private(set) var fraction = 0.0
    @Published private(set) var status = "Sin transferencia"
    @Published private(set) var rate: Double = 0
    @Published private(set) var done = false
    private let key = "chronos.atlas.outgoing.v2"
    private let cancelKey = "chronos.atlas.cancelQueue.v2"
    private var session: WCSession?
    private var timer: Timer?
    private var preparing = false
    private var nextTry = Date.distantPast
    private var lastSample: (Date, Int64)?
    var confirmed: Int64 { plan?.committed ?? 0 }
    var total: Int64 { plan?.total ?? AtlasBlockDisk.size(AtlasStore.file) }
    var paused: Bool { plan?.paused == true }

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(AtlasCheckpoint.self, from: d), saved.valid,
           AtlasBlockDisk.size(AtlasStore.url(saved.target)) == saved.total {
            plan = saved
            fraction = Double(saved.committed) / Double(saved.total)
            status = saved.paused ? "Pausado · listo para reanudar" : "Recuperando transferencia…"
        }
    }
    deinit { timer?.invalidate() }
    private func persist() {
        if let plan, let data = try? JSONEncoder().encode(plan) { UserDefaults.standard.set(data, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }
    func activate(_ session: WCSession) {
        self.session = session
        // Retire old monolithic queued sends; new format uses resumable blocks.
        for transfer in session.outstandingFileTransfers {
            if transfer.file.metadata?["kind"] as? String == "atlas" {
                transfer.cancel()
            } else if let block = metadata(transfer), block.id != plan?.id {
                transfer.cancel()
                session.transferUserInfo(["kind":"atlasBlockCancel", "id":block.id])
            }
        }
        cleanStages()
        flushCancels()
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        }
        tick()
    }
    func start(_ package: AtlasPackage = .roads) {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            status = "Conecta el reloj e instala CHRONOS"; return
        }
        if plan == nil {
            let size = AtlasBlockDisk.size(AtlasStore.url(package))
            guard size > 0 && size <= AtlasBlock.maximumSize else { status = "Mapa no disponible"; return }
            plan = AtlasCheckpoint(id: UUID().uuidString, total: size, package: package)
            fraction = 0; done = false
        }
        guard var value = plan else { return }
        value.paused = false
        plan = value
        persist()
        lastSample = nil; rate = 0
        nextTry = .distantPast
        status = "Preparando bloques…"
        tick()
    }
    func pause() {
        guard var value = plan else { return }
        value.paused = true; plan = value; persist()
        status = "Pausa solicitada · terminando bloque actual"
        rate = 0; lastSample = nil
        tick()
    }
    func cancel() {
        guard let value = plan else { return }
        plan = nil; fraction = 0; rate = 0; done = false; lastSample = nil
        persist()
        for transfer in session?.outstandingFileTransfers ?? [] {
            if let block = metadata(transfer), block.id == value.id { transfer.cancel() }
        }
        var ids = UserDefaults.standard.stringArray(forKey: cancelKey) ?? []
        if !ids.contains(value.id) { ids.append(value.id) }
        UserDefaults.standard.set(ids, forKey: cancelKey)
        flushCancels()
        cleanStages()
        status = "Cancelado · limpieza al reconectar el reloj"
    }
    private func flushCancels() {
        guard let session, session.activationState == .activated else { return }
        let ids = UserDefaults.standard.stringArray(forKey: cancelKey) ?? []
        for id in ids { session.transferUserInfo(["kind": "atlasBlockCancel", "id": id]) }
        if !ids.isEmpty { UserDefaults.standard.removeObject(forKey: cancelKey) }
    }
    private func metadata(_ transfer: WCSessionFileTransfer) -> AtlasBlock? {
        guard transfer.file.metadata?["kind"] as? String == "atlasBlock",
              let data = transfer.file.metadata?["block"] as? Data else { return nil }
        return try? JSONDecoder().decode(AtlasBlock.self, from: data)
    }
    private func cleanStages() {
        let active = Set((session?.outstandingFileTransfers ?? []).compactMap { transfer -> String? in
            guard let block = metadata(transfer) else { return nil }
            return "out-" + block.id + "-" + String(block.index)
        })
        guard let urls = try? FileManager.default.contentsOfDirectory(at: AtlasBlockDisk.root, includingPropertiesForKeys: nil) else { return }
        for url in urls where url.lastPathComponent.hasPrefix("out-") && !active.contains(url.lastPathComponent) {
            if !preparing { AtlasBlockDisk.remove(url) }
        }
    }
    private func tick() {
        guard let value = plan, let session else { return }
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            status = "Esperando conexión con el reloj"; return
        }
        if let active = session.outstandingFileTransfers.first(where: { metadata($0)?.id == value.id }) {
            let f = min(1, max(0, active.progress.fractionCompleted))
            let block = metadata(active)
            let bytes = block?.index == value.next ? Double(block?.rawCount ?? 0) * f : 0
            fraction = min(0.999, (Double(value.committed) + bytes) / Double(value.total))
            status = value.paused ? "Pausa solicitada · bloque en curso" :
                (active.isTransferring ? "Transfiriendo bloque \(value.next + 1) de \(AtlasBlock.count(value.total))" : "En cola · esperando al reloj")
            return
        }
        fraction = min(0.999, Double(value.committed) / Double(value.total))
        if value.paused { status = "Pausado · \(value.next) bloques confirmados"; return }
        if preparing { return }
        if Date() < nextTry { return }
        guard !value.complete else { status = "Esperando confirmación de instalación"; return }
        // Do not overlap even a cancelled or obsolete file that the OS still owns.
        guard session.outstandingFileTransfers.isEmpty else { status = "Esperando limpieza de la cola"; return }
        preparing = true
        status = "Comprimiendo bloque \(value.next + 1)…"
        DispatchQueue.global(qos: .utility).async {
            do {
                try AtlasBlockDisk.prepare()
                guard AtlasBlockDisk.available() > Int64(AtlasBlock.bytes * 3) else { throw AtlasBlockError.space }
                let raw = try AtlasBlock.read(AtlasStore.url(value.target), index: value.next, total: value.total)
                let (data, compressed) = AtlasBlock.encode(raw)
                let block = AtlasBlock(id: value.id, total: value.total, index: value.next,
                                       rawCount: raw.count, digest: AtlasBlock.hash(raw), compressed: compressed, package: value.target)
                let url = AtlasBlockDisk.root.appendingPathComponent("out-" + value.id + "-" + String(value.next))
                try data.write(to: url, options: .atomic)
                AtlasBlockDisk.markExcluded(url)
                let payload = try JSONEncoder().encode(block)
                DispatchQueue.main.async {
                    self.preparing = false
                    guard let plan = self.plan, plan.id == value.id, plan.next == value.next, !plan.paused,
                          session.activationState == .activated else { AtlasBlockDisk.remove(url); return }
                    self.nextTry = Date().addingTimeInterval(45)
                    session.transferFile(url, metadata: ["kind":"atlasBlock", "block":payload])
                    self.status = "Bloque en cola"
                }
            } catch {
                DispatchQueue.main.async {
                    self.preparing = false
                    guard self.plan?.id == value.id else { self.cleanStages(); return }
                    self.cleanStages()
                    self.fail(error.localizedDescription)
                }
            }
        }
    }
    private func fail(_ message: String) {
        if var value = plan { value.paused = true; plan = value; persist() }
        rate = 0
        status = message + " · pulsa Reanudar"
    }
    func finished(_ transfer: WCSessionFileTransfer, error: Error?) {
        guard let block = metadata(transfer) else { return }
        cleanStages()
        guard let value = plan, block.id == value.id, block.index == value.next else { return }
        if let error {
            if !value.paused { fail(error.localizedDescription) }
        } else {
            nextTry = Date().addingTimeInterval(45)
            status = "Esperando confirmación del reloj"
        }
    }
    func acknowledge(_ info: [String: Any]) {
        guard let id = info["id"] as? String, var value = plan, value.id == id,
              let next = info["next"] as? Int, next >= 0, next <= AtlasBlock.count(value.total) else { return }
        if let error = info["error"] as? String, !error.isEmpty {
            if let index = info["index"] as? Int, index < value.next { return }
            value.next = min(value.next, next)
            plan = value; persist(); fail(error); return
        }
        guard next >= value.next else { return }
        if next == value.next { return }
        let oldBytes = value.committed
        value.next = next
        let now = Date()
        if let sample = lastSample, now.timeIntervalSince(sample.0) > 0 {
            rate = Double(value.committed - sample.1) / now.timeIntervalSince(sample.0)
        } else if value.committed > oldBytes { rate = 0 }
        lastSample = (now, value.committed)
        if info["installed"] as? Bool == true && value.complete {
            fraction = 1; done = true; plan = nil; rate = 0; persist()
            cleanStages()
            status = value.target.title + " · instalado en el reloj"
            return
        }
        // A receiver only acknowledges the final block after successful installation.
        if value.complete { fail("Instalación no confirmada"); return }
        plan = value; persist(); nextTry = .distantPast
        fraction = Double(value.committed) / Double(value.total)
        tick()
    }
}

