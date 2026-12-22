import Foundation
import SwiftData

struct ExportOptions {
    var includeCustomLabel: Bool
    var customLabelName: String
    var startDate: Date?
    var endDate: Date?
    var timeZone: TimeZone
    var strengthMappings: [MedicationStrengthMapping]

    init(
        includeCustomLabel: Bool = false,
        customLabelName: String = "",
        startDate: Date? = nil,
        endDate: Date? = nil,
        timeZone: TimeZone = .current,
        strengthMappings: [MedicationStrengthMapping] = []
    ) {
        self.customLabelName = CustomLabel.normalizedName(customLabelName)
        self.includeCustomLabel = includeCustomLabel && !self.customLabelName.isEmpty
        self.startDate = startDate
        self.endDate = endDate
        self.timeZone = timeZone
        self.strengthMappings = strengthMappings
    }
}

struct ExportPackage {
    var json: Foundation.Data
    var csv: Foundation.Data
    var metadata: Foundation.Data
}

enum ExportService {
    @MainActor
    static func build(from context: ModelContext, options: ExportOptions) throws -> ExportPackage {
        let payload = try snapshot(from: context, options: options)
        let jsonBytes = try encodeJSONObject(jsonObject(from: payload))
        let csvBytes = makeCSVData(from: payload)
        let metadataBytes = try encodeJSONObject([
            "schemaVersion": TimeFormatting.schemaVersion,
            "exportedAt": TimeFormatting.iso8601WithOffset(for: Date(), timeZone: options.timeZone),
            "timeZone": options.timeZone.identifier,
            "includeCustomLabel": options.includeCustomLabel,
            "rangeStart": jsonValue(options.startDate.map { TimeFormatting.iso8601WithOffset(for: $0, timeZone: options.timeZone) }),
            "rangeEnd": jsonValue(options.endDate.map { TimeFormatting.iso8601WithOffset(for: $0, timeZone: options.timeZone) }),
            "files": ["health_log.json", "health_log.csv"]
        ])
        return ExportPackage(json: jsonBytes, csv: csvBytes, metadata: metadataBytes)
    }

