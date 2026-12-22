import XCTest
@testable import Mindnight

@MainActor
final class ExportPrivacyTests: XCTestCase {
    func testCustomLabelIsOmittedFromExportByDefault() {
        let evening = CheckIn(kind: .evening)
        evening.customLabelStatus = .yes
        evening.workStress = .three
        evening.mood = 4

        let exported = ExportService.exportCheckIn(evening, includeCustomLabel: false, customLabelName: "Night walk")
        XCTAssertNil(exported.customLabelValue)
        XCTAssertNil(exported.customLabelName)
        XCTAssertEqual(exported.workStress?.status, "3")
        XCTAssertEqual(exported.workStress?.score, 3)
        XCTAssertEqual(exported.mood?.value, 4)
    }

    func testCustomLabelIsIncludedOnlyWhenConfigured() {
        let evening = CheckIn(kind: .evening)
        evening.customLabelStatus = .no

        let exported = ExportService.exportCheckIn(evening, includeCustomLabel: true, customLabelName: "Night walk")
        XCTAssertEqual(exported.customLabelValue, "no")
        XCTAssertEqual(exported.customLabelName, "Night walk")
    }

    func testMissingCustomLabelIsNotExportedAsNo() {
        let evening = CheckIn(kind: .evening)
        XCTAssertNil(evening.customLabelStatus)

        let exported = ExportService.exportCheckIn(evening, includeCustomLabel: true, customLabelName: "Night walk")
        XCTAssertEqual(exported.customLabelValue, OptionalYesNo.notRecorded.rawValue)
        XCTAssertNotEqual(exported.customLabelValue, OptionalYesNo.no.rawValue)
    }

    func testCustomLabelNameIsTrimmedAndCappedAt24Characters() {
        XCTAssertEqual(CustomLabel.normalizedName("  Night walk  "), "Night walk")
        XCTAssertEqual(CustomLabel.normalizedName("   "), "")
        XCTAssertEqual(CustomLabel.maxNameLength, 24)
        XCTAssertEqual(CustomLabel.normalizedName("abcdefghijklmnopqrstuvwxyz").count, 24)
        XCTAssertEqual(CustomLabel.cappedTyping("abcdefghijklmnopqrstuvwxyz").count, 24)
    }

    func testLegacySValuesMigrateOntoTheCustomField() {
        let evening = CheckIn(kind: .evening)
        evening.sStatusRaw = OptionalYesNo.yes.rawValue
        XCTAssertEqual(evening.customLabelStatus, .yes)

        CustomLabel.migrate(evening)
        XCTAssertEqual(evening.customLabelStatusRaw, OptionalYesNo.yes.rawValue)
        XCTAssertNil(evening.sStatusRaw)
        XCTAssertEqual(evening.customLabelStatus, .yes)
    }

    func testWorkStressKeepsNotWorkdaySeparateFromNotRecorded() {
        XCTAssertNil(WorkStressValue.notWorkday.numericScore)
        XCTAssertNil(WorkStressValue.notRecorded.numericScore)
        XCTAssertEqual(WorkStressValue.four.numericScore, 4)
        XCTAssertNotEqual(WorkStressValue.notWorkday.rawValue, WorkStressValue.notRecorded.rawValue)
    }

