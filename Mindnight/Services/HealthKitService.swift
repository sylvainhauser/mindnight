import Foundation
import HealthKit
import SwiftData
import Combine

@MainActor
final class HealthKitService: ObservableObject {
    static let shared = HealthKitService()

    @Published var lastImportAt: Date?
    @Published var lastImportMessage: String = "Apple Health has not been imported yet."
    @Published var isImporting = false

    let store = HKHealthStore()

    private var medicationAccessWaiters: [CheckedContinuation<Void, Never>] = []
    private var medicationAccessGeneration = 0

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    /// Types that may be passed to `requestAuthorization`.
    /// Never include `HKCorrelationType` (for example blood pressure): HealthKit aborts the process
    /// with "Authorization to read the following types is disallowed".
    /// Blood pressure is authorised via systolic + diastolic quantity types, then queried as a correlation.
    var sampleReadTypes: Set<HKObjectType> {
        Self.allAuthorizableReadTypes
    }

    /// Full read set for a single `requestAuthorization` call. Never request these one type at a time.
    private static var allAuthorizableReadTypes: Set<HKObjectType> {
        Set(HealthKitMapping.authorizableReadTypes.filter(HealthKitMapping.isAuthorizableReadType))
    }

    private var authorizationInFlight: Task<Void, Error>?

    func requestSampleAuthorization() async throws {
        guard isAvailable else {
            throw HealthKitServiceError.unavailable
        }

        if let authorizationInFlight {
            try await authorizationInFlight.value
            return
        }

        let task = Task { @MainActor in
            let readTypes = Self.allAuthorizableReadTypes
            // Single call with every authorizable read type. Do not loop one type per launch —
            // that made the iPhone ask for heart rate, then another type on the next launch.
            // Never include HKCorrelationType.
            let status = try await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
            if status == .unnecessary {
                return
            }
            try await store.requestAuthorization(toShare: [], read: readTypes)
        }
        authorizationInFlight = task
        defer { authorizationInFlight = nil }
        try await task.value
    }

