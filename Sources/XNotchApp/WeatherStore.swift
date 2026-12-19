import Combine
import Foundation
import XNotchCore

/// Shared weather state for the settings screen and the notch.
///
/// Weather stays off until the user enables it and turns local-only mode off.
/// Once enabled, it refreshes automatically every 20 minutes while XNotch is
/// running; manual refresh is always available. No location request is made by
/// the automatic path.
@MainActor
final class WeatherStore: ObservableObject {
    static let shared = WeatherStore()

    static let autoRefreshInterval: TimeInterval = WeatherAutoRefreshPolicy.defaultInterval
    private static let autoRefreshCheckInterval: Duration = .seconds(30)

    @Published private(set) var cache: WeatherCache?
    @Published private(set) var status = "Weather is off"
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false

    @Published var autoRefreshEnabled: Bool {
        didSet {
            guard autoRefreshEnabled != oldValue else { return }
            defaults.set(autoRefreshEnabled, forKey: Keys.autoRefresh)
            if autoRefreshEnabled {
                Task { [weak self] in
                    await self?.refreshIfDue()
                }
            }
        }
    }

    private let defaults: UserDefaults
    private let client: any WeatherClient
    private let refreshPolicy = WeatherAutoRefreshPolicy()
    private var autoRefreshTask: Task<Void, Never>?
    private var lastAttempt: Date?

    init(
        defaults: UserDefaults = .standard,
        client: any WeatherClient = OpenMeteoWeatherClient()
    ) {
        self.defaults = defaults
        self.client = client
        autoRefreshEnabled = (defaults.object(forKey: Keys.autoRefresh) as? Bool) ?? true

        if let data = defaults.data(forKey: Keys.cache) {
            do {
                cache = try JSONDecoder().decode(WeatherCache.self, from: data)
                status = "Cached weather"
            } catch {
                status = "Saved weather cache is unreadable"
                errorMessage = error.localizedDescription
            }
        }

        if let timestamp = defaults.object(forKey: Keys.lastRequest) as? Double, timestamp > 0 {
            lastAttempt = Date(timeIntervalSince1970: timestamp)
        }

        startAutoRefreshLoop()
    }

    /// Refreshes immediately when the user presses Refresh.
    func refresh() async {
        await performRefresh(automatic: false)
    }

    /// Runs only when automatic updates are enabled, weather is on, local-only
    /// mode is off, coordinates are valid, and the last update or attempt is at
    /// least 20 minutes old.
    func refreshIfDue() async {
        guard autoRefreshEnabled, !isLoading else { return }
        guard refreshPolicy.isRefreshDue(
            now: .now,
            lastUpdated: cache?.weather.fetchedAt,
            lastAttempt: lastAttempt,
            isEnabled: isWeatherEnabled,
            isAutomaticEnabled: autoRefreshEnabled,
            isLocalOnly: isLocalOnly,
            hasCoordinates: hasCoordinates
        ) else { return }
        await performRefresh(automatic: true)
    }

    /// The next automatic refresh, when one is scheduled.
    var nextAutomaticRefresh: Date? {
        guard autoRefreshEnabled, isWeatherEnabled, !isLocalOnly, hasCoordinates else {
            return nil
        }
        return refreshPolicy.nextRefresh(
            lastUpdated: cache?.weather.fetchedAt,
            lastAttempt: lastAttempt
        )
    }

    private var isWeatherEnabled: Bool {
        defaults.bool(forKey: Keys.enabled)
    }

    /// Local-only mode defaults on when the preference has never been written.
    private var isLocalOnly: Bool {
        guard defaults.object(forKey: Keys.localOnly) != nil else { return true }
        return defaults.bool(forKey: Keys.localOnly)
    }

    private var hasCoordinates: Bool {
        guard let latitude = Double(defaults.string(forKey: Keys.latitude) ?? ""),
              let longitude = Double(defaults.string(forKey: Keys.longitude) ?? "") else {
            return false
        }
        return (try? WeatherCoordinates(latitude: latitude, longitude: longitude)) != nil
    }

    private func startAutoRefreshLoop() {
        guard autoRefreshTask == nil else { return }
        autoRefreshTask = Task { [weak self] in
            await self?.refreshIfDue()
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Self.autoRefreshCheckInterval)
                } catch {
                    return
                }
                guard let self else { return }
                await self.refreshIfDue()
            }
        }
    }

    private func performRefresh(automatic: Bool) async {
        guard !isLoading else { return }
        guard isWeatherEnabled else {
            status = "Enable weather first."
            return
        }
        guard !isLocalOnly else {
            status = "Local-only mode blocks weather."
            return
        }
        guard let latitude = Double(defaults.string(forKey: Keys.latitude) ?? ""),
              let longitude = Double(defaults.string(forKey: Keys.longitude) ?? "") else {
            status = "Enter coordinates in Weather settings."
            return
        }

        let coordinates: WeatherCoordinates
        do {
            coordinates = try WeatherCoordinates(latitude: latitude, longitude: longitude)
        } catch {
            errorMessage = error.localizedDescription
            status = "Weather request failed"
            return
        }

        let attempt = Date.now
        lastAttempt = attempt
        defaults.set(attempt.timeIntervalSince1970, forKey: Keys.lastRequest)
        isLoading = true
        errorMessage = nil
        status = automatic ? "Auto-updating weather…" : "Requesting Open-Meteo…"
        defaults.set(status, forKey: Keys.status)
        defer { isLoading = false }

        do {
            let weather = try await client.currentWeather(at: coordinates)
            let cache = WeatherCache(weather: weather)
            let data = try JSONEncoder().encode(cache)
            defaults.set(data, forKey: Keys.cache)
            self.cache = cache
            status = "Updated from Open-Meteo"
            defaults.set(status, forKey: Keys.status)
        } catch {
            status = automatic ? "Automatic update failed" : "Weather request failed"
            errorMessage = error.localizedDescription
            defaults.set(status, forKey: Keys.status)
        }
    }

    private enum Keys {
        static let enabled = "weather.enabled"
        static let autoRefresh = "weather.autoRefresh"
        static let localOnly = "privacy.localOnly"
        static let latitude = "weather.latitude"
        static let longitude = "weather.longitude"
        static let cache = "weather.cache"
        static let lastRequest = "privacy.weather.lastRequest"
        static let status = "privacy.weather.status"
    }
}
