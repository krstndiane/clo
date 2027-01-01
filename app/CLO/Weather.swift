import CoreLocation
import Foundation
import Observation

nonisolated struct Weather: Codable, Equatable, Sendable {
    var tempC: Double
    var feelsC: Double
    var humidity: Double
    /// First hour today with a 50%+ chance of rain.
    var rainAt: Date?
    var place: String?
    var fetched = Date.now
    /// Forecast days have no hour, just "rain likely".
    var rainLikely = false

    // ponytail: thresholds are guesses for Metro Manila; tune after interviews.
    var isHot: Bool { feelsC >= 30 }
    var isCool: Bool { feelsC < 22 }

    var rainText: String? {
        if rainLikely { return "Rain likely" }
        guard let rainAt else { return nil }
        return rainAt <= .now ? "Rain now" : "Rain at \(rainAt.formatted(.dateTime.hour()))"
    }

    var degrees: String { "\(Int(tempC.rounded()))°" }
    var feelsText: String { "Feels like \(Int(feelsC.rounded()))°" }

    var summary: String {
        var parts = [degrees, feelsText]
        if humidity >= 70 { parts.append("Humid") }
        if let rainText { parts.append(rainText) }
        if let place { parts.append(place) }
        return parts.joined(separator: " · ")
    }

    var symbol: String { rainText != nil ? "cloud.rain" : isHot ? "sun.max" : isCool ? "cloud" : "cloud.sun" }
}

@Observable
final class WeatherStore {
    enum Mode: String, CaseIterable, Identifiable {
        case auto = "Live", hot = "Hot", rainy = "Rainy", mild = "Mild"
        var id: Self { self }
    }

    var mode: Mode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "weather.mode") }
    }
    private(set) var live: Weather?
    /// Next 7 days and the last 2, keyed by Plan.key, for the planner.
    private(set) var days: [String: Weather] = [:]
    private(set) var loading = false
    private(set) var usesLocation: Bool {
        didSet { UserDefaults.standard.set(usesLocation, forKey: "weather.location") }
    }

    init() {
        mode = Mode(rawValue: UserDefaults.standard.string(forKey: "weather.mode") ?? "") ?? .auto
        usesLocation = UserDefaults.standard.bool(forKey: "weather.location")
        live = UserDefaults.standard.data(forKey: "weather.cache").flatMap { try? JSONDecoder().decode(Weather.self, from: $0) }
        days = UserDefaults.standard.data(forKey: "weather.days").flatMap { try? JSONDecoder().decode([String: Weather].self, from: $0) } ?? [:]
    }

    /// Today uses live weather; other days use the daily forecast, or the manual override.
    func on(_ day: Date) -> Weather? {
        if Calendar.current.isDateInToday(day) { return current }
        // A weather picked by hand is not about yesterday.
        if day < Date.now { return days[Plan.key(day)] }
        if mode != .auto {
            guard var w = current else { return nil }
            // "Rain at 4 PM" is about today.
            if w.rainAt != nil {
                w.rainAt = nil
                w.rainLikely = true
            }
            return w
        }
        return days[Plan.key(day)]
    }

    var current: Weather? {
        let today4pm = Calendar.current.date(bySettingHour: 16, minute: 0, second: 0, of: .now)
        switch mode {
        case .auto: return Self.today(live: live, days: days)
        case .hot: return Weather(tempC: 33, feelsC: 39, humidity: 75, place: "Set by you")
        case .rainy: return Weather(tempC: 27, feelsC: 30, humidity: 90, rainAt: today4pm, place: "Set by you")
        case .mild: return Weather(tempC: 25, feelsC: 25, humidity: 60, place: "Set by you")
        }
    }

    /// Offline since yesterday, the saved reading is about yesterday: its "Rain at 4 PM" would read as rain now. Today's forecast is closer.
    nonisolated static func today(live: Weather?, days: [String: Weather], now: Date = .now) -> Weather? {
        if let live, Calendar.current.isDate(live.fetched, inSameDayAs: now) { return live }
        return days[Plan.key(now)]
    }

    /// Manila until the person opts in to location; the target users are there.
    func refresh(askForLocation: Bool = false) async {
        if !askForLocation, let live, Date.now.timeIntervalSince(live.fetched) < 30 * 60 { return }
        loading = true
        defer { loading = false }
        var coord = CLLocationCoordinate2D(latitude: 14.5995, longitude: 120.9842)
        var place: String? = "Manila"
        if askForLocation || usesLocation {
            if let here = await Self.locate() {
                coord = here.coordinate
                place = nil
                usesLocation = true
            } else {
                usesLocation = false
            }
        }
        guard let (w, d) = try? await Self.fetch(coord, place: place) else { return }
        live = w
        days = d
        UserDefaults.standard.set(try? JSONEncoder().encode(w), forKey: "weather.cache")
        UserDefaults.standard.set(try? JSONEncoder().encode(d), forKey: "weather.days")
    }

    nonisolated private static func locate() async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                let session = CLServiceSession(authorization: .whenInUse)
                defer { session.invalidate() }
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let loc = update.location { return loc }
                        if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted { return nil }
                    }
                } catch {}
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private struct Forecast: Decodable {
        struct Current: Decodable { let temperature_2m: Double; let apparent_temperature: Double; let relative_humidity_2m: Double }
        struct Hourly: Decodable { let time: [String]; let precipitation_probability: [Int?] }
        struct Daily: Decodable {
            let time: [String]; let temperature_2m_max: [Double?]; let apparent_temperature_max: [Double?]; let precipitation_probability_max: [Int?]
        }
        let current: Current
        let hourly: Hourly
        let daily: Daily
        let utc_offset_seconds: Int
    }

    /// Open-Meteo: free, no key. Coordinates rounded to ~1 km before they leave the phone.
    nonisolated private static func fetch(_ c: CLLocationCoordinate2D, place: String?) async throws -> (Weather, [String: Weather]) {
        let lat = (c.latitude * 100).rounded() / 100, lon = (c.longitude * 100).rounded() / 100
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,apparent_temperature,relative_humidity_2m&hourly=precipitation_probability&daily=temperature_2m_max,apparent_temperature_max,precipitation_probability_max&forecast_days=7&past_days=2&timezone=auto")!
        let (data, _) = try await URLSession.shared.data(from: url)
        let f = try JSONDecoder().decode(Forecast.self, from: data)
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd'T'HH:mm"
        parser.timeZone = TimeZone(secondsFromGMT: f.utc_offset_seconds)
        let thisHour = Date.now.addingTimeInterval(-3600)
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: .now.startOfDay)!
        let rainAt = zip(f.hourly.time, f.hourly.precipitation_probability)
            .compactMap { t, p -> Date? in
                guard let d = parser.date(from: t), d > thisHour, d < endOfToday, (p ?? 0) >= 50 else { return nil }
                return d
            }
            .first
        var days: [String: Weather] = [:]
        for (i, key) in f.daily.time.enumerated() {
            guard let t = f.daily.temperature_2m_max[i], let feels = f.daily.apparent_temperature_max[i] else { continue }
            days[key] = Weather(tempC: t, feelsC: feels, humidity: 0, place: place,
                                rainLikely: (f.daily.precipitation_probability_max[i] ?? 0) >= 50)
        }
        let now = Weather(tempC: f.current.temperature_2m, feelsC: f.current.apparent_temperature,
                          humidity: f.current.relative_humidity_2m, rainAt: rainAt, place: place)
        return (now, days)
    }
}
