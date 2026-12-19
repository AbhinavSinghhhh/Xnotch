import Foundation

public enum WeatherError: Error, Equatable {
    case invalidCoordinates
    case invalidResponse
    case httpStatus(Int)
    case malformedResponse
}

extension WeatherError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidCoordinates:
            "Enter a latitude from -90 to 90 and longitude from -180 to 180."
        case .invalidResponse:
            "The weather provider returned an invalid response."
        case .httpStatus(let code):
            "The weather provider returned HTTP \(code)."
        case .malformedResponse:
            "The weather provider response could not be read."
        }
    }
}

public struct WeatherCoordinates: Codable, Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) throws {
        guard latitude.isFinite, (-90...90).contains(latitude),
              longitude.isFinite, (-180...180).contains(longitude) else {
            throw WeatherError.invalidCoordinates
        }
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct CurrentWeather: Codable, Equatable, Sendable {
    public let coordinates: WeatherCoordinates
    public let temperatureCelsius: Double
    public let conditionCode: Int
    public let apparentTemperatureCelsius: Double?
    public let relativeHumidityPercent: Int?
    public let windSpeedKph: Double?
    public let windDirectionDegrees: Double?
    public let dailyForecast: [DailyWeatherForecast]?
    public let usAirQualityIndex: Int?
    public let pm25MicrogramsPerCubicMeter: Double?
    public let fetchedAt: Date

    public var condition: String {
        switch conditionCode {
        case 0: "Clear"
        case 1, 2: "Mostly clear"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51, 53, 55, 56, 57: "Drizzle"
        case 61, 63, 65, 66, 67: "Rain"
        case 71, 73, 75, 77: "Snow"
        case 80, 81, 82: "Rain showers"
        case 85, 86: "Snow showers"
        case 95, 96, 99: "Thunderstorms"
        default: "Current conditions"
        }
    }
}

public struct DailyWeatherForecast: Codable, Equatable, Sendable, Identifiable {
    public let date: String
    public let highCelsius: Double
    public let lowCelsius: Double
    public let conditionCode: Int
    public let sunrise: String?
    public let sunset: String?

    public var id: String { date }
}

public struct WeatherCache: Codable, Equatable, Sendable {
    public let weather: CurrentWeather
    public let expiresAt: Date

    public init(weather: CurrentWeather, lifetime: TimeInterval = 30 * 60) {
        self.weather = weather
        self.expiresAt = weather.fetchedAt.addingTimeInterval(lifetime)
    }

    public func isExpired(at date: Date = .now) -> Bool {
        date >= expiresAt
    }
}

/// Pure scheduling rules for opt-in weather updates.
///
/// Both successful fetches and failed attempts count as activity, so a provider
/// outage does not cause a request on every timer tick. Weather must be enabled,
/// automatic refresh must be on, Local-only mode must be off, and coordinates
/// must be valid before an automatic request is due.
public struct WeatherAutoRefreshPolicy: Equatable, Sendable {
    public static let defaultInterval: TimeInterval = 20 * 60

    public let interval: TimeInterval

    public init(interval: TimeInterval = WeatherAutoRefreshPolicy.defaultInterval) {
        self.interval = interval.isFinite && interval > 0 ? interval : Self.defaultInterval
    }

    public func latestActivity(lastUpdated: Date?, lastAttempt: Date?) -> Date? {
        [lastUpdated, lastAttempt].compactMap { $0 }.max()
    }

    public func nextRefresh(lastUpdated: Date?, lastAttempt: Date?) -> Date? {
        latestActivity(lastUpdated: lastUpdated, lastAttempt: lastAttempt)?
            .addingTimeInterval(interval)
    }

