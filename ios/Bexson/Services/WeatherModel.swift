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
        /// Forecast at the times the family cares about (8:30 am drop-off, 3 pm pickup).
        var checkpoints: [Checkpoint] = []
    }

    struct Checkpoint: Equatable, Sendable, Identifiable {
        var date: Date
        var label: String        // "8:30 am"
        var temperature: String
        var symbolName: String
        var condition: String
        var precipitationChance: Int?
        var id: String { label }
    }

    /// Hour and minute of each checkpoint.
    static let checkpointTimes: [(hour: Int, minute: Int)] = [(8, 30), (15, 0)]
    /// No forecast dropdown from this hour on.
    static let forecastCutoffHour = 17

    /// Today's checkpoints still ahead; empty after 5 pm.
    func upcomingCheckpoints(now: Date = .now, calendar: Calendar = .current) -> [Checkpoint] {
        guard calendar.component(.hour, from: now) < Self.forecastCutoffHour else { return [] }
        return (snapshot?.checkpoints ?? []).filter { $0.date > now && calendar.isDate($0.date, inSameDayAs: now) }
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

    private var inFlight: Task<Void, Never>?
    private var isSample = false

    /// Loads at most every 15 minutes (and always on a new day). Concurrent calls share one load.
    func load() async {
        guard !isSample else { return }
        if let lastLoad, Date.now.timeIntervalSince(lastLoad) < 15 * 60,
           Calendar.current.isDateInToday(lastLoad), snapshot != nil { return }
        if let inFlight { return await inFlight.value }
        let task = Task { await performLoad() }
        inFlight = task
        await task.value
        inFlight = nil
    }

    private func performLoad() async {
        state = .loading
        guard let location = await Self.currentLocation() else {
            print("BexsonWeather: no location fix")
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
                accessibilityCondition: current.condition.description,
                checkpoints: Self.checkpoints(hourly: hourly)
            )
            let attr = try await service.attribution
            attribution = Attribution(markLight: attr.combinedMarkLightURL, markDark: attr.combinedMarkDarkURL,
                                      legalPage: attr.legalPageURL)
            lastLoad = .now
            state = .loaded
        } catch {
            print("BexsonWeather: WeatherKit error: \(error)")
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

    /// Today's temperature at each checkpoint (past ones are filtered out when shown).
    /// 8:30 is interpolated between the 8 am and 9 am hours.
    static func checkpoints(hourly: Forecast<HourWeather>, now: Date = .now,
                            calendar: Calendar = .current) -> [Checkpoint] {
        checkpointTimes.compactMap { time in
            guard let target = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: now) else { return nil }
            let hours = hourly.forecast
            guard let before = hours.last(where: { $0.date <= target }) else { return nil }
            let after = hours.first(where: { $0.date > target })
            var celsius = before.temperature.converted(to: .celsius).value
            if let after {
                let span = after.date.timeIntervalSince(before.date)
                if span > 0 {
                    let t = target.timeIntervalSince(before.date) / span
                    celsius += (after.temperature.converted(to: .celsius).value - celsius) * t
                }
            }
            let chance = Int((before.precipitationChance * 100).rounded())
            let timeText = DateText.time(target).replacingOccurrences(of: ":00", with: "")
            return Checkpoint(
                date: target,
                label: timeText,
                temperature: degrees(Measurement(value: celsius, unit: UnitTemperature.celsius)),
                symbolName: before.symbolName,
                condition: sentenceCase(before.condition.description),
                precipitationChance: chance >= 20 ? chance : nil
            )
        }
    }

    static func degrees(_ value: Measurement<UnitTemperature>) -> String {
        value.formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func sentenceCase(_ text: String) -> String {
        let lower = text.lowercased()
        return lower.prefix(1).uppercased() + lower.dropFirst()
    }

    /// One location fix (asks for When In Use permission the first time).
    /// One location fix (asks for When In Use permission the first time). Gives up after 10 s,
    /// so a weak signal indoors can't keep location running in the background.
    private static func currentLocation() async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                let session = CLServiceSession(authorization: .whenInUse)
                defer { session.invalidate() }
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let location = update.location { return location }
                        if update.authorizationDenied || update.authorizationDeniedGlobally
                            || update.authorizationRestricted { return nil }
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

    /// Fills the shared model with sample weather (DEBUG demo mode).
    func useSample() {
        let sample = WeatherModel.preview()
        snapshot = sample.snapshot
        state = .loaded
        isSample = true
        lastLoad = .distantFuture
    }

    private static func today(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
    }

    static func preview() -> WeatherModel {
        let model = WeatherModel()
        model.snapshot = Snapshot(temperature: "52°", symbolName: "cloud.sun.fill", summary: "Partly cloudy, rain after 4 pm",
                                  high: "58°", low: "44°", accessibilityCondition: "Partly cloudy",
                                  checkpoints: [
                                      Checkpoint(date: Self.today(8, 30), label: "8:30 am", temperature: "46°", symbolName: "sun.max.fill",
                                                 condition: "Sunny", precipitationChance: nil),
                                      Checkpoint(date: Self.today(15, 0), label: "3 pm", temperature: "57°", symbolName: "cloud.rain.fill",
                                                 condition: "Light rain", precipitationChance: 60),
                                  ])
        model.state = .loaded
        model.lastLoad = .now
        return model
    }
}