    static func writeTemporaryFiles(_ package: ExportPackage) throws -> [URL] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MindnightExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let jsonURL = directory.appendingPathComponent("health_log.json")
        let csvURL = directory.appendingPathComponent("health_log.csv")
        let metadataURL = directory.appendingPathComponent("export_metadata.json")
        try package.json.write(to: jsonURL, options: .atomic)
        try package.csv.write(to: csvURL, options: .atomic)
        try package.metadata.write(to: metadataURL, options: .atomic)
        return [jsonURL, csvURL, metadataURL]
    }

    @MainActor
    static func snapshot(from context: ModelContext, options: ExportOptions) throws -> HealthLogExport {
        let checkIns = try context.fetch(FetchDescriptor<CheckIn>(sortBy: [SortDescriptor(\.occurredAt)]))
        let nights = try context.fetch(FetchDescriptor<NightEvent>(sortBy: [SortDescriptor(\.occurredAt)]))
        let days = try context.fetch(FetchDescriptor<DaytimeEvent>(sortBy: [SortDescriptor(\.occurredAt)]))
        let doses = try context.fetch(FetchDescriptor<MedicationDose>(sortBy: [SortDescriptor(\.occurredAt)]))
        let workouts = try context.fetch(FetchDescriptor<WorkoutRecord>(sortBy: [SortDescriptor(\.startedAt)]))
        let steps = try context.fetch(FetchDescriptor<DailySteps>(sortBy: [SortDescriptor(\.localDate)]))
        let resting = try context.fetch(FetchDescriptor<DailyRestingHeartRate>(sortBy: [SortDescriptor(\.localDate)]))
        let hrv = try context.fetch(FetchDescriptor<DailyHRV>(sortBy: [SortDescriptor(\.localDate)]))
        let exercise = try context.fetch(FetchDescriptor<DailyExerciseMinutes>(sortBy: [SortDescriptor(\.localDate)]))
        let bloodPressure = try context.fetch(FetchDescriptor<BloodPressureSample>(sortBy: [SortDescriptor(\.occurredAt)]))
        let sleep = try context.fetch(FetchDescriptor<SleepAnalysisSample>(sortBy: [SortDescriptor(\.startedAt)]))

        let mappingByConcept = Dictionary(uniqueKeysWithValues: options.strengthMappings.map { ($0.conceptIdentifier, $0) })

        // HealthKit dose UUIDs are unique in storage; keep first occurrence only in export.
        var seenDoseIDs = Set<String>()
        let uniqueDoses = doses.filter { dose in
            if seenDoseIDs.contains(dose.healthKitUUID) { return false }
            seenDoseIDs.insert(dose.healthKitUUID)
            return true
        }

        return HealthLogExport(
            schemaVersion: TimeFormatting.schemaVersion,
            exportedAt: TimeFormatting.iso8601WithOffset(for: Date(), timeZone: options.timeZone),
            timeZone: options.timeZone.identifier,
            includeCustomLabel: options.includeCustomLabel,
            customLabelName: options.includeCustomLabel ? options.customLabelName : "",
            checkIns: checkIns.filter { inRange($0.occurredAt, options: options) }.map {
                exportCheckIn($0, includeCustomLabel: options.includeCustomLabel, customLabelName: options.customLabelName)
            },
            nightEvents: nights.filter { inRange($0.occurredAt, options: options) }.map(exportNight),
            daytimeEvents: days.filter { inRange($0.occurredAt, options: options) }.map(exportDay),
            medicationDoses: uniqueDoses.filter { inRange($0.occurredAt, options: options) }.map { exportDose($0, mapping: mappingByConcept[$0.conceptIdentifier]) },
            workouts: workouts.filter { inRange($0.startedAt, options: options) }.map(exportWorkout),
            dailySteps: steps.filter { dayInRange($0.localDate, options: options) }.map(exportSteps),
            dailyRestingHeartRate: resting.filter { dayInRange($0.localDate, options: options) }.map(exportResting),
            dailyHRV: hrv.filter { dayInRange($0.localDate, options: options) }.map(exportHRV),
            dailyExerciseMinutes: exercise.filter { dayInRange($0.localDate, options: options) }.map(exportExercise),
            bloodPressure: bloodPressure.filter { inRange($0.occurredAt, options: options) }.map(exportBloodPressure),
            sleepAnalysis: sleep.filter { inRange($0.startedAt, options: options) }.map(exportSleep)
        )
    }

    static func exportCheckIn(_ checkIn: CheckIn, includeCustomLabel: Bool, customLabelName: String = "") -> CheckInExport {
        var record = CheckInExport(
            id: checkIn.id.uuidString,
            kind: checkIn.kind.rawValue,
            createdAt: stamp(checkIn.createdAt, timeZone: checkIn.timeZoneIdentifier),
            updatedAt: stamp(checkIn.updatedAt, timeZone: checkIn.timeZoneIdentifier),
            occurredAt: stamp(checkIn.occurredAt, timeZone: checkIn.timeZoneIdentifier),
            localDate: checkIn.localDate,
            timeZone: checkIn.timeZoneIdentifier,
            utcOffsetSeconds: checkIn.utcOffsetSeconds,
            source: "manual",
            bedtime: checkIn.bedtime.map { stamp($0, timeZone: checkIn.timeZoneIdentifier) },
            wakeTime: checkIn.wakeTime.map { stamp($0, timeZone: checkIn.timeZoneIdentifier) },
            awakeningCount: checkIn.awakeningCount,
            minutesAwake: checkIn.minutesAwake,
            sleepQuality: scale(checkIn.sleepQuality, name: "sleepQuality"),
            morningEnergy: scale(checkIn.morningEnergy, name: "morningEnergy"),
            morningNote: emptyToNil(checkIn.morningNote),
            mentalWorkload: scale(checkIn.mentalWorkload, name: "mentalWorkload"),
            focus: scale(checkIn.focus, name: "focus"),
            mentalRestlessness: scale(checkIn.mentalRestlessness, name: "mentalRestlessness"),
            physicalFatigue: scale(checkIn.physicalFatigue, name: "physicalFatigue"),
            mood: scale(checkIn.mood, name: "mood"),
            workStress: checkIn.kind == .evening ? workStressExport(checkIn.workStress) : nil,
            personalProjectIntensity: checkIn.kind == .evening ? (checkIn.personalProjectIntensity?.rawValue ?? PersonalProjectIntensity.notRecorded.rawValue) : nil,
            adhdMedicationBenefit: checkIn.kind == .evening ? adhdBenefitExport(checkIn.adhdMedicationBenefit) : nil,
            alcohol: checkIn.kind == .evening ? alcoholExport(checkIn) : nil,
            eveningNote: emptyToNil(checkIn.eveningNote),
            suggestedBedtime: checkIn.suggestedBedtime.map { stamp($0, timeZone: checkIn.timeZoneIdentifier) },
            customLabelName: nil,
            customLabelValue: nil
        )
        let exportName = CustomLabel.normalizedName(customLabelName)
        if includeCustomLabel, !exportName.isEmpty, checkIn.kind == .evening {
            record.customLabelName = exportName
            record.customLabelValue = checkIn.customLabelStatus?.rawValue ?? OptionalYesNo.notRecorded.rawValue
        }
        return record
    }

    private static func exportNight(_ event: NightEvent) -> NightEventExport {
        NightEventExport(
            id: event.id.uuidString,
            createdAt: stamp(event.createdAt, timeZone: event.timeZoneIdentifier),
            updatedAt: stamp(event.updatedAt, timeZone: event.timeZoneIdentifier),
            occurredAt: stamp(event.occurredAt, timeZone: event.timeZoneIdentifier),
            localDate: event.localDate,
            timeZone: event.timeZoneIdentifier,
            utcOffsetSeconds: event.utcOffsetSeconds,
            source: "manual",
            tags: event.tags,
            returnToSleepAt: event.returnToSleepAt.map { stamp($0, timeZone: event.timeZoneIdentifier) },
            note: emptyToNil(event.note)
        )
    }

    private static func exportDay(_ event: DaytimeEvent) -> DaytimeEventExport {
        DaytimeEventExport(
            id: event.id.uuidString,
            createdAt: stamp(event.createdAt, timeZone: event.timeZoneIdentifier),
            updatedAt: stamp(event.updatedAt, timeZone: event.timeZoneIdentifier),
            occurredAt: stamp(event.occurredAt, timeZone: event.timeZoneIdentifier),
            localDate: event.localDate,
            timeZone: event.timeZoneIdentifier,
            utcOffsetSeconds: event.utcOffsetSeconds,
            source: "manual",
            tags: event.tags,
            intensity: event.intensity,
            note: emptyToNil(event.note),
            context: emptyToNil(event.context)
        )
    }

    static func exportDose(_ dose: MedicationDose, mapping: MedicationStrengthMapping?) -> MedicationDoseExport {
        let displayName = dose.medicationDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nickname = dose.medicationNickname?.trimmingCharacters(in: .whitespacesAndNewlines)
        let legacy = dose.medicationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeDisplay = MedicationNaming.isGenericPlaceholder(displayName) ? (MedicationNaming.isGenericPlaceholder(legacy) ? "" : legacy) : displayName
        let safeNickname = (nickname?.isEmpty == false) ? nickname : nil
        let preferred = MedicationNaming.preferredLabel(displayName: safeDisplay, nickname: safeNickname)
        let computed = MedicationStrengthSuggestions.computedMilligrams(
            quantity: dose.doseQuantity,
            unit: dose.unit,
            status: dose.status,
            mapping: mapping
        )

        return MedicationDoseExport(
            id: dose.healthKitUUID,
            occurredAt: stamp(dose.occurredAt, timeZone: dose.timeZoneIdentifier),
            scheduledAt: dose.scheduledAt.map { stamp($0, timeZone: dose.timeZoneIdentifier) },
            localDate: dose.localDate,
            timeZone: dose.timeZoneIdentifier,
            utcOffsetSeconds: dose.utcOffsetSeconds,
            source: "HealthKit",
            medicationName: preferred ?? safeDisplay,
            medicationDisplayName: safeDisplay,
            medicationNickname: safeNickname,
            conceptIdentifier: dose.conceptIdentifier,
            status: dose.statusRaw,
            healthKitStatus: dose.healthKitStatusRaw,
            countsAsTaken: dose.status == .taken,
            doseQuantity: dose.doseQuantity,
            scheduledDoseQuantity: dose.scheduledDoseQuantity,
            unit: dose.unit,
            computedDoseMilligrams: computed,
            strengthMappingConfirmed: mapping?.isConfirmed == true,
            scheduleType: dose.scheduleType,
            sourceName: dose.sourceName
        )
    }

    private static func exportWorkout(_ workout: WorkoutRecord) -> WorkoutExport {
        WorkoutExport(
            id: workout.healthKitUUID,
            startedAt: stamp(workout.startedAt, timeZone: workout.timeZoneIdentifier),
            endedAt: stamp(workout.endedAt, timeZone: workout.timeZoneIdentifier),
            durationSeconds: workout.durationSeconds,
            localDate: workout.localDate,
            timeZone: workout.timeZoneIdentifier,
            utcOffsetSeconds: workout.utcOffsetSeconds,
            source: "HealthKit",
            activityName: workout.activityName,
            sourceName: workout.sourceName,
            averageHeartRateBPM: workout.averageHeartRateBPM,
            maxHeartRateBPM: workout.maxHeartRateBPM,
            heartRateAvailability: workout.heartRateAvailabilityRaw,
            heartRateUnit: "count/min"
        )
    }

    private static func exportSteps(_ steps: DailySteps) -> DailyStepsExport {
        DailyStepsExport(
            localDate: steps.localDate,
            timeZone: steps.timeZoneIdentifier,
            utcOffsetSeconds: steps.utcOffsetSeconds,
            source: steps.source,
            stepCount: steps.stepCount,
            availability: steps.availabilityRaw
        )
    }

    private static func exportResting(_ row: DailyRestingHeartRate) -> DailyRestingHeartRateExport {
        DailyRestingHeartRateExport(
            localDate: row.localDate,
            timeZone: row.timeZoneIdentifier,
            utcOffsetSeconds: row.utcOffsetSeconds,
            source: row.source,
            sourceName: row.sourceName,
            bpm: row.bpm,
            unit: row.unit,
            availability: row.availabilityRaw
        )
    }

    private static func exportHRV(_ row: DailyHRV) -> DailyHRVExport {
        DailyHRVExport(
            localDate: row.localDate,
            timeZone: row.timeZoneIdentifier,
            utcOffsetSeconds: row.utcOffsetSeconds,
            source: row.source,
            sourceName: row.sourceName,
            sdnnMilliseconds: row.sdnnMilliseconds,
            unit: row.unit,
            availability: row.availabilityRaw
        )
    }

    private static func exportExercise(_ row: DailyExerciseMinutes) -> DailyExerciseMinutesExport {
        DailyExerciseMinutesExport(
            localDate: row.localDate,
            timeZone: row.timeZoneIdentifier,
            utcOffsetSeconds: row.utcOffsetSeconds,
            source: row.source,
            minutes: row.minutes,
            unit: row.unit,
            availability: row.availabilityRaw
        )
    }

    private static func exportBloodPressure(_ row: BloodPressureSample) -> BloodPressureExport {
        BloodPressureExport(
            id: row.healthKitUUID,
            occurredAt: stamp(row.occurredAt, timeZone: row.timeZoneIdentifier),
            localDate: row.localDate,
            timeZone: row.timeZoneIdentifier,
            utcOffsetSeconds: row.utcOffsetSeconds,
            source: row.source,
            sourceName: row.sourceName,
            systolicMMHg: row.systolicMMHg,
            diastolicMMHg: row.diastolicMMHg,
            unit: row.unit,
            availability: row.availabilityRaw
        )
    }

    private static func exportSleep(_ row: SleepAnalysisSample) -> SleepAnalysisExport {
        SleepAnalysisExport(
            id: row.healthKitUUID,
            startedAt: stamp(row.startedAt, timeZone: row.timeZoneIdentifier),
            endedAt: stamp(row.endedAt, timeZone: row.timeZoneIdentifier),
            localDate: row.localDate,
            timeZone: row.timeZoneIdentifier,
            utcOffsetSeconds: row.utcOffsetSeconds,
            source: row.source,
            sourceName: row.sourceName,
            value: row.valueRaw,
            availability: row.availabilityRaw
        )
    }

    static func csvData(from payload: HealthLogExport) -> Foundation.Data {
        makeCSVData(from: payload)
    }

    static func makeCSVData(from payload: HealthLogExport) -> Foundation.Data {
        var rows = ["type,id,localDate,occurredAt,timeZone,field,value,unit,source"]
        for checkIn in payload.checkIns {
            appendCSV(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "kind", value: checkIn.kind, unit: "", source: checkIn.source)
            appendOptional(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "bedtime", value: checkIn.bedtime, source: checkIn.source)
            appendOptional(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "wakeTime", value: checkIn.wakeTime, source: checkIn.source)
            appendOptional(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "awakeningCount", value: checkIn.awakeningCount.map(String.init), source: checkIn.source)
            appendOptional(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "minutesAwake", value: checkIn.minutesAwake.map(String.init), unit: "min", source: checkIn.source)
            appendScale(&rows, checkIn: checkIn, field: "sleepQuality", scale: checkIn.sleepQuality)
            appendScale(&rows, checkIn: checkIn, field: "morningEnergy", scale: checkIn.morningEnergy)
            appendOptional(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "morningNote", value: checkIn.morningNote, source: checkIn.source)
            appendScale(&rows, checkIn: checkIn, field: "mentalWorkload", scale: checkIn.mentalWorkload)
            appendScale(&rows, checkIn: checkIn, field: "focus", scale: checkIn.focus)
            appendScale(&rows, checkIn: checkIn, field: "mentalRestlessness", scale: checkIn.mentalRestlessness)
            appendScale(&rows, checkIn: checkIn, field: "physicalFatigue", scale: checkIn.physicalFatigue)
            appendScale(&rows, checkIn: checkIn, field: "mood", scale: checkIn.mood)
            if let work = checkIn.workStress {
                appendCSV(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "workStress", value: work.status, unit: work.score.map(String.init) ?? "", source: checkIn.source)
            }
            appendOptional(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "personalProjectIntensity", value: checkIn.personalProjectIntensity, source: checkIn.source)
            if let benefit = checkIn.adhdMedicationBenefit {
                appendCSV(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "adhdMedicationBenefit", value: benefit.status, unit: benefit.score.map(String.init) ?? "", source: checkIn.source)
            }
            if let alcohol = checkIn.alcohol {
                appendCSV(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "alcohol", value: alcohol.status, unit: alcohol.standardDrinks.map { String($0) } ?? "", source: checkIn.source)
            }
            if payload.includeCustomLabel,
               let field = checkIn.customLabelName,
               !field.isEmpty,
               let value = checkIn.customLabelValue {
                appendCSV(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: field, value: value, unit: "", source: checkIn.source)
            }
            appendOptional(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: "eveningNote", value: checkIn.eveningNote, source: checkIn.source)
        }
        for event in payload.nightEvents {
            appendCSV(&rows, type: "nightEvent", id: event.id, localDate: event.localDate, occurredAt: event.occurredAt, timeZone: event.timeZone, field: "tags", value: event.tags.joined(separator: "|"), unit: "", source: event.source)
            appendOptional(&rows, type: "nightEvent", id: event.id, localDate: event.localDate, occurredAt: event.occurredAt, timeZone: event.timeZone, field: "returnToSleepAt", value: event.returnToSleepAt, source: event.source)
        }
        for event in payload.daytimeEvents {
            appendCSV(&rows, type: "daytimeEvent", id: event.id, localDate: event.localDate, occurredAt: event.occurredAt, timeZone: event.timeZone, field: "tags", value: event.tags.joined(separator: "|"), unit: "", source: event.source)
            appendOptional(&rows, type: "daytimeEvent", id: event.id, localDate: event.localDate, occurredAt: event.occurredAt, timeZone: event.timeZone, field: "intensity", value: event.intensity.map(String.init), source: event.source)
        }
        for dose in payload.medicationDoses {
            appendCSV(&rows, type: "medicationDose", id: dose.id, localDate: dose.localDate, occurredAt: dose.occurredAt, timeZone: dose.timeZone, field: "status", value: dose.status, unit: dose.unit, source: dose.source)
            appendCSV(&rows, type: "medicationDose", id: dose.id, localDate: dose.localDate, occurredAt: dose.occurredAt, timeZone: dose.timeZone, field: "countsAsTaken", value: dose.countsAsTaken ? "true" : "false", unit: "", source: dose.source)
            appendOptional(&rows, type: "medicationDose", id: dose.id, localDate: dose.localDate, occurredAt: dose.occurredAt, timeZone: dose.timeZone, field: "doseQuantity", value: dose.doseQuantity.map { String($0) }, unit: dose.unit, source: dose.source)
            appendOptional(&rows, type: "medicationDose", id: dose.id, localDate: dose.localDate, occurredAt: dose.occurredAt, timeZone: dose.timeZone, field: "computedDoseMilligrams", value: dose.computedDoseMilligrams.map { String($0) }, unit: "mg", source: dose.source)
            appendCSV(&rows, type: "medicationDose", id: dose.id, localDate: dose.localDate, occurredAt: dose.occurredAt, timeZone: dose.timeZone, field: "medicationDisplayName", value: dose.medicationDisplayName, unit: "", source: dose.source)
            appendOptional(&rows, type: "medicationDose", id: dose.id, localDate: dose.localDate, occurredAt: dose.occurredAt, timeZone: dose.timeZone, field: "medicationNickname", value: dose.medicationNickname, source: dose.source)
            appendOptional(&rows, type: "medicationDose", id: dose.id, localDate: dose.localDate, occurredAt: dose.occurredAt, timeZone: dose.timeZone, field: "scheduledAt", value: dose.scheduledAt, source: dose.source)
        }
        for workout in payload.workouts {
            appendCSV(&rows, type: "workout", id: workout.id, localDate: workout.localDate, occurredAt: workout.startedAt, timeZone: workout.timeZone, field: "activityName", value: workout.activityName, unit: "", source: workout.source)
            appendCSV(&rows, type: "workout", id: workout.id, localDate: workout.localDate, occurredAt: workout.startedAt, timeZone: workout.timeZone, field: "durationSeconds", value: String(workout.durationSeconds), unit: "s", source: workout.source)
            appendOptional(&rows, type: "workout", id: workout.id, localDate: workout.localDate, occurredAt: workout.startedAt, timeZone: workout.timeZone, field: "averageHeartRateBPM", value: workout.averageHeartRateBPM.map { String($0) }, unit: workout.heartRateUnit, source: workout.source)
            appendOptional(&rows, type: "workout", id: workout.id, localDate: workout.localDate, occurredAt: workout.startedAt, timeZone: workout.timeZone, field: "maxHeartRateBPM", value: workout.maxHeartRateBPM.map { String($0) }, unit: workout.heartRateUnit, source: workout.source)
            appendCSV(&rows, type: "workout", id: workout.id, localDate: workout.localDate, occurredAt: workout.startedAt, timeZone: workout.timeZone, field: "heartRateAvailability", value: workout.heartRateAvailability, unit: "", source: workout.source)
        }
        for steps in payload.dailySteps {
            appendCSV(&rows, type: "dailySteps", id: steps.localDate, localDate: steps.localDate, occurredAt: steps.localDate, timeZone: steps.timeZone, field: "availability", value: steps.availability, unit: "", source: steps.source)
            appendOptional(&rows, type: "dailySteps", id: steps.localDate, localDate: steps.localDate, occurredAt: steps.localDate, timeZone: steps.timeZone, field: "stepCount", value: steps.stepCount.map { String($0) }, unit: "count", source: steps.source)
        }
        for row in payload.dailyRestingHeartRate {
            appendCSV(&rows, type: "dailyRestingHeartRate", id: row.localDate, localDate: row.localDate, occurredAt: row.localDate, timeZone: row.timeZone, field: "availability", value: row.availability, unit: "", source: row.source)
            appendOptional(&rows, type: "dailyRestingHeartRate", id: row.localDate, localDate: row.localDate, occurredAt: row.localDate, timeZone: row.timeZone, field: "bpm", value: row.bpm.map { String($0) }, unit: row.unit, source: row.source)
        }
        for row in payload.dailyHRV {
            appendCSV(&rows, type: "dailyHRV", id: row.localDate, localDate: row.localDate, occurredAt: row.localDate, timeZone: row.timeZone, field: "availability", value: row.availability, unit: "", source: row.source)
            appendOptional(&rows, type: "dailyHRV", id: row.localDate, localDate: row.localDate, occurredAt: row.localDate, timeZone: row.timeZone, field: "sdnnMilliseconds", value: row.sdnnMilliseconds.map { String($0) }, unit: row.unit, source: row.source)
        }
        for row in payload.dailyExerciseMinutes {
            appendCSV(&rows, type: "dailyExerciseMinutes", id: row.localDate, localDate: row.localDate, occurredAt: row.localDate, timeZone: row.timeZone, field: "availability", value: row.availability, unit: "", source: row.source)
            appendOptional(&rows, type: "dailyExerciseMinutes", id: row.localDate, localDate: row.localDate, occurredAt: row.localDate, timeZone: row.timeZone, field: "minutes", value: row.minutes.map { String($0) }, unit: row.unit, source: row.source)
        }
        for row in payload.bloodPressure {
            appendCSV(&rows, type: "bloodPressure", id: row.id, localDate: row.localDate, occurredAt: row.occurredAt, timeZone: row.timeZone, field: "availability", value: row.availability, unit: "", source: row.source)
            appendOptional(&rows, type: "bloodPressure", id: row.id, localDate: row.localDate, occurredAt: row.occurredAt, timeZone: row.timeZone, field: "systolicMMHg", value: row.systolicMMHg.map { String($0) }, unit: row.unit, source: row.source)
            appendOptional(&rows, type: "bloodPressure", id: row.id, localDate: row.localDate, occurredAt: row.occurredAt, timeZone: row.timeZone, field: "diastolicMMHg", value: row.diastolicMMHg.map { String($0) }, unit: row.unit, source: row.source)
        }
        for row in payload.sleepAnalysis {
            appendCSV(&rows, type: "sleepAnalysis", id: row.id, localDate: row.localDate, occurredAt: row.startedAt, timeZone: row.timeZone, field: "value", value: row.value, unit: "", source: row.source)
            appendCSV(&rows, type: "sleepAnalysis", id: row.id, localDate: row.localDate, occurredAt: row.startedAt, timeZone: row.timeZone, field: "endedAt", value: row.endedAt, unit: "", source: row.source)
            appendCSV(&rows, type: "sleepAnalysis", id: row.id, localDate: row.localDate, occurredAt: row.startedAt, timeZone: row.timeZone, field: "availability", value: row.availability, unit: "", source: row.source)
        }
        return rows.joined(separator: "\n").data(using: .utf8) ?? Foundation.Data()
    }

    private static func appendScale(_ rows: inout [String], checkIn: CheckInExport, field: String, scale: ScaleExport?) {
        guard let scale else { return }
        appendCSV(&rows, type: "checkIn.\(checkIn.kind)", id: checkIn.id, localDate: checkIn.localDate, occurredAt: checkIn.occurredAt, timeZone: checkIn.timeZone, field: field, value: String(scale.value), unit: scale.descriptor, source: checkIn.source)
    }

    private static func appendOptional(
        _ rows: inout [String],
        type: String,
        id: String,
        localDate: String,
        occurredAt: String,
        timeZone: String,
        field: String,
        value: String?,
        unit: String = "",
        source: String
    ) {
        guard let value else { return }
        appendCSV(&rows, type: type, id: id, localDate: localDate, occurredAt: occurredAt, timeZone: timeZone, field: field, value: value, unit: unit, source: source)
    }

    private static func appendCSV(
        _ rows: inout [String],
        type: String,
        id: String,
        localDate: String,
        occurredAt: String,
        timeZone: String,
        field: String,
        value: String,
        unit: String,
        source: String
    ) {
        let columns = [type, id, localDate, occurredAt, timeZone, field, value, unit, source].map(csvEscape)
        rows.append(columns.joined(separator: ","))
    }

    static func encodeJSONObject(_ object: Any) throws -> Foundation.Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    static func jsonObject(from payload: HealthLogExport) -> [String: Any] {
        [
            "schemaVersion": payload.schemaVersion,
            "exportedAt": payload.exportedAt,
            "timeZone": payload.timeZone,
            "includeCustomLabel": payload.includeCustomLabel,
            "customLabelName": payload.includeCustomLabel ? payload.customLabelName : NSNull(),
            "checkIns": payload.checkIns.map(jsonObject(from:)),
            "nightEvents": payload.nightEvents.map(jsonObject(from:)),
            "daytimeEvents": payload.daytimeEvents.map(jsonObject(from:)),
            "medicationDoses": payload.medicationDoses.map(jsonObject(from:)),
            "workouts": payload.workouts.map(jsonObject(from:)),
            "dailySteps": payload.dailySteps.map(jsonObject(from:)),
            "dailyRestingHeartRate": payload.dailyRestingHeartRate.map(jsonObject(from:)),
            "dailyHRV": payload.dailyHRV.map(jsonObject(from:)),
            "dailyExerciseMinutes": payload.dailyExerciseMinutes.map(jsonObject(from:)),
            "bloodPressure": payload.bloodPressure.map(jsonObject(from:)),
            "sleepAnalysis": payload.sleepAnalysis.map(jsonObject(from:))
        ]
    }

    private static func jsonObject(from checkIn: CheckInExport) -> [String: Any] {
        var object: [String: Any] = [
            "id": checkIn.id,
            "kind": checkIn.kind,
            "createdAt": checkIn.createdAt,
            "updatedAt": checkIn.updatedAt,
            "occurredAt": checkIn.occurredAt,
            "localDate": checkIn.localDate,
            "timeZone": checkIn.timeZone,
            "utcOffsetSeconds": checkIn.utcOffsetSeconds,
            "source": checkIn.source,
            "bedtime": jsonValue(checkIn.bedtime),
            "wakeTime": jsonValue(checkIn.wakeTime),
            "awakeningCount": jsonValue(checkIn.awakeningCount),
            "minutesAwake": jsonValue(checkIn.minutesAwake),
            "sleepQuality": jsonValue(checkIn.sleepQuality),
            "morningEnergy": jsonValue(checkIn.morningEnergy),
            "morningNote": jsonValue(checkIn.morningNote),
            "mentalWorkload": jsonValue(checkIn.mentalWorkload),
            "focus": jsonValue(checkIn.focus),
            "mentalRestlessness": jsonValue(checkIn.mentalRestlessness),
            "physicalFatigue": jsonValue(checkIn.physicalFatigue),
            "mood": jsonValue(checkIn.mood),
            "workStress": jsonValue(checkIn.workStress),
            "personalProjectIntensity": jsonValue(checkIn.personalProjectIntensity),
            "adhdMedicationBenefit": jsonValue(checkIn.adhdMedicationBenefit),
            "alcohol": jsonValue(checkIn.alcohol),
            "eveningNote": jsonValue(checkIn.eveningNote),
            "suggestedBedtime": jsonValue(checkIn.suggestedBedtime)
        ]
        if let name = checkIn.customLabelName, !name.isEmpty, let value = checkIn.customLabelValue {
            object[name] = value
        }
        return object
    }

    private static func jsonObject(from event: NightEventExport) -> [String: Any] {
        [
            "id": event.id,
            "createdAt": event.createdAt,
            "updatedAt": event.updatedAt,
            "occurredAt": event.occurredAt,
            "localDate": event.localDate,
            "timeZone": event.timeZone,
            "utcOffsetSeconds": event.utcOffsetSeconds,
            "source": event.source,
            "tags": event.tags,
            "returnToSleepAt": jsonValue(event.returnToSleepAt),
            "note": jsonValue(event.note)
        ]
    }

    private static func jsonObject(from event: DaytimeEventExport) -> [String: Any] {
        [
            "id": event.id,
            "createdAt": event.createdAt,
            "updatedAt": event.updatedAt,
            "occurredAt": event.occurredAt,
            "localDate": event.localDate,
            "timeZone": event.timeZone,
            "utcOffsetSeconds": event.utcOffsetSeconds,
            "source": event.source,
            "tags": event.tags,
            "intensity": jsonValue(event.intensity),
            "note": jsonValue(event.note),
            "context": jsonValue(event.context)
        ]
    }

    private static func jsonObject(from dose: MedicationDoseExport) -> [String: Any] {
        [
            "id": dose.id,
            "occurredAt": dose.occurredAt,
            "scheduledAt": jsonValue(dose.scheduledAt),
            "localDate": dose.localDate,
            "timeZone": dose.timeZone,
            "utcOffsetSeconds": dose.utcOffsetSeconds,
            "source": dose.source,
            "medicationName": dose.medicationName,
            "medicationDisplayName": dose.medicationDisplayName,
            "medicationNickname": jsonValue(dose.medicationNickname),
            "conceptIdentifier": dose.conceptIdentifier,
            "status": dose.status,
            "healthKitStatus": dose.healthKitStatus,
            "countsAsTaken": dose.countsAsTaken,
            "doseQuantity": jsonValue(dose.doseQuantity),
            "scheduledDoseQuantity": jsonValue(dose.scheduledDoseQuantity),
            "unit": dose.unit,
            "computedDoseMilligrams": jsonValue(dose.computedDoseMilligrams),
            "strengthMappingConfirmed": dose.strengthMappingConfirmed,
            "scheduleType": dose.scheduleType,
            "sourceName": jsonValue(dose.sourceName)
        ]
    }

    private static func jsonObject(from workout: WorkoutExport) -> [String: Any] {
        [
            "id": workout.id,
            "startedAt": workout.startedAt,
            "endedAt": workout.endedAt,
            "durationSeconds": workout.durationSeconds,
            "localDate": workout.localDate,
            "timeZone": workout.timeZone,
            "utcOffsetSeconds": workout.utcOffsetSeconds,
            "source": workout.source,
            "activityName": workout.activityName,
            "sourceName": jsonValue(workout.sourceName),
            "averageHeartRateBPM": jsonValue(workout.averageHeartRateBPM),
            "maxHeartRateBPM": jsonValue(workout.maxHeartRateBPM),
            "heartRateAvailability": workout.heartRateAvailability,
            "heartRateUnit": workout.heartRateUnit
        ]
    }

    private static func jsonObject(from steps: DailyStepsExport) -> [String: Any] {
        [
            "localDate": steps.localDate,
            "timeZone": steps.timeZone,
            "utcOffsetSeconds": steps.utcOffsetSeconds,
            "source": steps.source,
            "stepCount": jsonValue(steps.stepCount),
            "availability": steps.availability
        ]
    }

    private static func jsonObject(from row: DailyRestingHeartRateExport) -> [String: Any] {
        [
            "localDate": row.localDate,
            "timeZone": row.timeZone,
            "utcOffsetSeconds": row.utcOffsetSeconds,
            "source": row.source,
            "sourceName": jsonValue(row.sourceName),
            "bpm": jsonValue(row.bpm),
            "unit": row.unit,
            "availability": row.availability
        ]
    }

    private static func jsonObject(from row: DailyHRVExport) -> [String: Any] {
        [
            "localDate": row.localDate,
            "timeZone": row.timeZone,
            "utcOffsetSeconds": row.utcOffsetSeconds,
            "source": row.source,
            "sourceName": jsonValue(row.sourceName),
            "sdnnMilliseconds": jsonValue(row.sdnnMilliseconds),
            "unit": row.unit,
            "availability": row.availability
        ]
    }

    private static func jsonObject(from row: DailyExerciseMinutesExport) -> [String: Any] {
        [
            "localDate": row.localDate,
            "timeZone": row.timeZone,
            "utcOffsetSeconds": row.utcOffsetSeconds,
            "source": row.source,
            "minutes": jsonValue(row.minutes),
            "unit": row.unit,
            "availability": row.availability
        ]
    }

    private static func jsonObject(from row: BloodPressureExport) -> [String: Any] {
        [
            "id": row.id,
            "occurredAt": row.occurredAt,
            "localDate": row.localDate,
            "timeZone": row.timeZone,
            "utcOffsetSeconds": row.utcOffsetSeconds,
            "source": row.source,
            "sourceName": jsonValue(row.sourceName),
            "systolicMMHg": jsonValue(row.systolicMMHg),
            "diastolicMMHg": jsonValue(row.diastolicMMHg),
            "unit": row.unit,
            "availability": row.availability
        ]
    }

    private static func jsonObject(from row: SleepAnalysisExport) -> [String: Any] {
        [
            "id": row.id,
            "startedAt": row.startedAt,
            "endedAt": row.endedAt,
            "localDate": row.localDate,
            "timeZone": row.timeZone,
            "utcOffsetSeconds": row.utcOffsetSeconds,
            "source": row.source,
            "sourceName": jsonValue(row.sourceName),
            "value": row.value,
            "availability": row.availability
        ]
    }

    private static func jsonValue(_ value: String?) -> Any { value ?? NSNull() }
    private static func jsonValue(_ value: Int?) -> Any { value ?? NSNull() }
    private static func jsonValue(_ value: Double?) -> Any { value ?? NSNull() }
    private static func jsonValue(_ value: ScaleExport?) -> Any {
        guard let value else { return NSNull() }
        return [
            "name": value.name,
            "value": value.value,
            "min": value.min,
            "max": value.max,
            "descriptor": value.descriptor
        ]
    }
    private static func jsonValue(_ value: WorkStressExport?) -> Any {
        guard let value else { return NSNull() }
        return [
            "status": value.status,
            "score": jsonValue(value.score)
        ]
    }
    private static func jsonValue(_ value: ADHDBenefitExport?) -> Any {
        guard let value else { return NSNull() }
        return [
            "status": value.status,
            "score": jsonValue(value.score)
        ]
    }
    private static func jsonValue(_ value: AlcoholExport?) -> Any {
        guard let value else { return NSNull() }
        return [
            "status": value.status,
            "standardDrinks": jsonValue(value.standardDrinks),
            "unit": value.unit
        ]
    }

    static func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }

    private static func inRange(_ date: Date, options: ExportOptions) -> Bool {
        if let start = options.startDate, date < start { return false }
        if let end = options.endDate, date > end { return false }
        return true
    }

    private static func dayInRange(_ localDate: String, options: ExportOptions) -> Bool {
        if options.startDate == nil && options.endDate == nil { return true }
        let formatter = DateFormatter()
        formatter.calendar = TimeFormatting.calendar(timeZone: options.timeZone)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = options.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: localDate) else { return true }
        if let start = options.startDate, date < TimeFormatting.startOfLocalDay(for: start, timeZone: options.timeZone) { return false }
        if let end = options.endDate, date > end { return false }
        return true
    }

    private static func stamp(_ date: Date, timeZone identifier: String) -> String {
        TimeFormatting.iso8601WithOffset(for: date, timeZone: TimeZone(identifier: identifier) ?? .current)
    }

    private static func scale(_ value: Int?, name: String) -> ScaleExport? {
        guard let value else { return nil }
        return ScaleExport(name: name, value: value, min: 1, max: 5, descriptor: "1-5")
    }

    private static func workStressExport(_ value: WorkStressValue?) -> WorkStressExport? {
        guard let value else { return WorkStressExport(status: WorkStressValue.notRecorded.rawValue, score: nil) }
        return WorkStressExport(status: value.rawValue, score: value.numericScore)
    }

    private static func adhdBenefitExport(_ value: ADHDMedicationBenefit?) -> ADHDBenefitExport {
        let resolved = value ?? .notRecorded
        return ADHDBenefitExport(status: resolved.rawValue, score: resolved.numericScore)
    }

    private static func alcoholExport(_ checkIn: CheckIn) -> AlcoholExport {
        let status = checkIn.alcoholStatus ?? .notRecorded
        if status == .notRecorded {
            return AlcoholExport(status: AlcoholStatus.notRecorded.rawValue, standardDrinks: nil, unit: "Australian standard drinks")
        }
        return AlcoholExport(
            status: AlcoholStatus.recorded.rawValue,
            standardDrinks: checkIn.alcoholStandardDrinks,
            unit: "Australian standard drinks"
        )
    }

    private static func emptyToNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct HealthLogExport: Codable, Equatable {
    var schemaVersion: Int
    var exportedAt: String
    var timeZone: String
    var includeCustomLabel: Bool
    var customLabelName: String = ""
    var checkIns: [CheckInExport]
    var nightEvents: [NightEventExport]
    var daytimeEvents: [DaytimeEventExport]
    var medicationDoses: [MedicationDoseExport]
    var workouts: [WorkoutExport]
    var dailySteps: [DailyStepsExport]
    var dailyRestingHeartRate: [DailyRestingHeartRateExport] = []
    var dailyHRV: [DailyHRVExport] = []
    var dailyExerciseMinutes: [DailyExerciseMinutesExport] = []
    var bloodPressure: [BloodPressureExport] = []
    var sleepAnalysis: [SleepAnalysisExport] = []
}

