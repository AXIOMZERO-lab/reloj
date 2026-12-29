import Foundation
import Combine
import CoreLocation

final class MotoWeather: ObservableObject {
    struct Reading {
        let speed: Double
        let direction: Double
        let gust: Double
        let temperature: Double
        let precipitation: Double
        let date: Date
        let coordinate: CLLocation
    }
    private struct CachedReading: Codable {
        let speed: Double
        let direction: Double
        let gust: Double
        let temperature: Double
        let precipitation: Double
        let date: Date
        let latitude: Double
        let longitude: Double
        init(_ r: Reading) {
            speed = r.speed; direction = r.direction; gust = r.gust
            temperature = r.temperature; precipitation = r.precipitation; date = r.date
            latitude = r.coordinate.coordinate.latitude; longitude = r.coordinate.coordinate.longitude
        }
        var reading: Reading {
            Reading(speed: speed, direction: direction, gust: gust, temperature: temperature,
                    precipitation: precipitation, date: date, coordinate: CLLocation(latitude: latitude, longitude: longitude))
        }
    }
    private struct Response: Decodable {
        struct Current: Decodable {
            let time: Double
            let wind_speed_10m: Double
            let wind_direction_10m: Double
            let wind_gusts_10m: Double
            let temperature_2m: Double
            let precipitation: Double
        }
        let current: Current
    }

    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "chronos.weatherConsent")
    @Published private(set) var reading: Reading?
    @Published private(set) var status = "Meteorología desactivada"
    private var lastRequest = Date.distantPast
    private var task: Task<Void, Never>?
    private var generation = 0
    private var failures = 0
    private let cacheKey = "chronos.weather.lastReading.v1"

    init() {
        if enabled, let data = UserDefaults.standard.data(forKey: cacheKey),
           let cached = try? JSONDecoder().decode(CachedReading.self, from: data),
           MotoMath.fresh(cached.date, limit: 30 * 60) {
            reading = cached.reading
            status = "Última estimación guardada"
        } else {
            UserDefaults.standard.removeObject(forKey: cacheKey)
            status = enabled ? "Esperando GPS" : "Meteorología desactivada"
        }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: "chronos.weatherConsent")
        if !value {
            cancel()
            reading = nil
            UserDefaults.standard.removeObject(forKey: cacheKey)
            status = "Meteorología desactivada"
        } else {
            lastRequest = .distantPast
            failures = 0
            status = "Esperando GPS"
        }
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        if enabled && status == "Consultando clima" { status = "Consulta pausada" }
    }

    func validReading(for position: CLLocation?) -> Reading? {
        guard enabled, let position, let reading,
              MotoMath.fresh(reading.date, limit: 30 * 60),
              position.distance(from: reading.coordinate) <= 15000 else { return nil }
        return reading
    }

    func update(position: CLLocation?, force: Bool = false) {
        guard enabled else { return }
        if let reading, !MotoMath.fresh(reading.date, limit: 30 * 60) {
            self.reading = nil
            UserDefaults.standard.removeObject(forKey: cacheKey)
        }
        guard let position, position.horizontalAccuracy >= 0, position.horizontalAccuracy <= 100,
              MotoMath.fresh(position.timestamp, limit: 5), task == nil else { return }
        let valid = validReading(for: position)
        let retry = min(900.0, 60.0 * pow(2, Double(min(failures, 4))))
        let interval: TimeInterval = force ? 20 : valid == nil ? retry : 600
        guard Date().timeIntervalSince(lastRequest) >= interval else { return }
        // Deliberately reduce precision (~1 km); no device identifiers are sent.
        let lat = (position.coordinate.latitude * 100).rounded() / 100
        let lon = (position.coordinate.longitude * 100).rounded() / 100
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.open-meteo.com"
        components.path = "/v1/forecast"
        components.queryItems = [
            .init(name: "latitude", value: String(lat)), .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "wind_speed_10m,wind_direction_10m,wind_gusts_10m,temperature_2m,precipitation"),
            .init(name: "wind_speed_unit", value: "kmh"), .init(name: "timeformat", value: "unixtime"),
            .init(name: "timezone", value: "GMT")
        ]
        guard let url = components.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        lastRequest = Date()
        status = "Consultando clima"
        generation += 1
        let token = generation
        task = Task { @MainActor [weak self] in
            defer { if self?.generation == token { self?.task = nil } }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                let c = try JSONDecoder().decode(Response.self, from: data).current
                let date = Date(timeIntervalSince1970: c.time)
                guard [c.wind_speed_10m, c.wind_direction_10m, c.wind_gusts_10m, c.temperature_2m, c.precipitation, c.time].allSatisfy({ $0.isFinite }),
                      c.wind_speed_10m >= 0, c.wind_gusts_10m >= 0, (0...360).contains(c.wind_direction_10m),
                      c.precipitation >= 0, MotoMath.fresh(date, limit: 30 * 60) else {
                    throw URLError(.cannotParseResponse)
                }
                guard let self, self.enabled, self.generation == token, !Task.isCancelled else { return }
                self.reading = Reading(speed: c.wind_speed_10m, direction: c.wind_direction_10m,
                                       gust: c.wind_gusts_10m, temperature: c.temperature_2m,
                                       precipitation: c.precipitation, date: date,
                                       coordinate: CLLocation(latitude: lat, longitude: lon))
                self.failures = 0
                if let reading = self.reading, let encoded = try? JSONEncoder().encode(CachedReading(reading)) {
                    UserDefaults.standard.set(encoded, forKey: self.cacheKey)
                }
                self.status = "Open-Meteo · estimación"
            } catch {
                guard let self, self.enabled, self.generation == token, !Task.isCancelled else { return }
                self.failures = min(self.failures + 1, 4)
                self.status = self.validReading(for: position) == nil ? "Clima sin conexión o dato válido" : "Sin conexión · estimación guardada"
            }
        }
    }
}
