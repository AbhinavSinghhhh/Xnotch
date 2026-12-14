import SwiftUI
import XNotchCore

struct WeatherView: View {
    @AppStorage("privacy.localOnly") private var localOnly = true
    @AppStorage("weather.enabled") private var weatherEnabled = false
    @AppStorage("weather.latitude") private var latitude = ""
    @AppStorage("weather.longitude") private var longitude = ""
    @AppStorage("privacy.weather.lastRequest") private var lastRequest = 0.0
    @AppStorage("privacy.weather.status") private var savedStatus = "Never requested"

    @State private var cachedWeather: WeatherCache?
    @State private var statusText = "No request made"
    @State private var errorText: String?
    @State private var isLoading = false

    var body: some View {
        Form {
            Section("Local weather") {
                Toggle("Enable weather", isOn: $weatherEnabled)
                Text("Weather is off until you enable it. XNotch will only contact Open-Meteo when you press Refresh.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Manual location") {
                HStack {
                    TextField("Latitude", text: $latitude)
                        .textFieldStyle(.roundedBorder)
                    TextField("Longitude", text: $longitude)
                        .textFieldStyle(.roundedBorder)
                }
                Text("Enter coordinates manually, or use the one-shot approximate-location control in the notch. Location is never requested automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await refreshWeather() }
                } label: {
                    if isLoading {
                        ProgressView().controlSize(.small)
                        Text("Updating…")
                    } else {
                        Label("Refresh weather", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(!weatherEnabled || localOnly || isLoading)

                if localOnly {
                    Label("Local-only mode is on. Turn it off in Privacy before making a weather request.", systemImage: "network.slash")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Current conditions") {
                if let cachedWeather {
                    HStack(spacing: 16) {
                        Image(systemName: symbol(for: cachedWeather.weather.conditionCode))
                            .font(.system(size: 34))
                            .foregroundStyle(Color(hex: ThemePreset.glass.accentHex))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cachedWeather.weather.condition)
                                .font(.headline)
                            Text("\(cachedWeather.weather.temperatureCelsius, specifier: "%.1f") °C")
                                .font(.title2.monospacedDigit())
                        }
                        Spacer()
                        if cachedWeather.isExpired() {
                            Label("Cached · expired", systemImage: "clock")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Label("Cached · current", systemImage: "checkmark.circle")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }
                    LabeledContent("Updated", value: cachedWeather.weather.fetchedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Provider", value: "Open-Meteo")
                    LabeledContent(
                        "Coordinates",
                        value: "\(cachedWeather.weather.coordinates.latitude), \(cachedWeather.weather.coordinates.longitude)"
                    )
                } else {
                    ContentUnavailableView(
                        "No weather saved",
                        systemImage: "cloud",
                        description: Text("Enable weather and request a forecast to see it here.")
                    )
                    .frame(maxWidth: .infinity)
                }
            }

            Section("Request status") {
                Text(statusText)
                    .foregroundStyle(errorText == nil ? Color.secondary : Color.orange)
                if let errorText {
                    Text(errorText)
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                Text("A manual refresh sends your selected coordinates to Open-Meteo for current conditions, a five-day forecast, and air-quality details. Cached results stay on this Mac for 30 minutes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Weather")
        .padding(.horizontal, 18)
        .task {
            loadCache()
            statusText = savedStatus
        }
    }

    @MainActor
    private func refreshWeather() async {
        guard weatherEnabled, !localOnly else { return }
        guard let latitudeValue = Double(latitude), let longitudeValue = Double(longitude) else {
            errorText = WeatherError.invalidCoordinates.localizedDescription
            return
        }

        let coordinates: WeatherCoordinates
        do {
            coordinates = try WeatherCoordinates(latitude: latitudeValue, longitude: longitudeValue)
        } catch {
            errorText = error.localizedDescription
            return
        }

        isLoading = true
        errorText = nil
        statusText = "Requesting Open-Meteo…"
        lastRequest = Date.now.timeIntervalSince1970
        savedStatus = statusText
        defer { isLoading = false }

        do {
            let client: any WeatherClient = OpenMeteoWeatherClient()
            let weather = try await client.currentWeather(at: coordinates)
            let cache = WeatherCache(weather: weather)
            let data = try JSONEncoder().encode(cache)
            UserDefaults.standard.set(data, forKey: "weather.cache")
            cachedWeather = cache
            statusText = "Updated from Open-Meteo"
            savedStatus = statusText
        } catch {
            statusText = "Weather request failed"
            savedStatus = statusText
            errorText = error.localizedDescription
        }
    }

    private func loadCache() {
        guard let data = UserDefaults.standard.data(forKey: "weather.cache") else { return }
        do {
            cachedWeather = try JSONDecoder().decode(WeatherCache.self, from: data)
        } catch {
            errorText = "The saved weather cache could not be read: \(error.localizedDescription)"
        }
    }

    private func symbol(for code: Int) -> String {
        switch code {
        case 0, 1: "sun.max.fill"
        case 2, 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...67, 80...82: "cloud.drizzle.fill"
        case 71...77, 85...86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud"
        }
    }
}
