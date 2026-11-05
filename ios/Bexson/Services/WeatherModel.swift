import CoreLocation
import Foundation
import Observation
import WeatherKit

/// Current conditions and today's high/low from WeatherKit, plus Apple's required attribution.
@Observable
@MainActor
final class WeatherModel {
    struct Snapshot: Equatable, Sendable {
        var temperature: String
        var symbolName: String
        var summary: String
        var high: String
        var low: String
        var accessibilityCondition: String
    }

    struct Attribution: Equatable, Sendable {
        var markLight: URL
        var markDark: URL
        var legalPage: URL
    }

    enum State: Equatable { case idle, loading, loaded, unavailable }

    /// One instance for the app so the forecast survives screen changes.
    static let shared = WeatherModel()

    var snapshot: Snapshot?
    var attribution: Attribution?
    var state: State = .idle

    private var lastLoad: Date?

    func load() async {
        if let lastLoad, Date.now.timeIntervalSince(lastLoad) < 15 * 60, snapshot != nil { return }
        state = .loading
        guard let location = await Self.currentLocation() else {
            state = .unavailable
            return
        }
        do {
            let service = WeatherService.shared
            let (current, daily, hourly) = try await service.weather(for: location, including: .current, .daily, .hourly)
            let today = daily.forecast.first
            snapshot = Snapshot(
                temperature: Self.degrees(current.temperature),
                symbolName: current.symbolName,
                summary: Self.summary(current: current, hourly: hourly),
                high: today.map { Self.degrees($0.highTemperature) } ?? "–",
                low: today.map { Self.degrees($0.lowTemperature) } ?? "–",
                accessibilityCondition: current.condition.description
            )
            let attr = try await service.attribution
            attribution = Attribution(markLight: attr.combinedMarkLightURL, markDark: attr.combinedMarkDarkURL,
                                      legalPage: attr.legalPageURL)
            lastLoad = .now
            state = .loaded
        } catch {
            state = snapshot == nil ? .unavailable : .loaded
        }
    }

    /// "Partly cloudy, rain after 4 pm"
    static func summary(current: CurrentWeather, hourly: Forecast<HourWeather>) -> String {
        var text = sentenceCase(current.condition.description)
        let calendar = Calendar.current
        let now = Date.now
        if current.precipitationIntensity.value == 0,
           let wet = hourly.forecast.first(where: {
               $0.date > now && calendar.isDate($0.date, inSameDayAs: now)
                   && $0.precipitationChance >= 0.5 && $0.precipitation != .none
           }) {
            text += ", \(wet.precipitation.description.lowercased()) after \(DateText.time(wet.date).replacingOccurrences(of: ":00", with: ""))"
        }
        return text
    }

    static func degrees(_ value: Measurement<UnitTemperature>) -> String {
        value.formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func sentenceCase(_ text: String) -> String {
        let lower = text.lowercased()
        return lower.prefix(1).uppercased() + lower.dropFirst()
    }

    /// One location fix (asks for When In Use permission the first time).
    private static func currentLocation() async -> CLLocation? {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location { return location }
                if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                    return nil
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    /// Fills the shared model with sample weather (DEBUG demo mode).
    func useSample() {
        let sample = WeatherModel.preview()
        snapshot = sample.snapshot
        state = .loaded
        lastLoad = .distantFuture
    }

    static func preview() -> WeatherModel {
        let model = WeatherModel()
        model.snapshot = Snapshot(temperature: "52°", symbolName: "cloud.sun.fill", summary: "Partly cloudy, rain after 4 pm",
                                  high: "58°", low: "44°", accessibilityCondition: "Partly cloudy")
        model.state = .loaded
        model.lastLoad = .now
        return model
    }
}