    public func isRefreshDue(
        now: Date,
        lastUpdated: Date?,
        lastAttempt: Date?,
        isEnabled: Bool,
        isAutomaticEnabled: Bool,
        isLocalOnly: Bool,
        hasCoordinates: Bool
    ) -> Bool {
        guard isEnabled, isAutomaticEnabled, !isLocalOnly, hasCoordinates else {
            return false
        }
        guard let latest = latestActivity(lastUpdated: lastUpdated, lastAttempt: lastAttempt) else {
            return true
        }
        return now.timeIntervalSince(latest) >= interval
    }
}

public protocol WeatherClient: Sendable {
    func currentWeather(at coordinates: WeatherCoordinates) async throws -> CurrentWeather
}

public struct OpenMeteoWeatherClient: WeatherClient {
    private let session: URLSession
    private let endpointString: String
    private let airQualityEndpointString: String

    public init(
        session: URLSession = URLSession(configuration: .ephemeral),
        endpoint: String = "https://api.open-meteo.com/v1/forecast",
        airQualityEndpoint: String = "https://air-quality-api.open-meteo.com/v1/air-quality"
    ) {
        self.session = session
        self.endpointString = endpoint
        self.airQualityEndpointString = airQualityEndpoint
    }

    public func currentWeather(at coordinates: WeatherCoordinates) async throws -> CurrentWeather {
        let request = try makeRequest(for: coordinates)
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw WeatherError.invalidResponse
        }
        guard (200...299).contains(response.statusCode) else {
            throw WeatherError.httpStatus(response.statusCode)
        }
        var weather = try Self.decode(data, coordinates: coordinates, fetchedAt: .now)

        let airRequest = try makeAirQualityRequest(for: coordinates)
        let (airData, airResponse) = try await session.data(for: airRequest)
        guard let airResponse = airResponse as? HTTPURLResponse else {
            throw WeatherError.invalidResponse
        }
        guard (200...299).contains(airResponse.statusCode) else {
            throw WeatherError.httpStatus(airResponse.statusCode)
        }
        let airQuality = try Self.decodeAirQuality(airData)
        weather = CurrentWeather(
            coordinates: weather.coordinates,
            temperatureCelsius: weather.temperatureCelsius,
            conditionCode: weather.conditionCode,
            apparentTemperatureCelsius: weather.apparentTemperatureCelsius,
            relativeHumidityPercent: weather.relativeHumidityPercent,
            windSpeedKph: weather.windSpeedKph,
            windDirectionDegrees: weather.windDirectionDegrees,
            dailyForecast: weather.dailyForecast,
            usAirQualityIndex: airQuality.index,
            pm25MicrogramsPerCubicMeter: airQuality.pm25,
            fetchedAt: weather.fetchedAt
        )
        return weather
    }

