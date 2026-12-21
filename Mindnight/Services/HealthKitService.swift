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

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    var sampleReadTypes: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.stepCount)
        ]
    }

    func requestSampleAuthorization() async throws {
        guard isAvailable else {
            throw HealthKitServiceError.unavailable
        }
        try await store.requestAuthorization(toShare: [], read: sampleReadTypes)
    }

    func importRecent(into context: ModelContext, days: Int) async {
        guard isAvailable else {
            lastImportMessage = "Apple Health is not available on this device."
            return
        }

        isImporting = true
        defer { isImporting = false }

        let timeZone = TimeZone.current
        let calendar = TimeFormatting.calendar(timeZone: timeZone)
        let end = Date()
        let startOfToday = calendar.startOfDay(for: end)
        let start = calendar.date(byAdding: .day, value: -(max(days, 1) - 1), to: startOfToday) ?? startOfToday

        do {
            try await importMedications(into: context, start: start, end: end, timeZone: timeZone)
            try await importWorkouts(into: context, start: start, end: end, timeZone: timeZone)
            try await importSteps(into: context, start: start, end: end, timeZone: timeZone)
            try context.save()
            lastImportAt = Date()
            lastImportMessage = "Imported authorised medications, workouts, and daily steps."
        } catch {
            lastImportMessage = "Apple Health import did not finish. Check-ins are still saved on this iPhone."
        }
    }

    private func importMedications(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let descriptor = HKUserAnnotatedMedicationQueryDescriptor(predicate: nil, limit: nil)
        let medications = try await descriptor.result(for: store)

        var namesByConcept: [String: String] = [:]
        var seenConcepts = Set<String>()

        for medication in medications {
            let conceptID = HealthKitMapping.persistConceptIdentifier(medication.medication.identifier)
            seenConcepts.insert(conceptID)
            let nickname = medication.nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
            let display = (nickname?.isEmpty == false ? nickname : nil) ?? medication.medication.displayText
            namesByConcept[conceptID] = display

            if let existing = try fetchMedication(conceptID, in: context) {
                existing.displayName = medication.medication.displayText
                existing.nickname = nickname
                existing.generalForm = String(describing: medication.medication.generalForm)
                existing.isArchived = medication.isArchived
                existing.hasSchedule = medication.hasSchedule
                existing.updatedAt = Date()
            } else {
                context.insert(
                    MedicationRecord(
                        conceptIdentifier: conceptID,
                        displayName: medication.medication.displayText,
                        nickname: nickname,
                        generalForm: String(describing: medication.medication.generalForm),
                        isArchived: medication.isArchived,
                        hasSchedule: medication.hasSchedule
                    )
                )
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
            let name = namesByConcept[conceptID] ?? "Medication"
            let status = HealthKitMapping.logStatus(from: dose.logStatus)
            if let existing = try fetchDose(uuid, in: context) {
                existing.updatedAt = Date()
                existing.occurredAt = dose.startDate
                existing.scheduledAt = dose.scheduledDate
                existing.localDate = TimeFormatting.localDateString(for: dose.startDate, timeZone: timeZone)
                existing.timeZoneIdentifier = timeZone.identifier
                existing.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: dose.startDate, timeZone: timeZone)
                existing.conceptIdentifier = conceptID
                existing.medicationName = name
                existing.statusRaw = status.rawValue
                existing.healthKitStatusRaw = HealthKitMapping.healthKitStatusName(dose.logStatus)
                existing.doseQuantity = dose.doseQuantity
                existing.scheduledDoseQuantity = dose.scheduledDoseQuantity
                existing.unit = HealthKitMapping.unitString(dose.unit)
                existing.scheduleType = HealthKitMapping.scheduleTypeName(dose.scheduleType)
                existing.sourceName = dose.sourceRevision.source.name
            } else {
                context.insert(
                    MedicationDose(
                        healthKitUUID: uuid,
                        occurredAt: dose.startDate,
                        scheduledAt: dose.scheduledDate,
                        conceptIdentifier: conceptID,
                        medicationName: name,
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
            } else {
                context.insert(
                    WorkoutRecord(
                        healthKitUUID: uuid,
                        startedAt: workout.startDate,
                        endedAt: workout.endDate,
                        durationSeconds: workout.duration,
                        activityName: HealthKitMapping.workoutName(workout.workoutActivityType),
                        sourceName: workout.sourceRevision.source.name,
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

    private func importSteps(into context: ModelContext, start: Date, end: Date, timeZone: TimeZone) async throws {
        let calendar = TimeFormatting.calendar(timeZone: timeZone)
        let stepType = HKQuantityType(.stepCount)
        let predicate = HKSamplePredicate.quantitySample(
            type: stepType,
            predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        )
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate,
            options: .cumulativeSum,
            anchorDate: calendar.startOfDay(for: start),
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        let today = TimeFormatting.localDateString(for: Date(), timeZone: timeZone)

        var day = calendar.startOfDay(for: start)
        let lastDay = calendar.startOfDay(for: end)
        while day <= lastDay {
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            let stats = collection.statistics(for: day)
            let sum = stats?.sumQuantity()?.doubleValue(for: .count())
            let localDate = TimeFormatting.localDateString(for: day, timeZone: timeZone)
            let availability = HealthKitMapping.stepAvailability(sum: sum, isToday: localDate == today)

            if let existing = try fetchSteps(localDate, in: context) {
                existing.updatedAt = Date()
                existing.stepCount = sum
                existing.availability = availability
                existing.timeZoneIdentifier = timeZone.identifier
                existing.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: day, timeZone: timeZone)
            } else {
                let record = DailySteps(
                    localDate: localDate,
                    stepCount: sum,
                    availability: availability,
                    timeZone: timeZone
                )
                record.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: day, timeZone: timeZone)
                context.insert(record)
            }
            day = next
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
}

enum HealthKitServiceError: Error {
    case unavailable
}
