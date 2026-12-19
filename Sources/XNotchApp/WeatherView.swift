import SwiftUI
import XNotchCore

struct WeatherView: View {
    @AppStorage("privacy.localOnly") private var localOnly = true
    @AppStorage("weather.enabled") private var weatherEnabled = false
    @AppStorage("weather.latitude") private var latitude = ""
    @AppStorage("weather.longitude") private var longitude = ""

    @ObservedObject private var weather = WeatherStore.shared

    var body: some View {
        Form {
            Section("Local weather") {
                Toggle("Enable weather", isOn: $weatherEnabled)
                Toggle("Auto-update every 20 minutes", isOn: $weather.autoRefreshEnabled)
                    .disabled(!weatherEnabled)
                Text("While weather is enabled and Local-only mode is off, XNotch checks Open-Meteo every 20 minutes. Turn this off to use manual Refresh only.")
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
                    Task { await weather.refresh() }
                } label: {
                    if weather.isLoading {
                        ProgressView().controlSize(.small)
                        Text("Updating…")
                    } else {
                        Label("Refresh weather", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(!weatherEnabled || localOnly || weather.isLoading)

                if localOnly {
                    Label("Local-only mode is on. Turn it off in Privacy before making a weather request.", systemImage: "network.slash")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Current conditions") {
                if let cachedWeather = weather.cache {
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
                    if let nextRefresh = weather.nextAutomaticRefresh {
                        LabeledContent(
                            "Next automatic update",
                            value: nextRefresh.formatted(date: .omitted, time: .shortened)
                        )
                    }
                } else {
                    ContentUnavailableView(
                        "No weather saved",
                        systemImage: "cloud",
                        description: Text("Enable weather and set coordinates; automatic updates or Refresh will fetch a forecast.")
                    )
                    .frame(maxWidth: .infinity)
                }
            }

            Section("Request status") {
                Text(weather.status)
                    .foregroundStyle(weather.errorMessage == nil ? Color.secondary : Color.orange)
                if let errorText = weather.errorMessage {
                    Text(errorText)
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                Text("Requests send your selected coordinates to Open-Meteo for current conditions, a five-day forecast, and air-quality details. Cached results stay on this Mac for 30 minutes. Automatic updates run only while XNotch is open.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Weather")
        .padding(.horizontal, 18)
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