    func makeRequest(for coordinates: WeatherCoordinates) throws -> URLRequest {
        guard let endpoint = URL(string: endpointString) else {
            throw WeatherError.invalidResponse
        }
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw WeatherError.invalidResponse
        }
        guard components.scheme?.lowercased() == "https" else {
            throw WeatherError.invalidResponse
        }
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(coordinates.latitude)),
            URLQueryItem(name: "longitude", value: String(coordinates.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,wind_direction_10m"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code,sunrise,sunset"),
            URLQueryItem(name: "forecast_days", value: "5"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh")
        ]
        guard let url = components.url else { throw WeatherError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    func makeAirQualityRequest(for coordinates: WeatherCoordinates) throws -> URLRequest {
        guard let endpoint = URL(string: airQualityEndpointString),
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https" else {
            throw WeatherError.invalidResponse
        }
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(coordinates.latitude)),
            URLQueryItem(name: "longitude", value: String(coordinates.longitude)),
            URLQueryItem(name: "current", value: "us_aqi,pm2_5"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        guard let url = components.url else { throw WeatherError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    static func decode(
        _ data: Data,
        coordinates: WeatherCoordinates,
        fetchedAt: Date
    ) throws -> CurrentWeather {
        do {
            let response = try JSONDecoder().decode(ForecastResponse.self, from: data)
            guard response.current.temperature.isFinite,
                  response.current.apparentTemperature?.isFinite ?? true,
                  response.current.windSpeed.map({ $0.isFinite && $0 >= 0 }) ?? true,
                  response.current.windDirection.map({ $0.isFinite && (0...360).contains($0) }) ?? true,
                  response.current.relativeHumidity.map({ (0...100).contains($0) }) ?? true else {
                throw WeatherError.malformedResponse
            }
            return CurrentWeather(
                coordinates: coordinates,
                temperatureCelsius: response.current.temperature,
                conditionCode: response.current.weatherCode,
                apparentTemperatureCelsius: response.current.apparentTemperature,
                relativeHumidityPercent: response.current.relativeHumidity,
                windSpeedKph: response.current.windSpeed,
                windDirectionDegrees: response.current.windDirection,
                dailyForecast: try response.daily?.forecasts() ?? [],
                usAirQualityIndex: nil,
                pm25MicrogramsPerCubicMeter: nil,
                fetchedAt: fetchedAt
            )
        } catch let error as WeatherError {
            throw error
        } catch {
            throw WeatherError.malformedResponse
        }
    }

    private static func decodeAirQuality(_ data: Data) throws -> AirQuality {
        do {
            let response = try JSONDecoder().decode(AirQualityResponse.self, from: data)
            guard response.current.usAqi.map({ $0 >= 0 }) ?? true,
                  response.current.pm25.map({ $0.isFinite && $0 >= 0 }) ?? true else {
                throw WeatherError.malformedResponse
            }
            return AirQuality(index: response.current.usAqi, pm25: response.current.pm25)
        } catch let error as WeatherError {
            throw error
        } catch {
            throw WeatherError.malformedResponse
        }
    }
}

private struct ForecastResponse: Decodable {
    let current: Current
    let daily: Daily?

    struct Current: Decodable {
        let temperature: Double
        let weatherCode: Int
        let apparentTemperature: Double?
        let relativeHumidity: Int?
        let windSpeed: Double?
        let windDirection: Double?

        enum CodingKeys: String, CodingKey {
            case temperature = "temperature_2m"
            case weatherCode = "weather_code"
            case apparentTemperature = "apparent_temperature"
            case relativeHumidity = "relative_humidity_2m"
            case windSpeed = "wind_speed_10m"
            case windDirection = "wind_direction_10m"
        }
    }

    struct Daily: Decodable {
        let dates: [String]
        let highs: [Double]
        let lows: [Double]
        let weatherCodes: [Int]
        let sunrises: [String]?
        let sunsets: [String]?

        enum CodingKeys: String, CodingKey {
            case dates = "time"
            case highs = "temperature_2m_max"
            case lows = "temperature_2m_min"
            case weatherCodes = "weather_code"
            case sunrises = "sunrise"
            case sunsets = "sunset"
        }

        func forecasts() throws -> [DailyWeatherForecast] {
            guard dates.count == highs.count,
                  dates.count == lows.count,
                  dates.count == weatherCodes.count,
                  dates.allSatisfy({ $0.count == 10 }),
                  highs.allSatisfy(\.isFinite),
                  lows.allSatisfy(\.isFinite),
                  sunrises == nil || sunrises?.count == dates.count,
                  sunsets == nil || sunsets?.count == dates.count else {
                throw WeatherError.malformedResponse
            }
            return dates.indices.map { index in
                DailyWeatherForecast(
                    date: dates[index],
                    highCelsius: highs[index],
                    lowCelsius: lows[index],
                    conditionCode: weatherCodes[index],
                    sunrise: sunrises?[index],
                    sunset: sunsets?[index]
                )
            }
        }
    }
}

private struct AirQualityResponse: Decodable {
    let current: Current

    struct Current: Decodable {
        let usAqi: Int?
        let pm25: Double?

        enum CodingKeys: String, CodingKey {
            case usAqi = "us_aqi"
            case pm25 = "pm2_5"
        }
    }
}

private struct AirQuality: Sendable {
    let index: Int?
    let pm25: Double?
}