    func testJSONKeepsNullsAndOmitsCustomLabelByDefault() throws {
        let evening = CheckIn(kind: .evening)
        evening.mood = 2
        evening.customLabelStatus = .yes
        let payload = HealthLogExport(
            schemaVersion: TimeFormatting.schemaVersion,
            exportedAt: "2026-12-21T22:00:00+11:00",
            timeZone: "Australia/Sydney",
            includeCustomLabel: false,
            checkIns: [ExportService.exportCheckIn(evening, includeCustomLabel: false, customLabelName: "Night walk")],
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
        XCTAssertNil(first["S"])
        XCTAssertNil(first["Night walk"])
        XCTAssertTrue(first["bedtime"] is NSNull)
        XCTAssertEqual(object["timeZone"] as? String, "Australia/Sydney")
        XCTAssertEqual(object["schemaVersion"] as? Int, 3)
        XCTAssertEqual(object["includeCustomLabel"] as? Bool, false)

        let steps = try XCTUnwrap(object["dailySteps"] as? [[String: Any]])
        XCTAssertTrue(steps.first?["stepCount"] is NSNull)
        XCTAssertEqual(steps.first?["availability"] as? String, "missing")
    }

    func testCSVOmitsCustomLabelUnlessIncluded() {
        let evening = CheckIn(kind: .evening)
        evening.customLabelStatus = .yes
        let hidden = HealthLogExport(
            schemaVersion: TimeFormatting.schemaVersion,
            exportedAt: "2026-12-21T22:00:00+11:00",
            timeZone: "Australia/Sydney",
            includeCustomLabel: false,
            checkIns: [ExportService.exportCheckIn(evening, includeCustomLabel: false, customLabelName: "Night walk")],
            nightEvents: [],
            daytimeEvents: [],
            medicationDoses: [],
            workouts: [],
            dailySteps: []
        )
        let shown = HealthLogExport(
            schemaVersion: TimeFormatting.schemaVersion,
            exportedAt: hidden.exportedAt,
            timeZone: hidden.timeZone,
            includeCustomLabel: true,
            customLabelName: "Night walk",
            checkIns: [ExportService.exportCheckIn(evening, includeCustomLabel: true, customLabelName: "Night walk")],
            nightEvents: [],
            daytimeEvents: [],
            medicationDoses: [],
            workouts: [],
            dailySteps: []
        )

        let hiddenCSV = String(data: ExportService.csvData(from: hidden), encoding: .utf8) ?? ""
        let shownCSV = String(data: ExportService.csvData(from: shown), encoding: .utf8) ?? ""
        XCTAssertFalse(hiddenCSV.contains(",S,"))
        XCTAssertFalse(hiddenCSV.contains(",Night walk,"))
        XCTAssertTrue(shownCSV.contains(",Night walk,yes,"))
        XCTAssertFalse(shownCSV.contains(",S,yes,"))
    }

    func testCustomLabelExportUsesTheUsersNameWhenIncludeIsOn() throws {
        let evening = CheckIn(kind: .evening)
        evening.customLabelStatus = .yes
        let omitted = ExportService.exportCheckIn(evening, includeCustomLabel: false, customLabelName: "Night walk")
        let included = ExportService.exportCheckIn(evening, includeCustomLabel: true, customLabelName: "Night walk")

        XCTAssertNil(omitted.customLabelValue)
        XCTAssertEqual(included.customLabelName, "Night walk")
        XCTAssertEqual(included.customLabelValue, "yes")

        let omittedJSON = ExportService.jsonObject(from: HealthLogExport(
            schemaVersion: TimeFormatting.schemaVersion,
            exportedAt: "2026-12-21T22:00:00+11:00",
            timeZone: "Australia/Sydney",
            includeCustomLabel: false,
            checkIns: [omitted],
            nightEvents: [],
            daytimeEvents: [],
            medicationDoses: [],
            workouts: [],
            dailySteps: []
        ))
        let includedJSON = ExportService.jsonObject(from: HealthLogExport(
            schemaVersion: TimeFormatting.schemaVersion,
            exportedAt: "2026-12-21T22:00:00+11:00",
            timeZone: "Australia/Sydney",
            includeCustomLabel: true,
            customLabelName: "Night walk",
            checkIns: [included],
            nightEvents: [],
            daytimeEvents: [],
            medicationDoses: [],
            workouts: [],
            dailySteps: []
        ))

        let omittedCheckIn = try XCTUnwrap((omittedJSON["checkIns"] as? [[String: Any]])?.first)
        let includedCheckIn = try XCTUnwrap((includedJSON["checkIns"] as? [[String: Any]])?.first)
        XCTAssertNil(omittedCheckIn["Night walk"])
        XCTAssertNil(omittedCheckIn["s"])
        XCTAssertEqual(includedCheckIn["Night walk"] as? String, "yes")
        XCTAssertNil(includedCheckIn["s"])
        XCTAssertNil(includedCheckIn["S"])
    }

    func testEmptyCustomLabelNameOmitsExportEvenWhenIncludeIsOn() {
        let evening = CheckIn(kind: .evening)
        evening.customLabelStatus = .yes
        let exported = ExportService.exportCheckIn(evening, includeCustomLabel: true, customLabelName: "   ")
        XCTAssertNil(exported.customLabelValue)
        XCTAssertNil(exported.customLabelName)

        let options = ExportOptions(includeCustomLabel: true, customLabelName: "")
        XCTAssertFalse(options.includeCustomLabel)
    }

    func testCustomLabelSettingsDefaultToHiddenAndOmitted() {
        let suite = "mindnight.tests.customLabel.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.customLabelName, "")
        XCTAssertFalse(settings.showCustomLabelField)
        XCTAssertFalse(settings.includeCustomLabelInExport)
        XCTAssertFalse(settings.isCustomLabelVisible)
        XCTAssertFalse(settings.shouldIncludeCustomLabelInExport)
        defaults.removePersistentDomain(forName: suite)
    }

    func testSkippedDoseDoesNotExportComputedMilligrams() {
        let dose = MedicationDose(
            healthKitUUID: "dose-1",
            occurredAt: Date(),
            scheduledAt: nil,
            conceptIdentifier: "artige",
            medicationDisplayName: "Artige",
            medicationNickname: "Artige",
            status: .skipped,
            healthKitStatusRaw: "skipped",
            doseQuantity: 1,
            scheduledDoseQuantity: 1,
            unit: "count",
            scheduleType: "schedule",
            sourceName: "Health"
        )
        let mapping = MedicationStrengthMapping(
            conceptIdentifier: "artige",
            medicationLabel: "Artige",
            milligramsPerCount: 10,
            isConfirmed: true,
            suggestedLabel: "Artige 10 mg per tablet"
        )
        let exported = ExportService.exportDose(dose, mapping: mapping)
        XCTAssertFalse(exported.countsAsTaken)
        XCTAssertNil(exported.computedDoseMilligrams)
        XCTAssertEqual(exported.doseQuantity, 1)
        XCTAssertEqual(exported.medicationNickname, "Artige")
    }

    func testConfirmedCountMappingExportsMilligramsOnlyWhenTaken() {
        let dose = MedicationDose(
            healthKitUUID: "dose-2",
            occurredAt: Date(),
            scheduledAt: nil,
            conceptIdentifier: "artige",
            medicationDisplayName: "Methylphenidate",
            medicationNickname: "Artige",
            status: .taken,
            healthKitStatusRaw: "taken",
            doseQuantity: 1,
            scheduledDoseQuantity: 1,
            unit: "count",
            scheduleType: "schedule",
            sourceName: "Health"
        )
        let mapping = MedicationStrengthMapping(
            conceptIdentifier: "artige",
            medicationLabel: "Artige",
            milligramsPerCount: 10,
            isConfirmed: true,
            suggestedLabel: "Artige 10 mg per tablet"
        )
        let exported = ExportService.exportDose(dose, mapping: mapping)
        XCTAssertEqual(exported.computedDoseMilligrams, 10)
        XCTAssertEqual(exported.medicationDisplayName, "Methylphenidate")
        XCTAssertEqual(exported.medicationNickname, "Artige")
        XCTAssertFalse(MedicationNaming.isGenericPlaceholder(exported.medicationName))
    }

    func testUnconfirmedMappingDoesNotExportMilligrams() {
        let dose = MedicationDose(
            healthKitUUID: "dose-3",
            occurredAt: Date(),
            scheduledAt: nil,
            conceptIdentifier: "artige",
            medicationDisplayName: "Artige",
            medicationNickname: nil,
            status: .taken,
            healthKitStatusRaw: "taken",
            doseQuantity: 1,
            scheduledDoseQuantity: 1,
            unit: "count",
            scheduleType: "schedule",
            sourceName: "Health"
        )
        let mapping = MedicationStrengthMapping(
            conceptIdentifier: "artige",
            medicationLabel: "Artige",
            milligramsPerCount: 10,
            isConfirmed: false,
            suggestedLabel: "Artige 10 mg per tablet"
        )
        let exported = ExportService.exportDose(dose, mapping: mapping)
        XCTAssertNil(exported.computedDoseMilligrams)
        XCTAssertFalse(exported.strengthMappingConfirmed)
    }
}
