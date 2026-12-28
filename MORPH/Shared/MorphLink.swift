import Foundation
import Combine
import WatchConnectivity

final class MorphLink: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var preferences: FacePreferences
    @Published private(set) var status = "Conectando…"
    private let key = "morph.preferences.v1"
    private let session: WCSession? = WCSession.isSupported() ? .default : nil

    override init() {
        if let data = UserDefaults.standard.data(forKey: "morph.preferences.v1"),
           let saved = try? JSONDecoder().decode(FacePreferences.self, from: data) {
            preferences = saved
        } else { preferences = FacePreferences() }
        super.init()
        session?.delegate = self
        session?.activate()
    }

    func update(_ change: (inout FacePreferences) -> Void) {
        var new = preferences
        change(&new)
        guard new != preferences else { return }
        new.revision = max(Date().timeIntervalSince1970, preferences.revision + 0.001)
        save(new)
        sync()
    }

    private func save(_ value: FacePreferences) {
        preferences = value
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    private func receive(_ context: [String: Any]) {
        guard let data = context["morph"] as? Data,
              let value = try? JSONDecoder().decode(FacePreferences.self, from: data),
              value.revision.isFinite,
              value.newer(than: preferences) else { return }
        save(value)
        status = "Diseño recibido"
    }

    func sync() {
        guard let session, session.activationState == .activated else {
            status = "Guardado localmente"; return
        }
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        do {
            try session.updateApplicationContext(["morph": data])
            status = "Diseño guardado · listo para sincronizar"
        } catch { status = "Guardado localmente · sincronización pendiente" }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            if error != nil { self.status = "Guardado localmente"; return }
            self.receive(session.receivedApplicationContext)
            self.sync()
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async { self.receive(applicationContext) }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