struct CheckInExport: Codable, Equatable {
    var id: String
    var kind: String
    var createdAt: String
    var updatedAt: String
    var occurredAt: String
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var bedtime: String?
    var wakeTime: String?
    var awakeningCount: Int?
    var minutesAwake: Int?
    var sleepQuality: ScaleExport?
    var morningEnergy: ScaleExport?
    var morningNote: String?
    var mentalWorkload: ScaleExport?
    var focus: ScaleExport?
    var mentalRestlessness: ScaleExport?
    var physicalFatigue: ScaleExport?
    var mood: ScaleExport?
    var workStress: WorkStressExport?
    var personalProjectIntensity: String?
    var adhdMedicationBenefit: ADHDBenefitExport?
    var alcohol: AlcoholExport?
    var eveningNote: String?
    var suggestedBedtime: String?
    var customLabelName: String?
    var customLabelValue: String?
}

struct ScaleExport: Codable, Equatable {
    var name: String
    var value: Int
    var min: Int
    var max: Int
    var descriptor: String
}

struct WorkStressExport: Codable, Equatable {
    var status: String
    var score: Int?
}

struct ADHDBenefitExport: Codable, Equatable {
    var status: String
    var score: Int?
}

struct AlcoholExport: Codable, Equatable {
    var status: String
    var standardDrinks: Double?
    var unit: String
}

