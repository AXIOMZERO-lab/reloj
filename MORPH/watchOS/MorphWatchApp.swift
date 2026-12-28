import SwiftUI
import WatchKit
import CoreLocation
import Combine

final class MorphSensors: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var heading: Double?
    @Published private(set) var altitude: Double?
    @Published private(set) var status = "Sensores desactivados"
    private let manager = CLLocationManager()
    private var active = false
    private var locationDate: Date?
    private var headingDate: Date?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
        manager.headingFilter = 5
    }

    func setActive(_ value: Bool) {
        active = value
        if value {
            if manager.authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()
            }
            updatePermission()
        } else {
            manager.stopUpdatingLocation()
            manager.stopUpdatingHeading()
            heading = nil; altitude = nil
            headingDate = nil; locationDate = nil
            status = "Sensores desactivados"
        }
    }

    private func updatePermission() {
        guard active else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            status = "Buscando datos de ubicación"
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        case .denied, .restricted:
            manager.stopUpdatingLocation(); manager.stopUpdatingHeading()
            heading = nil; altitude = nil
            status = "Permiso GPS no concedido"
        default: status = "Permiso GPS pendiente"
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { updatePermission() }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active, let fix = locations.last, fix.verticalAccuracy >= 0, fix.verticalAccuracy <= 50,
              fix.altitude.isFinite, abs(fix.timestamp.timeIntervalSinceNow) < 20 else { return }
        altitude = fix.altitude
        locationDate = fix.timestamp
        status = "Altitud GPS · aproximada"
    }
    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard active, (0...30).contains(newHeading.headingAccuracy), newHeading.magneticHeading.isFinite else { return }
        heading = newHeading.magneticHeading
        headingDate = Date()
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .denied { updatePermission() }
    }
    func freshAltitude(at date: Date) -> Double? {
        guard let locationDate, abs(date.timeIntervalSince(locationDate)) <= 45 else { return nil }
        return altitude
    }
    func freshHeading(at date: Date) -> Double? {
        guard let headingDate, abs(date.timeIntervalSince(headingDate)) <= 30 else { return nil }
        return heading
    }
}

@main
struct MorphWatchApp: App {
    @StateObject private var link = MorphLink()
    @StateObject private var sensors = MorphSensors()
    var body: some Scene {
        WindowGroup {
            MorphWatchView(link: link, sensors: sensors).preferredColorScheme(.dark)
        }
    }
}

struct MorphWatchView: View {
    @ObservedObject var link: MorphLink
    @ObservedObject var sensors: MorphSensors
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var reduced
    @AppStorage("morph.sensors.enabled") private var enabled = false
    @State private var crown = 0.0
    @State private var settings = false

    private var battery: Double? {
        let value = Double(WKInterfaceDevice.current().batteryLevel)
        return (0...1).contains(value) ? value : nil
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(link.preferences.style.label.uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(link.preferences.palette.primary)
                Spacer()
                Button { settings = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 15, weight: .medium))
                        .frame(width: 30, height: 25)
                }.buttonStyle(.plain).accessibilityLabel("Diseños y ajustes")
            }.padding(.horizontal, 6)
                .opacity(reduced ? 0.45 : 1)
            TimelineView(.periodic(from: .now, by: reduced ? 60 : 1)) { timeline in
                MorphFace(preferences: link.preferences, date: timeline.date, reduced: reduced,
                          battery: battery, altitude: sensors.freshAltitude(at: timeline.date), heading: sensors.freshHeading(at: timeline.date))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 5) {
                ForEach(FaceStyle.allCases) { style in
                    Button { link.update { $0.style = style } } label: {
                        Circle().fill(style == link.preferences.style ? link.preferences.palette.primary : Color.gray.opacity(0.55))
                            .frame(width: 6, height: 6).frame(width: 22, height: 19)
                    }.buttonStyle(.plain).accessibilityLabel(style.label)
                }
            }.opacity(reduced ? 0.3 : 1)
        }
        .background(Color.black)
        .focusable(true)
        .digitalCrownRotation($crown, from: 0, through: Double(FaceStyle.allCases.count - 1), by: 1, sensitivity: .low, isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, value in
            let i = min(FaceStyle.allCases.count - 1, max(0, Int(value.rounded())))
            if link.preferences.style != FaceStyle.allCases[i] { link.update { $0.style = FaceStyle.allCases[i] } }
        }
        .onChange(of: link.preferences.style) { _, style in
            crown = Double(FaceStyle.allCases.firstIndex(of: style) ?? 0)
        }
        .onAppear {
            WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
            crown = Double(FaceStyle.allCases.firstIndex(of: link.preferences.style) ?? 0)
            sensors.setActive(enabled && phase == .active && !reduced)
        }
        .onChange(of: phase) { _, next in
            sensors.setActive(enabled && next == .active && !reduced)
        }
        .onChange(of: reduced) { _, value in
            sensors.setActive(enabled && phase == .active && !value)
        }
        .onChange(of: enabled) { _, value in sensors.setActive(value && phase == .active && !reduced) }
        .onDisappear { sensors.setActive(false); WKInterfaceDevice.current().isBatteryMonitoringEnabled = false }
        .sheet(isPresented: $settings) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("MORPH").font(.headline)
                    Picker("Carátula", selection: Binding(get: { link.preferences.style }, set: { value in link.update { $0.style = value } })) {
                        ForEach(FaceStyle.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Paleta", selection: Binding(get: { link.preferences.palette }, set: { value in link.update { $0.palette = value } })) {
                        ForEach(FacePalette.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Segundos", isOn: Binding(get: { link.preferences.showSeconds }, set: { value in link.update { $0.showSeconds = value } }))
                    Toggle("Hora 24 h", isOn: Binding(get: { link.preferences.use24Hour }, set: { value in link.update { $0.use24Hour = value } }))
                    Toggle("GPS y brújula", isOn: $enabled)
                    Text(sensors.status).font(.caption2).foregroundStyle(.secondary)
                    Text("Brújula magnética · altitud GPS. Sensores solo cuando la app está activa.").font(.caption2).foregroundStyle(.secondary)
                    Button("Sincronizar") { link.sync() }
                    Text(link.status).font(.caption2).foregroundStyle(.secondary)
                    Button("Cerrar") { settings = false }
                }.padding(.horizontal, 3)
            }
            .tint(link.preferences.palette.primary)
        }
    }
}