    func beginMedicationAccessRequest() async {
        // Bound the wait so Settings can never hang forever if the system sheet
        // does not call back (common when HealthKitUI fails to present).
        medicationAccessGeneration += 1
        let generation = medicationAccessGeneration
        await withCheckedContinuation { continuation in
            medicationAccessWaiters.append(continuation)
            NotificationCenter.default.post(name: .mindnightRequestMedicationAccess, object: nil)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard generation == self.medicationAccessGeneration else { return }
                self.medicationAccessRequestFinished()
            }
        }
    }

    func medicationAccessRequestFinished() {
        let waiters = medicationAccessWaiters
        guard !waiters.isEmpty else { return }
        medicationAccessWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Refresh HealthKit into SwiftData for export. Never blocks on the medications sheet —
    /// that wait previously left Share/Export buttons looking pressed with no UI.
    func refreshBeforeExport(
        into context: ModelContext,
        days: Int,
        promptForMedicationsIfNeeded: Bool,
        settings: AppSettings
    ) async {
        _ = promptForMedicationsIfNeeded
        await importRecent(into: context, days: days, settings: settings)
    }

    func importRecent(into context: ModelContext, days: Int, settings: AppSettings? = nil) async {
        guard isAvailable else {
            lastImportMessage = "Apple Health is not available on this device."
            return
        }

        isImporting = true
        defer { isImporting = false }

        do {
            try await requestSampleAuthorization()
        } catch {
            // Continue; each importer still runs and records missing/denied where possible.
        }

        let timeZone = TimeZone.current
        let calendar = TimeFormatting.calendar(timeZone: timeZone)
        let end = Date()
        let startOfToday = calendar.startOfDay(for: end)
        let start = calendar.date(byAdding: .day, value: -(max(days, 1) - 1), to: startOfToday) ?? startOfToday

        var imported: [String] = []
        var failed: [String] = []

        do {
            try await importMedications(into: context, start: start, end: end, timeZone: timeZone, settings: settings)
            imported.append("medications")
        } catch {
            failed.append("medications")
        }

        do {
            try await importWorkouts(into: context, start: start, end: end, timeZone: timeZone)
            imported.append("workouts")
        } catch {
            failed.append("workouts")
        }

        do {
            try await importSteps(into: context, start: start, end: end, timeZone: timeZone)
            imported.append("daily steps")
        } catch {
            try? markStepsUnavailable(into: context, start: start, end: end, timeZone: timeZone, error: error)
            failed.append("daily steps")
        }

        do {
            try await importRestingHeartRate(into: context, start: start, end: end, timeZone: timeZone)
            imported.append("resting heart rate")
        } catch {
            try? markRestingHRUnavailable(into: context, start: start, end: end, timeZone: timeZone, error: error)
            failed.append("resting heart rate")
        }

        do {
            try await importHRV(into: context, start: start, end: end, timeZone: timeZone)
            imported.append("HRV")
        } catch {
            try? markHRVUnavailable(into: context, start: start, end: end, timeZone: timeZone, error: error)
            failed.append("HRV")
        }

        do {
            try await importExerciseMinutes(into: context, start: start, end: end, timeZone: timeZone)
            imported.append("exercise minutes")
        } catch {
            try? markExerciseUnavailable(into: context, start: start, end: end, timeZone: timeZone, error: error)
            failed.append("exercise minutes")
        }

        do {
            try await importBloodPressure(into: context, start: start, end: end, timeZone: timeZone)
            imported.append("blood pressure")
        } catch {
            try? markBloodPressureUnavailable(into: context, start: start, end: end, timeZone: timeZone, error: error)
            failed.append("blood pressure")
        }

        do {
            try await importSleepAnalysis(into: context, start: start, end: end, timeZone: timeZone)
            imported.append("sleep analysis")
        } catch {
            try? markSleepUnavailable(into: context, start: start, end: end, timeZone: timeZone, error: error)
            failed.append("sleep analysis")
        }

        do {
            try context.save()
            lastImportAt = Date()
            if failed.isEmpty {
                lastImportMessage = "Imported authorised Apple Health data."
            } else if imported.isEmpty {
                lastImportMessage = "Apple Health import did not finish. Check-ins are still saved on this iPhone."
            } else {
                lastImportMessage = "Imported \(imported.joined(separator: ", ")). Could not import \(failed.joined(separator: ", "))."
            }
        } catch {
            lastImportMessage = "Apple Health import did not finish. Check-ins are still saved on this iPhone."
        }
    }

    private func importMedications(
        into context: ModelContext,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        settings: AppSettings?
    ) async throws {
        let descriptor = HKUserAnnotatedMedicationQueryDescriptor(predicate: nil, limit: nil)
        let medications = try await descriptor.result(for: store)

        var displayByConcept: [String: String] = [:]
        var nicknameByConcept: [String: String?] = [:]
        var seenConcepts = Set<String>()

        for medication in medications {
            let conceptID = HealthKitMapping.persistConceptIdentifier(medication.medication.identifier)
            seenConcepts.insert(conceptID)
            let nickname = medication.nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
            let nickValue = (nickname?.isEmpty == false) ? nickname : nil
            displayByConcept[conceptID] = medication.medication.displayText
            nicknameByConcept[conceptID] = nickValue

            if let existing = try fetchMedication(conceptID, in: context) {
                existing.displayName = medication.medication.displayText
                existing.nickname = nickValue
                existing.generalForm = String(describing: medication.medication.generalForm)
                existing.isArchived = medication.isArchived
                existing.hasSchedule = medication.hasSchedule
                existing.updatedAt = Date()
                settings?.ensureStrengthSuggestion(for: existing)
            } else {
                let record = MedicationRecord(
                    conceptIdentifier: conceptID,
                    displayName: medication.medication.displayText,
                    nickname: nickValue,
                    generalForm: String(describing: medication.medication.generalForm),
                    isArchived: medication.isArchived,
                    hasSchedule: medication.hasSchedule
                )
                context.insert(record)
                settings?.ensureStrengthSuggestion(for: record)
            }
        }

        let storedMedications = try context.fetch(FetchDescriptor<MedicationRecord>())
        for record in storedMedications where !seenConcepts.contains(record.conceptIdentifier) {
            context.delete(record)
        }

        let doses = try await fetchDoseEvents(start: start, end: end)
        var seenDoseIDs = Set<String>()
        for dose in doses {
            let uuid = dose.uuid.uuidString
            seenDoseIDs.insert(uuid)
            let conceptID = HealthKitMapping.persistConceptIdentifier(dose.medicationConceptIdentifier)
            let storedMed = try fetchMedication(conceptID, in: context)
            let displayName = displayByConcept[conceptID] ?? storedMed?.displayName ?? ""
            let nickname: String?
            if let mapped = nicknameByConcept[conceptID] {
                nickname = mapped
            } else {
                nickname = storedMed?.nickname
            }
            let status = HealthKitMapping.logStatus(from: dose.logStatus)
            let preferred = MedicationNaming.preferredLabel(displayName: displayName, nickname: nickname) ?? displayName

            if let existing = try fetchDose(uuid, in: context) {
                existing.updatedAt = Date()
                existing.occurredAt = dose.startDate
                existing.scheduledAt = dose.scheduledDate
                existing.localDate = TimeFormatting.localDateString(for: dose.startDate, timeZone: timeZone)
                existing.timeZoneIdentifier = timeZone.identifier
                existing.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: dose.startDate, timeZone: timeZone)
                existing.conceptIdentifier = conceptID
                existing.medicationDisplayName = displayName
                existing.medicationNickname = nickname
                existing.medicationName = preferred
                existing.statusRaw = status.rawValue
                existing.healthKitStatusRaw = HealthKitMapping.healthKitStatusName(dose.logStatus)
                existing.doseQuantity = dose.doseQuantity
                existing.scheduledDoseQuantity = dose.scheduledDoseQuantity
                existing.unit = HealthKitMapping.unitString(dose.unit)
                existing.scheduleType = HealthKitMapping.scheduleTypeName(dose.scheduleType)
                existing.sourceName = dose.sourceRevision.source.name
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                context.insert(
                    MedicationDose(
                        healthKitUUID: uuid,
                        occurredAt: dose.startDate,
                        scheduledAt: dose.scheduledDate,
                        conceptIdentifier: conceptID,
                        medicationDisplayName: displayName,
                        medicationNickname: nickname,
                        status: status,
                        healthKitStatusRaw: HealthKitMapping.healthKitStatusName(dose.logStatus),
                        doseQuantity: dose.doseQuantity,
                        scheduledDoseQuantity: dose.scheduledDoseQuantity,
                        unit: HealthKitMapping.unitString(dose.unit),
                        scheduleType: HealthKitMapping.scheduleTypeName(dose.scheduleType),
                        sourceName: dose.sourceRevision.source.name,
                        timeZone: timeZone
                    )
                )
            }
        }

        let storedDoses = try context.fetch(FetchDescriptor<MedicationDose>())
        for dose in storedDoses where dose.occurredAt >= start && dose.occurredAt <= end && !seenDoseIDs.contains(dose.healthKitUUID) {
            context.delete(dose)
        }
    }

    private func importWorkouts(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let workouts = try await fetchWorkouts(start: start, end: end)
        var seen = Set<String>()
        for workout in workouts {
            let uuid = workout.uuid.uuidString
            seen.insert(uuid)
            let hr = await workoutHeartRate(for: workout)
            if let existing = try fetchWorkout(uuid, in: context) {
                existing.updatedAt = Date()
                existing.startedAt = workout.startDate
                existing.endedAt = workout.endDate
                existing.durationSeconds = workout.duration
                existing.localDate = TimeFormatting.localDateString(for: workout.startDate, timeZone: timeZone)
                existing.timeZoneIdentifier = timeZone.identifier
                existing.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: workout.startDate, timeZone: timeZone)
                existing.activityName = HealthKitMapping.workoutName(workout.workoutActivityType)
                existing.sourceName = workout.sourceRevision.source.name
                existing.averageHeartRateBPM = hr.average
                existing.maxHeartRateBPM = hr.max
                existing.heartRateAvailability = hr.availability
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                context.insert(
                    WorkoutRecord(
                        healthKitUUID: uuid,
                        startedAt: workout.startDate,
                        endedAt: workout.endDate,
                        durationSeconds: workout.duration,
                        activityName: HealthKitMapping.workoutName(workout.workoutActivityType),
                        sourceName: workout.sourceRevision.source.name,
                        averageHeartRateBPM: hr.average,
                        maxHeartRateBPM: hr.max,
                        heartRateAvailability: hr.availability,
                        timeZone: timeZone
                    )
                )
            }
        }

        let stored = try context.fetch(FetchDescriptor<WorkoutRecord>())
        for workout in stored where workout.startedAt >= start && workout.startedAt <= end && !seen.contains(workout.healthKitUUID) {
            context.delete(workout)
        }
    }

    private func workoutHeartRate(for workout: HKWorkout) async -> (average: Double?, max: Double?, availability: MetricAvailability) {
        do {
            let type = HKQuantityType(.heartRate)
            let predicate = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate, options: [])
            let samplePredicate = HKSamplePredicate.quantitySample(type: type, predicate: predicate)
            let descriptor = HKStatisticsQueryDescriptor(predicate: samplePredicate, options: [.discreteAverage, .discreteMax])
            let stats = try await descriptor.result(for: store)
            let average = stats?.averageQuantity()?.doubleValue(for: HealthKitMapping.bpmUnit)
            let max = stats?.maximumQuantity()?.doubleValue(for: HealthKitMapping.bpmUnit)
            if average == nil && max == nil {
                return (nil, nil, .missing)
            }
            return (average, max, .present)
        } catch {
            return (nil, nil, HealthKitMapping.availabilityAfterAuthError(error))
        }
    }

    private func importSteps(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let days = try await dailyQuantityValues(
            type: HKQuantityType(.stepCount),
            start: start,
            end: end,
            timeZone: timeZone,
            options: .cumulativeSum,
            unit: .count()
        )
        for day in days {
            if let existing = try fetchSteps(day.localDate, in: context) {
                existing.updatedAt = Date()
                existing.stepCount = day.value
                existing.availability = day.availability
                existing.timeZoneIdentifier = timeZone.identifier
                existing.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: Date(), timeZone: timeZone)
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                let record = DailySteps(
                    localDate: day.localDate,
                    stepCount: day.value,
                    availability: day.availability,
                    timeZone: timeZone
                )
                record.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: Date(), timeZone: timeZone)
                context.insert(record)
            }
        }
    }

    private func importRestingHeartRate(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let days = try await dailyQuantityValues(
            type: HKQuantityType(.restingHeartRate),
            start: start,
            end: end,
            timeZone: timeZone,
            options: .discreteAverage,
            unit: HealthKitMapping.bpmUnit
        )
        for day in days {
            if let existing = try fetchRestingHR(day.localDate, in: context) {
                existing.updatedAt = Date()
                existing.bpm = day.value
                existing.availability = day.availability
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                context.insert(
                    DailyRestingHeartRate(
                        localDate: day.localDate,
                        bpm: day.value,
                        availability: day.availability,
                        timeZone: timeZone
                    )
                )
            }
        }
    }

    private func importHRV(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let days = try await dailyQuantityValues(
            type: HKQuantityType(.heartRateVariabilitySDNN),
            start: start,
            end: end,
            timeZone: timeZone,
            options: .discreteAverage,
            unit: HealthKitMapping.hrvUnit
        )
        for day in days {
            if let existing = try fetchHRV(day.localDate, in: context) {
                existing.updatedAt = Date()
                existing.sdnnMilliseconds = day.value
                existing.availability = day.availability
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                context.insert(
                    DailyHRV(
                        localDate: day.localDate,
                        sdnnMilliseconds: day.value,
                        availability: day.availability,
                        timeZone: timeZone
                    )
                )
            }
        }
    }

    private func importExerciseMinutes(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let days = try await dailyQuantityValues(
            type: HKQuantityType(.appleExerciseTime),
            start: start,
            end: end,
            timeZone: timeZone,
            options: .cumulativeSum,
            unit: .minute()
        )
        for day in days {
            if let existing = try fetchExercise(day.localDate, in: context) {
                existing.updatedAt = Date()
                existing.minutes = day.value
                existing.availability = day.availability
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                context.insert(
                    DailyExerciseMinutes(
                        localDate: day.localDate,
                        minutes: day.value,
                        availability: day.availability,
                        timeZone: timeZone
                    )
                )
            }
        }
    }

    private struct DailyQuantityDay {
        var localDate: String
        var value: Double?
        var availability: MetricAvailability
    }

    private func dailyQuantityValues(
        type: HKQuantityType,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        options: HKStatisticsOptions,
        unit: HKUnit
    ) async throws -> [DailyQuantityDay] {
        let calendar = TimeFormatting.calendar(timeZone: timeZone)
        let predicate = HKSamplePredicate.quantitySample(
            type: type,
            predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        )
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate,
            options: options,
            anchorDate: calendar.startOfDay(for: start),
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        let today = TimeFormatting.localDateString(for: Date(), timeZone: timeZone)

        var results: [DailyQuantityDay] = []
        var day = calendar.startOfDay(for: start)
        let lastDay = calendar.startOfDay(for: end)
        while day <= lastDay {
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            let stats = collection.statistics(for: day)
            let value: Double?
            if options.contains(.cumulativeSum) {
                value = stats?.sumQuantity()?.doubleValue(for: unit)
            } else {
                value = stats?.averageQuantity()?.doubleValue(for: unit)
            }
            let localDate = TimeFormatting.localDateString(for: day, timeZone: timeZone)
            let availability = HealthKitMapping.metricAvailability(value: value, isToday: localDate == today)
            results.append(DailyQuantityDay(localDate: localDate, value: value, availability: availability))
            day = next
        }
        return results
    }

    private func importBloodPressure(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        // Query correlations only after systolic/diastolic auth. Never request correlation auth.
        let samples: [HKCorrelation]
        do {
            samples = try await fetchBloodPressure(start: start, end: end)
        } catch {
            try markBloodPressureUnavailable(into: context, start: start, end: end, timeZone: timeZone, error: error)
            throw error
        }
        var seen = Set<String>()
        for sample in samples {
            let uuid = sample.uuid.uuidString
            seen.insert(uuid)
            let systolic = sample.objects(for: HKQuantityType(.bloodPressureSystolic))
                .compactMap { $0 as? HKQuantitySample }
                .first?
                .quantity
                .doubleValue(for: HealthKitMapping.mmHgUnit)
            let diastolic = sample.objects(for: HKQuantityType(.bloodPressureDiastolic))
                .compactMap { $0 as? HKQuantitySample }
                .first?
                .quantity
                .doubleValue(for: HealthKitMapping.mmHgUnit)
            let availability: MetricAvailability = (systolic == nil && diastolic == nil) ? .missing : .present

            if let existing = try fetchBloodPressure(uuid, in: context) {
                existing.updatedAt = Date()
                existing.occurredAt = sample.startDate
                existing.localDate = TimeFormatting.localDateString(for: sample.startDate, timeZone: timeZone)
                existing.systolicMMHg = systolic
                existing.diastolicMMHg = diastolic
                existing.availability = availability
                existing.sourceName = sample.sourceRevision.source.name
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                context.insert(
                    BloodPressureSample(
                        healthKitUUID: uuid,
                        occurredAt: sample.startDate,
                        systolicMMHg: systolic,
                        diastolicMMHg: diastolic,
                        availability: availability,
                        sourceName: sample.sourceRevision.source.name,
                        timeZone: timeZone
                    )
                )
            }
        }

        let stored = try context.fetch(FetchDescriptor<BloodPressureSample>())
        for sample in stored where sample.occurredAt >= start && sample.occurredAt <= end && !seen.contains(sample.healthKitUUID) {
            context.delete(sample)
        }
    }

    private func importSleepAnalysis(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let samples = try await fetchSleepSamples(start: start, end: end)
        var seen = Set<String>()
        for sample in samples {
            let uuid = sample.uuid.uuidString
            seen.insert(uuid)
            let value = HKCategoryValueSleepAnalysis(rawValue: sample.value).map(HealthKitMapping.sleepValueName) ?? "unknown"
            if let existing = try fetchSleep(uuid, in: context) {
                existing.updatedAt = Date()
                existing.startedAt = sample.startDate
                existing.endedAt = sample.endDate
                existing.localDate = TimeFormatting.morningLocalDate(forNightEvent: sample.endDate, timeZone: timeZone)
                existing.valueRaw = value
                existing.availability = .present
                existing.sourceName = sample.sourceRevision.source.name
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                context.insert(
                    SleepAnalysisSample(
                        healthKitUUID: uuid,
                        startedAt: sample.startDate,
                        endedAt: sample.endDate,
                        valueRaw: value,
                        sourceName: sample.sourceRevision.source.name,
                        timeZone: timeZone
                    )
                )
            }
        }

        let stored = try context.fetch(FetchDescriptor<SleepAnalysisSample>())
        for sample in stored where sample.startedAt >= start && sample.startedAt <= end && !seen.contains(sample.healthKitUUID) {
            context.delete(sample)
        }
    }

    private func localDates(from start: Date, to end: Date, timeZone: TimeZone) -> [String] {
        let calendar = TimeFormatting.calendar(timeZone: timeZone)
        var dates: [String] = []
        var day = calendar.startOfDay(for: start)
        let lastDay = calendar.startOfDay(for: end)
        while day <= lastDay {
            dates.append(TimeFormatting.localDateString(for: day, timeZone: timeZone))
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
        }
        return dates
    }

    private func markStepsUnavailable(
        into context: ModelContext,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        error: Error
    ) throws {
        let availability = HealthKitMapping.availabilityAfterAuthError(error)
        for localDate in localDates(from: start, to: end, timeZone: timeZone) {
            if let existing = try fetchSteps(localDate, in: context) {
                existing.updatedAt = Date()
                existing.stepCount = nil
                existing.availability = availability
            } else {
                context.insert(DailySteps(localDate: localDate, stepCount: nil, availability: availability, timeZone: timeZone))
            }
        }
    }

    private func markRestingHRUnavailable(
        into context: ModelContext,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        error: Error
    ) throws {
        let availability = HealthKitMapping.availabilityAfterAuthError(error)
        for localDate in localDates(from: start, to: end, timeZone: timeZone) {
            if let existing = try fetchRestingHR(localDate, in: context) {
                existing.updatedAt = Date()
                existing.bpm = nil
                existing.availability = availability
            } else {
                context.insert(DailyRestingHeartRate(localDate: localDate, bpm: nil, availability: availability, timeZone: timeZone))
            }
        }
    }

    private func markHRVUnavailable(
        into context: ModelContext,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        error: Error
    ) throws {
        let availability = HealthKitMapping.availabilityAfterAuthError(error)
        for localDate in localDates(from: start, to: end, timeZone: timeZone) {
            if let existing = try fetchHRV(localDate, in: context) {
                existing.updatedAt = Date()
                existing.sdnnMilliseconds = nil
                existing.availability = availability
            } else {
                context.insert(DailyHRV(localDate: localDate, sdnnMilliseconds: nil, availability: availability, timeZone: timeZone))
            }
        }
    }

    private func markExerciseUnavailable(
        into context: ModelContext,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        error: Error
    ) throws {
        let availability = HealthKitMapping.availabilityAfterAuthError(error)
        for localDate in localDates(from: start, to: end, timeZone: timeZone) {
            if let existing = try fetchExercise(localDate, in: context) {
                existing.updatedAt = Date()
                existing.minutes = nil
                existing.availability = availability
            } else {
                context.insert(DailyExerciseMinutes(localDate: localDate, minutes: nil, availability: availability, timeZone: timeZone))
            }
        }
    }

    private func markBloodPressureUnavailable(
        into context: ModelContext,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        error: Error
    ) throws {
        let availability = HealthKitMapping.availabilityAfterAuthError(error)
        for localDate in localDates(from: start, to: end, timeZone: timeZone) {
            let placeholderID = "mindnight.bp.unavailable.\(localDate)"
            if let existing = try fetchBloodPressure(placeholderID, in: context) {
                existing.updatedAt = Date()
                existing.systolicMMHg = nil
                existing.diastolicMMHg = nil
                existing.availability = availability
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                let noonComponents = DateComponents(
                    calendar: TimeFormatting.calendar(timeZone: timeZone),
                    timeZone: timeZone,
                    year: Int(localDate.prefix(4)),
                    month: Int(localDate.dropFirst(5).prefix(2)),
                    day: Int(localDate.suffix(2)),
                    hour: 12
                )
                let occurred = TimeFormatting.calendar(timeZone: timeZone).date(from: noonComponents) ?? Date()
                context.insert(
                    BloodPressureSample(
                        healthKitUUID: placeholderID,
                        occurredAt: occurred,
                        systolicMMHg: nil,
                        diastolicMMHg: nil,
                        availability: availability,
                        sourceName: nil,
                        timeZone: timeZone
                    )
                )
            }
        }
    }

    private func markSleepUnavailable(
        into context: ModelContext,
        start: Date,
        end: Date,
        timeZone: TimeZone,
        error: Error
    ) throws {
        let availability = HealthKitMapping.availabilityAfterAuthError(error)
        for localDate in localDates(from: start, to: end, timeZone: timeZone) {
            let placeholderID = "mindnight.sleep.unavailable.\(localDate)"
            if let existing = try fetchSleep(placeholderID, in: context) {
                existing.updatedAt = Date()
                existing.valueRaw = "unavailable"
                existing.availability = availability
                existing.schemaVersion = TimeFormatting.schemaVersion
            } else {
                let noonComponents = DateComponents(
                    calendar: TimeFormatting.calendar(timeZone: timeZone),
                    timeZone: timeZone,
                    year: Int(localDate.prefix(4)),
                    month: Int(localDate.dropFirst(5).prefix(2)),
                    day: Int(localDate.suffix(2)),
                    hour: 12
                )
                let occurred = TimeFormatting.calendar(timeZone: timeZone).date(from: noonComponents) ?? Date()
                context.insert(
                    SleepAnalysisSample(
                        healthKitUUID: placeholderID,
                        startedAt: occurred,
                        endedAt: occurred,
                        valueRaw: "unavailable",
                        availability: availability,
                        sourceName: nil,
                        timeZone: timeZone
                    )
                )
            }
        }
    }

    private func fetchDoseEvents(start: Date, end: Date) async throws -> [HKMedicationDoseEvent] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.medicationDoseEventType(),
                predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: []),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples as? [HKMedicationDoseEvent]) ?? [])
            }
            store.execute(query)
        }
    }

    private func fetchWorkouts(start: Date, end: Date) async throws -> [HKWorkout] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: []),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(query)
        }
    }

    private func fetchBloodPressure(start: Date, end: Date) async throws -> [HKCorrelation] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKCorrelationType(.bloodPressure),
                predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: []),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples as? [HKCorrelation]) ?? [])
            }
            store.execute(query)
        }
    }

    private func fetchSleepSamples(start: Date, end: Date) async throws -> [HKCategorySample] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKCategoryType(.sleepAnalysis),
                predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: []),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples as? [HKCategorySample]) ?? [])
            }
            store.execute(query)
        }
    }

    private func fetchMedication(_ id: String, in context: ModelContext) throws -> MedicationRecord? {
        var descriptor = FetchDescriptor<MedicationRecord>(predicate: #Predicate { $0.conceptIdentifier == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchDose(_ id: String, in context: ModelContext) throws -> MedicationDose? {
        var descriptor = FetchDescriptor<MedicationDose>(predicate: #Predicate { $0.healthKitUUID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchWorkout(_ id: String, in context: ModelContext) throws -> WorkoutRecord? {
        var descriptor = FetchDescriptor<WorkoutRecord>(predicate: #Predicate { $0.healthKitUUID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchSteps(_ localDate: String, in context: ModelContext) throws -> DailySteps? {
        var descriptor = FetchDescriptor<DailySteps>(predicate: #Predicate { $0.localDate == localDate })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchRestingHR(_ localDate: String, in context: ModelContext) throws -> DailyRestingHeartRate? {
        var descriptor = FetchDescriptor<DailyRestingHeartRate>(predicate: #Predicate { $0.localDate == localDate })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchHRV(_ localDate: String, in context: ModelContext) throws -> DailyHRV? {
        var descriptor = FetchDescriptor<DailyHRV>(predicate: #Predicate { $0.localDate == localDate })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchExercise(_ localDate: String, in context: ModelContext) throws -> DailyExerciseMinutes? {
        var descriptor = FetchDescriptor<DailyExerciseMinutes>(predicate: #Predicate { $0.localDate == localDate })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchBloodPressure(_ id: String, in context: ModelContext) throws -> BloodPressureSample? {
        var descriptor = FetchDescriptor<BloodPressureSample>(predicate: #Predicate { $0.healthKitUUID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchSleep(_ id: String, in context: ModelContext) throws -> SleepAnalysisSample? {
        var descriptor = FetchDescriptor<SleepAnalysisSample>(predicate: #Predicate { $0.healthKitUUID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

enum HealthKitServiceError: Error {
    case unavailable
}