struct NightEventExport: Codable, Equatable {
    var id: String
    var createdAt: String
    var updatedAt: String
    var occurredAt: String
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var tags: [String]
    var returnToSleepAt: String?
    var note: String?
}

struct DaytimeEventExport: Codable, Equatable {
    var id: String
    var createdAt: String
    var updatedAt: String
    var occurredAt: String
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var tags: [String]
    var intensity: Int?
    var note: String?
    var context: String?
}

struct MedicationDoseExport: Codable, Equatable {
    var id: String
    var occurredAt: String
    var scheduledAt: String?
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var medicationName: String
    var medicationDisplayName: String
    var medicationNickname: String?
    var conceptIdentifier: String
    var status: String
    var healthKitStatus: String
    var countsAsTaken: Bool
    var doseQuantity: Double?
    var scheduledDoseQuantity: Double?
    var unit: String
    var computedDoseMilligrams: Double?
    var strengthMappingConfirmed: Bool
    var scheduleType: String
    var sourceName: String?
}

struct WorkoutExport: Codable, Equatable {
    var id: String
    var startedAt: String
    var endedAt: String
    var durationSeconds: Double
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var activityName: String
    var sourceName: String?
    var averageHeartRateBPM: Double?
    var maxHeartRateBPM: Double?
    var heartRateAvailability: String
    var heartRateUnit: String
}

