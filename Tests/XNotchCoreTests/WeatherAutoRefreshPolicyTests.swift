import XCTest
@testable import XNotchCore

final class WeatherAutoRefreshPolicyTests: XCTestCase {
    private let policy = WeatherAutoRefreshPolicy()
    private let now = Date(timeIntervalSince1970: 2_000_000)

    func testDefaultIntervalIsTwentyMinutes() {
        XCTAssertEqual(WeatherAutoRefreshPolicy.defaultInterval, 1_200)
        XCTAssertEqual(policy.interval, 1_200)
    }

    func testRefreshIsDueWhenNeverFetched() {
        XCTAssertTrue(policy.isRefreshDue(
            now: now,
            lastUpdated: nil,
            lastAttempt: nil,
            isEnabled: true,
            isAutomaticEnabled: true,
            isLocalOnly: false,
            hasCoordinates: true
        ))
    }

    func testRefreshWaitsFullTwentyMinutesAfterFetchOrFailedAttempt() {
        let twoMinutesAgo = now.addingTimeInterval(-120)
        XCTAssertFalse(policy.isRefreshDue(
            now: now,
            lastUpdated: twoMinutesAgo,
            lastAttempt: twoMinutesAgo,
            isEnabled: true,
            isAutomaticEnabled: true,
            isLocalOnly: false,
            hasCoordinates: true
        ))

        let nineteenMinutesAgo = now.addingTimeInterval(-1_199)
        XCTAssertFalse(policy.isRefreshDue(
            now: now,
            lastUpdated: nineteenMinutesAgo,
            lastAttempt: nil,
            isEnabled: true,
            isAutomaticEnabled: true,
            isLocalOnly: false,
            hasCoordinates: true
        ))

        let twentyMinutesAgo = now.addingTimeInterval(-1_200)
        XCTAssertTrue(policy.isRefreshDue(
            now: now,
            lastUpdated: twentyMinutesAgo,
            lastAttempt: nil,
            isEnabled: true,
            isAutomaticEnabled: true,
            isLocalOnly: false,
            hasCoordinates: true
        ))
    }

    func testMostRecentAttemptDelaysAutomaticRetry() {
        let cachedAt = now.addingTimeInterval(-3_600)
        let failedAttempt = now.addingTimeInterval(-60)
        XCTAssertFalse(policy.isRefreshDue(
            now: now,
            lastUpdated: cachedAt,
            lastAttempt: failedAttempt,
            isEnabled: true,
            isAutomaticEnabled: true,
            isLocalOnly: false,
            hasCoordinates: true
        ))
    }

    func testPrivacyAndConfigurationGuardsBlockAutomaticRefresh() {
        let old = now.addingTimeInterval(-3_600)
        let cases: [(isEnabled: Bool, isAutomaticEnabled: Bool, isLocalOnly: Bool, hasCoordinates: Bool)] = [
            (false, true, false, true),
            (true, false, false, true),
            (true, true, true, true),
            (true, true, false, false)
        ]
        for configuration in cases {
            XCTAssertFalse(policy.isRefreshDue(
                now: now,
                lastUpdated: old,
                lastAttempt: old,
                isEnabled: configuration.isEnabled,
                isAutomaticEnabled: configuration.isAutomaticEnabled,
                isLocalOnly: configuration.isLocalOnly,
                hasCoordinates: configuration.hasCoordinates
            ))
        }
    }

    func testNextRefreshUsesLatestActivity() {
        XCTAssertNil(policy.nextRefresh(lastUpdated: nil, lastAttempt: nil))

        let updated = now.addingTimeInterval(-1_500)
        XCTAssertEqual(
            policy.nextRefresh(lastUpdated: updated, lastAttempt: nil),
            updated.addingTimeInterval(1_200)
        )

        let attempted = now.addingTimeInterval(-30)
        XCTAssertEqual(
            policy.nextRefresh(lastUpdated: updated, lastAttempt: attempted),
            now.addingTimeInterval(1_170)
        )
    }

    func testInvalidIntervalFallsBackToDefault() {
        XCTAssertEqual(WeatherAutoRefreshPolicy(interval: 0).interval, 1_200)
        XCTAssertEqual(WeatherAutoRefreshPolicy(interval: -.infinity).interval, 1_200)
        XCTAssertEqual(WeatherAutoRefreshPolicy(interval: 90).interval, 90)
    }
}
