import XCTest
import HealthKit
@testable import Mindnight

final class TimeAndHealthMappingTests: XCTestCase {
    func testISO8601IncludesOffsetAndLocalDateUsesDeviceZone() {
        let zone = TimeZone(identifier: "Australia/Sydney")!
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 21
        components.hour = 22
        components.minute = 15
        let date = TimeFormatting.calendar(timeZone: zone).date(from: components)!

        let stamp = TimeFormatting.iso8601WithOffset(for: date, timeZone: zone)
        XCTAssertTrue(stamp.contains("2026-12-21T22:15:00"))
        XCTAssertTrue(stamp.contains("+11:00") || stamp.contains("+10:00"))
        XCTAssertEqual(TimeFormatting.localDateString(for: date, timeZone: zone), "2026-12-21")
    }

    func testNightEventAfterMidnightUsesThatMorningDate() {
        let zone = TimeZone(identifier: "Australia/Sydney")!
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 22
        components.hour = 2
        components.minute = 10
        let date = TimeFormatting.calendar(timeZone: zone).date(from: components)!
        XCTAssertEqual(TimeFormatting.morningLocalDate(forNightEvent: date, timeZone: zone), "2026-12-22")
    }

    func testSkippedMedicationIsDistinctFromUnknown() {
        XCTAssertEqual(HealthKitMapping.logStatus(from: .taken), .taken)
        XCTAssertEqual(HealthKitMapping.logStatus(from: .skipped), .skipped)
        XCTAssertEqual(HealthKitMapping.logStatus(from: .snoozed), .unknown)
        XCTAssertEqual(HealthKitMapping.logStatus(from: .notInteracted), .unknown)
        XCTAssertEqual(HealthKitMapping.logStatus(from: .notLogged), .unknown)
        XCTAssertEqual(HealthKitMapping.logStatus(from: .notificationNotSent), .unknown)
    }

    func testMedicationUnitsAreNotConvertedToMilligrams() {
        XCTAssertEqual(HealthKitMapping.unitString(.count()), "count")
        XCTAssertNotEqual(HealthKitMapping.unitString(.count()), "mg")
    }

    func testBloodPressureCorrelationIsNotInAuthorizableReadTypes() {
        let types = HealthKitMapping.authorizableReadTypes
        XCTAssertFalse(types.contains(where: { $0 is HKCorrelationType }))
        XCTAssertFalse(HealthKitMapping.isAuthorizableReadType(HKCorrelationType(.bloodPressure)))
        XCTAssertTrue(types.contains(HKQuantityType(.bloodPressureSystolic)))
        XCTAssertTrue(types.contains(HKQuantityType(.bloodPressureDiastolic)))
    }

    func testAuthorizableReadTypesAreRequestedAsOneCombinedSet() {
        let types = HealthKitMapping.authorizableReadTypes.filter(HealthKitMapping.isAuthorizableReadType)
        // Every launch must request this full set in one call — not one identifier per launch.
        XCTAssertGreaterThanOrEqual(types.count, 8)
        XCTAssertEqual(types.count, Set(types).count)
        XCTAssertFalse(types.contains(where: { $0 is HKCorrelationType }))
    }

    func testArtigeSuggestionIsPrefillOnlyAndNotUniversalDefault() {
        let suggestion = MedicationStrengthSuggestions.artigeSuggestion(
            conceptIdentifier: "c1",
            displayName: "Artige",
            nickname: nil
        )
        XCTAssertEqual(suggestion?.suggestedLabel, "Artige 10 mg per tablet")
        XCTAssertEqual(suggestion?.isConfirmed, false)
        XCTAssertNil(
            MedicationStrengthSuggestions.artigeSuggestion(
                conceptIdentifier: "c2",
                displayName: "Other medication",
                nickname: nil
            )
        )
    }

    func testStepsDistinguishMissingZeroAndPartial() {
        XCTAssertEqual(HealthKitMapping.stepAvailability(sum: nil, isToday: false), .missing)
        XCTAssertEqual(HealthKitMapping.stepAvailability(sum: 0, isToday: false), .zero)
        XCTAssertEqual(HealthKitMapping.stepAvailability(sum: 1200, isToday: false), .present)
        XCTAssertEqual(HealthKitMapping.stepAvailability(sum: 1200, isToday: true), .partial)
        XCTAssertEqual(HealthKitMapping.stepAvailability(sum: nil, isToday: true), .missing)
    }

    func testCSVEscapesCommas() {
        XCTAssertEqual(ExportService.csvEscape("plain"), "plain")
        XCTAssertEqual(ExportService.csvEscape("a,b"), "\"a,b\"")
    }
}