struct DailyStepsExport: Codable, Equatable {
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var stepCount: Double?
    var availability: String
}

struct DailyRestingHeartRateExport: Codable, Equatable {
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var sourceName: String?
    var bpm: Double?
    var unit: String
    var availability: String
}

struct DailyHRVExport: Codable, Equatable {
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var sourceName: String?
    var sdnnMilliseconds: Double?
    var unit: String
    var availability: String
}

struct DailyExerciseMinutesExport: Codable, Equatable {
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var minutes: Double?
    var unit: String
    var availability: String
}

struct BloodPressureExport: Codable, Equatable {
    var id: String
    var occurredAt: String
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var sourceName: String?
    var systolicMMHg: Double?
    var diastolicMMHg: Double?
    var unit: String
    var availability: String
}

struct SleepAnalysisExport: Codable, Equatable {
    var id: String
    var startedAt: String
    var endedAt: String
    var localDate: String
    var timeZone: String
    var utcOffsetSeconds: Int
    var source: String
    var sourceName: String?
    var value: String
    var availability: String
}

struct ExportMetadata: Codable, Equatable {
    var schemaVersion: Int
    var exportedAt: String
    var timeZone: String
    var includeCustomLabel: Bool
    var rangeStart: String?
    var rangeEnd: String?
    var files: [String]
}
