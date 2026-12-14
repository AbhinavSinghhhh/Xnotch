import XCTest
@testable import XNotchCore

final class SurfaceSettingsTests: XCTestCase {
    func testSettingsClampValuesToSupportedRanges() {
        let settings = SurfaceSettings(
            opacity: 2,
            glassIntensity: -1,
            cornerRadius: .infinity
        )

        XCTAssertEqual(settings.opacity, 1)
        XCTAssertEqual(settings.glassIntensity, 0)
        XCTAssertEqual(settings.cornerRadius, 12)
    }

    func testSettingsRoundTripThroughCodable() throws {
        let settings = SurfaceSettings(
            appearance: .dark,
            preset: .oledDark,
            opacity: 0.8,
            glassIntensity: 0.25,
            cornerRadius: 32,
            reducedMotion: true
        )

        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(SurfaceSettings.self, from: data), settings)
    }

    func testDecodingClampsOutOfRangeValues() throws {
        let data = Data("""
        {
          "appearance": "system",
          "preset": "native",
          "opacity": 4,
          "glassIntensity": -2,
          "cornerRadius": 80,
          "reducedMotion": false
        }
        """.utf8)

        let settings = try JSONDecoder().decode(SurfaceSettings.self, from: data)
        XCTAssertEqual(settings.opacity, 1)
        XCTAssertEqual(settings.glassIntensity, 0)
        XCTAssertEqual(settings.cornerRadius, 48)
    }

    func testFloatingSurfaceGeometryCentersWithinVisibleFrame() {
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panel = FloatingSurfaceGeometry.frame(in: visibleFrame)

        XCTAssertEqual(panel.midX, visibleFrame.midX)
        XCTAssertEqual(panel.maxY, visibleFrame.maxY - 8)
        XCTAssertEqual(panel.width, 360)
    }

    func testFloatingSurfaceGeometryKeepsWidthInsideNarrowDisplay() {
        let visibleFrame = CGRect(x: 100, y: 0, width: 300, height: 700)
        let panel = FloatingSurfaceGeometry.frame(in: visibleFrame)

        XCTAssertEqual(panel.width, 276)
        XCTAssertGreaterThanOrEqual(panel.minX, visibleFrame.minX)
        XCTAssertLessThanOrEqual(panel.maxX, visibleFrame.maxX)
    }

    func testTopCenterGeometryUsesConfiguredSizeAndAnchorsToScreenTop() {
        let screenFrame = CGRect(x: 100, y: 20, width: 1440, height: 900)
        let panel = FloatingSurfaceGeometry.topCenterFrame(
            in: screenFrame,
            width: 420,
            height: 92
        )

        XCTAssertEqual(panel.midX, screenFrame.midX)
        XCTAssertEqual(panel.maxY, screenFrame.maxY)
        XCTAssertEqual(panel.width, 420)
        XCTAssertEqual(panel.height, 92)
    }

    func testHoverTriggerStaysCenteredAtTheTopOfItsDisplay() {
        let screenFrame = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let trigger = FloatingSurfaceGeometry.hoverTriggerFrame(
            in: screenFrame,
            width: 360
        )

        XCTAssertEqual(trigger.midX, screenFrame.midX)
        XCTAssertEqual(trigger.maxY, screenFrame.maxY)
        XCTAssertEqual(trigger.height, 16)
    }

    @MainActor
    func testCountdownPersistsAndExpiresUsingItsDeadline() throws {
        let suiteName = "XNotchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var instant = Date(timeIntervalSince1970: 1_000)
        let timer = CountdownTimerStore(defaults: defaults, now: { instant })
        timer.start(minutes: 2)
        XCTAssertEqual(timer.remainingSeconds, 120)

        instant.addTimeInterval(30)
        let restored = CountdownTimerStore(defaults: defaults, now: { instant })
        XCTAssertEqual(restored.remainingSeconds, 90)
        XCTAssertEqual(restored.formattedRemaining, "01:30")

        instant.addTimeInterval(90)
        restored.refresh()
        XCTAssertFalse(restored.isRunning)
        XCTAssertEqual(restored.remainingSeconds, 0)
        XCTAssertTrue(restored.hasFinished)
    }

    @MainActor
    func testCountdownRunsCompletionCallbackOnce() throws {
        let suiteName = "XNotchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var instant = Date(timeIntervalSince1970: 1_000)
        var alarmCount = 0
        let timer = CountdownTimerStore(
            defaults: defaults,
            now: { instant },
            onFinish: { alarmCount += 1 }
        )
        timer.start(seconds: 2)

        instant.addTimeInterval(3)
        timer.refresh()
        timer.refresh()

        XCTAssertTrue(timer.hasFinished)
        XCTAssertEqual(alarmCount, 1)
    }

    @MainActor
    func testCountdownClampsDurationToOneDay() throws {
        let suiteName = "XNotchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let timer = CountdownTimerStore(defaults: defaults)
        timer.start(minutes: Int.max)
        XCTAssertEqual(timer.remainingSeconds, 24 * 60 * 60)
    }

    @MainActor
    func testCountdownStartsFromHoursMinutesAndSeconds() throws {
        let suiteName = "XNotchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let instant = Date(timeIntervalSince1970: 1_000)
        let timer = CountdownTimerStore(defaults: defaults, now: { instant })
        timer.start(hours: 1, minutes: 2, seconds: 3)

        XCTAssertEqual(timer.remainingSeconds, 3_723)
        XCTAssertEqual(timer.deadline, instant.addingTimeInterval(3_723))
    }

    @MainActor
    func testFileShelfDeduplicatesAndPersistsExplicitURLs() throws {
        let suiteName = "XNotchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = URL(fileURLWithPath: "/tmp/xnotch-first.txt")
        let external = try XCTUnwrap(URL(string: "https://example.com"))
        let shelf = FileShelfStore(defaults: defaults)
        shelf.add(urls: [first, first, external])

        XCTAssertEqual(shelf.files.map(\.path), [first.path])
        XCTAssertEqual(FileShelfStore(defaults: defaults).files, shelf.files)

        shelf.remove(try XCTUnwrap(shelf.files.first))
        XCTAssertTrue(shelf.files.isEmpty)
    }

    func testWeatherCoordinatesRejectOutOfRangeValues() {
        XCTAssertThrowsError(try WeatherCoordinates(latitude: 91, longitude: 0))
        XCTAssertThrowsError(try WeatherCoordinates(latitude: 0, longitude: 181))
        XCTAssertThrowsError(try WeatherCoordinates(latitude: .nan, longitude: 0))
    }

    func testWeatherRequestsUseOnlyUserCoordinatesAndRequestedConditions() throws {
        let client = OpenMeteoWeatherClient(endpoint: "https://weather.test/forecast")
        let coordinates = try WeatherCoordinates(latitude: 51.5, longitude: -0.12)
        let request = try client.makeRequest(for: coordinates)
        let components = try XCTUnwrap(URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false))
        let parameters = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.timeoutInterval, 10)
        XCTAssertEqual(
            Set(parameters.keys),
            ["latitude", "longitude", "current", "daily", "forecast_days", "timezone", "wind_speed_unit"]
        )
        XCTAssertEqual(parameters["latitude"], "51.5")
        XCTAssertEqual(parameters["longitude"], "-0.12")
        XCTAssertEqual(parameters["current"], "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,wind_direction_10m")
        XCTAssertEqual(parameters["daily"], "temperature_2m_max,temperature_2m_min,weather_code,sunrise,sunset")
        XCTAssertEqual(parameters["forecast_days"], "5")
        XCTAssertEqual(parameters["timezone"], "auto")

        let airQualityRequest = try client.makeAirQualityRequest(for: coordinates)
        let airQualityComponents = try XCTUnwrap(
            URLComponents(url: try XCTUnwrap(airQualityRequest.url), resolvingAgainstBaseURL: false)
        )
        let airQualityParameters = Dictionary(
            uniqueKeysWithValues: (airQualityComponents.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )
        XCTAssertEqual(airQualityParameters["current"], "us_aqi,pm2_5")
    }

    func testWeatherClientRejectsNonHTTPSEndpoints() throws {
        let client = OpenMeteoWeatherClient(endpoint: "http://weather.test/forecast")
        let coordinates = try WeatherCoordinates(latitude: 0, longitude: 0)
        XCTAssertThrowsError(try client.makeRequest(for: coordinates)) { error in
            XCTAssertEqual(error as? WeatherError, .invalidResponse)
        }
    }

    func testWeatherResponseDecodesAndExpiresFromLocalCache() throws {
        let coordinates = try WeatherCoordinates(latitude: 51.5, longitude: -0.12)
        let fetchedAt = Date(timeIntervalSince1970: 10_000)
        let data = Data("""
        {
          "current":{
            "temperature_2m":12.5,
            "apparent_temperature":11.8,
            "relative_humidity_2m":62,
            "weather_code":3,
            "wind_speed_10m":14.2,
            "wind_direction_10m":225
          },
          "daily":{
            "time":["2026-12-14"],
            "temperature_2m_max":[15.0],
            "temperature_2m_min":[8.0],
            "weather_code":[3],
            "sunrise":["2026-12-14T06:42"],
            "sunset":["2026-12-14T17:10"]
          }
        }
        """.utf8)

        let weather = try OpenMeteoWeatherClient.decode(data, coordinates: coordinates, fetchedAt: fetchedAt)
        let cache = WeatherCache(weather: weather)

        XCTAssertEqual(weather.temperatureCelsius, 12.5)
        XCTAssertEqual(weather.condition, "Cloudy")
        XCTAssertEqual(weather.windSpeedKph, 14.2)
        XCTAssertEqual(weather.dailyForecast?.first?.sunrise, "2026-12-14T06:42")
        XCTAssertFalse(cache.isExpired(at: fetchedAt.addingTimeInterval(1_799)))
        XCTAssertTrue(cache.isExpired(at: fetchedAt.addingTimeInterval(1_800)))
    }

    func testMalformedWeatherResponseFailsExplicitly() throws {
        let coordinates = try WeatherCoordinates(latitude: 0, longitude: 0)
        XCTAssertThrowsError(
            try OpenMeteoWeatherClient.decode(Data("{}".utf8), coordinates: coordinates, fetchedAt: .now)
        ) { error in
            XCTAssertEqual(error as? WeatherError, .malformedResponse)
        }
    }

    func testThemeDocumentNormalizesNameAndRoundTripsVersionedSettings() throws {
        let document = try ThemeDocument(
            name: "  OLED Setup  ",
            settings: SurfaceSettings(appearance: .dark, preset: .oledDark, opacity: 0.8)
        )
        let data = try JSONEncoder().encode(document)
        let decoded = try JSONDecoder().decode(ThemeDocument.self, from: data)

        XCTAssertEqual(decoded.version, ThemeDocument.currentVersion)
        XCTAssertEqual(decoded.name, "OLED Setup")
        XCTAssertEqual(decoded.settings, document.settings)
    }

    func testThemeDocumentRejectsUnsupportedVersionAndControlCharacters() throws {
        let unsupported = Data("""
        {"version":99,"name":"Bad version","settings":{"appearance":"system","preset":"native","opacity":1,"glassIntensity":0.5,"cornerRadius":24,"reducedMotion":false}}
        """.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(ThemeDocument.self, from: unsupported)) { error in
            XCTAssertEqual(error as? ThemeDocumentError, .unsupportedVersion(99))
        }

        XCTAssertThrowsError(try ThemeDocument(name: "bad\nname", settings: SurfaceSettings())) { error in
            XCTAssertEqual(error as? ThemeDocumentError, .invalidName)
        }
    }
}
