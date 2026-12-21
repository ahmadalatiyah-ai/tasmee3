import Foundation

/// Maghrib on the phone itself, with no network and no permission: the sun 4° below the horizon
/// (the Ja'fari reckoning), at the city of the phone's time zone (zones.json, from the tz
/// database). The same as android core/Sun.kt.
// shortcut: the time zone's city, minutes off in a wide country; add a city choice in the settings if readers ask.
enum Sun {
    private static let zones: [String: [Double]] = {
        guard let url = Bundle.main.url(forResource: "zones", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [Double]].self, from: data)) ?? [:]
    }()

    /// Where the phone is taken to be: its time zone's city, else latitude 30 on the zone's meridian.
    static func place(_ zone: TimeZone = .current) -> (lat: Double, lon: Double) {
        if let p = zones[zone.identifier], p.count == 2 { return (p[0], p[1]) }
        return (30, Double(zone.secondsFromGMT()) / 3600 * 15)
    }

    /// Maghrib of the civil day `day` falls in. Where the sun does not set: 18:00.
    static func maghrib(_ day: Date, calendar cal: Calendar = .current) -> Date {
        let start = cal.startOfDay(for: day), p = place(cal.timeZone)
        let noon = start.addingTimeInterval(12 * 3600)
        return maghrib(noon: noon.timeIntervalSince1970, lat: p.lat, lon: p.lon).map(Date.init(timeIntervalSince1970:))
            ?? start.addingTimeInterval(18 * 3600)
    }

    /// Fajr of the civil day `day` falls in: the sun 16° below the horizon (the Ja'fari reckoning).
    /// Where it never gets that low: 4:00.
    static func fajr(_ day: Date, calendar cal: Calendar = .current) -> Date {
        let start = cal.startOfDay(for: day), p = place(cal.timeZone)
        return event(noon: start.addingTimeInterval(12 * 3600).timeIntervalSince1970, lat: p.lat, lon: p.lon, angle: 16, rising: true)
            .map(Date.init(timeIntervalSince1970:)) ?? start.addingTimeInterval(4 * 3600)
    }

    /// Unix seconds, from the day's local noon. Nil where the sun does not reach 4° below.
    static func maghrib(noon: Double, lat: Double, lon: Double) -> Double? { event(noon: noon, lat: lat, lon: lon, angle: 4, rising: false) }

    /// The sun `angle`° below the horizon, going down (evening) or up (morning).
    static func event(noon: Double, lat: Double, lon: Double, angle: Double, rising: Bool) -> Double? {
        func s(_ d: Double) -> Double { sin(d * .pi / 180) }
        func c(_ d: Double) -> Double { cos(d * .pi / 180) }
        let jd = noon / 86400 + 2440587.5
        let j = (jd - 2451545.0 + lon / 360).rounded() - lon / 360
        let m = (357.5291 + 0.98560028 * j).truncatingRemainder(dividingBy: 360)
        let l = (m + 1.9148 * s(m) + 0.02 * s(2 * m) + 0.0003 * s(3 * m) + 180 + 102.9372).truncatingRemainder(dividingBy: 360)
        let transit = 2451545.0 + j + 0.0053 * s(m) - 0.0069 * s(2 * l)
        let sinD = s(l) * s(23.44), cosD = (1 - sinD * sinD).squareRoot()
        let cosW = (s(-angle) - s(lat) * sinD) / (c(lat) * cosD)
        guard abs(cosW) <= 1 else { return nil }
        return (transit + (rising ? -1 : 1) * acos(cosW) * 180 / .pi / 360 - 2440587.5) * 86400
    }
}
