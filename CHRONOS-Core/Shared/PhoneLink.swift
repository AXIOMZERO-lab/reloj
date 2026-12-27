import Foundation
import Combine
import WatchConnectivity

final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var status = "Iniciando conexión…"
    @Published private(set) var reachable = false
    @Published private(set) var lastReply = "Sin respuesta"
    @Published private(set) var log: [String] = []
    private let session: WCSession? = WCSession.isSupported() ? .default : nil

    override init() {
        super.init()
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
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        updateStatus(session)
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
