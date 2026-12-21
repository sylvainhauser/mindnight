import XCTest
@testable import Mindnight

@MainActor
final class ExportPrivacyTests: XCTestCase {
    func testSIsOmittedFromExportByDefault() {
        let evening = CheckIn(kind: .evening)
        evening.sStatus = .yes
        evening.workStress = .three
        evening.mood = 4

        let exported = ExportService.exportCheckIn(evening, includeS: false)
        XCTAssertNil(exported.s)
        XCTAssertEqual(exported.workStress?.status, "3")
        XCTAssertEqual(exported.workStress?.score, 3)
        XCTAssertEqual(exported.mood?.value, 4)
    }

    func testSIsIncludedOnlyWhenConfigured() {
        let evening = CheckIn(kind: .evening)
        evening.sStatus = .no

        let exported = ExportService.exportCheckIn(evening, includeS: true)
        XCTAssertEqual(exported.s, "no")
    }

    func testMissingSIsNotExportedAsNo() {
        let evening = CheckIn(kind: .evening)
        XCTAssertNil(evening.sStatus)

        let exported = ExportService.exportCheckIn(evening, includeS: true)
        XCTAssertEqual(exported.s, OptionalYesNo.notRecorded.rawValue)
        XCTAssertNotEqual(exported.s, OptionalYesNo.no.rawValue)
    }

    func testWorkStressKeepsNotWorkdaySeparateFromNotRecorded() {
        XCTAssertNil(WorkStressValue.notWorkday.numericScore)
        XCTAssertNil(WorkStressValue.notRecorded.numericScore)
        XCTAssertEqual(WorkStressValue.four.numericScore, 4)
        XCTAssertNotEqual(WorkStressValue.notWorkday.rawValue, WorkStressValue.notRecorded.rawValue)
    }

    func testJSONKeepsNullsAndOmitsSByDefault() throws {
        let evening = CheckIn(kind: .evening)
        evening.mood = 2
        let payload = HealthLogExport(
            schemaVersion: 1,
            exportedAt: "2026-12-21T22:00:00+11:00",
            timeZone: "Australia/Sydney",
            includeS: false,
            checkIns: [ExportService.exportCheckIn(evening, includeS: false)],
            nightEvents: [],
            daytimeEvents: [],
            medicationDoses: [],
            workouts: [],
            dailySteps: [
                DailyStepsExport(
                    localDate: "2026-12-21",
                    timeZone: "Australia/Sydney",
                    utcOffsetSeconds: 39600,
                    source: "HealthKit",
                    stepCount: nil,
                    availability: "missing"
                )
            ]
        )

        let data = try ExportService.encodeJSONObject(ExportService.jsonObject(from: payload))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let checkIns = try XCTUnwrap(object["checkIns"] as? [[String: Any]])
        let first = try XCTUnwrap(checkIns.first)
        XCTAssertNil(first["s"])
        XCTAssertTrue(first["bedtime"] is NSNull)
        XCTAssertEqual(object["timeZone"] as? String, "Australia/Sydney")

        let steps = try XCTUnwrap(object["dailySteps"] as? [[String: Any]])
        XCTAssertTrue(steps.first?["stepCount"] is NSNull)
        XCTAssertEqual(steps.first?["availability"] as? String, "missing")
    }

    func testCSVOmitsSUnlessIncluded() {
        let evening = CheckIn(kind: .evening)
        evening.sStatus = .yes
        let hidden = HealthLogExport(
            schemaVersion: 1,
            exportedAt: "2026-12-21T22:00:00+11:00",
            timeZone: "Australia/Sydney",
            includeS: false,
            checkIns: [ExportService.exportCheckIn(evening, includeS: false)],
            nightEvents: [],
            daytimeEvents: [],
            medicationDoses: [],
            workouts: [],
            dailySteps: []
        )
        let shown = HealthLogExport(
            schemaVersion: 1,
            exportedAt: hidden.exportedAt,
            timeZone: hidden.timeZone,
            includeS: true,
            checkIns: [ExportService.exportCheckIn(evening, includeS: true)],
            nightEvents: [],
            daytimeEvents: [],
            medicationDoses: [],
            workouts: [],
            dailySteps: []
        )

        let hiddenCSV = String(data: ExportService.csvData(from: hidden), encoding: .utf8) ?? ""
        let shownCSV = String(data: ExportService.csvData(from: shown), encoding: .utf8) ?? ""
        XCTAssertFalse(hiddenCSV.contains(",S,"))
        XCTAssertTrue(shownCSV.contains(",S,yes,"))
    }
}
