import Foundation
import HealthKit

enum HealthKitMapping {
    /// Types safe to pass to `requestAuthorization` for reading.
    /// Blood pressure uses systolic/diastolic only — never the correlation type (that aborts).
    static var authorizableReadTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.stepCount),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.heartRateVariabilitySDNN),
            HKQuantityType(.heartRate),
            HKQuantityType(.appleExerciseTime),
            HKQuantityType(.bloodPressureSystolic),
            HKQuantityType(.bloodPressureDiastolic),
            HKCategoryType(.sleepAnalysis)
        ]
    }

    static func isAuthorizableReadType(_ type: HKObjectType) -> Bool {
        !(type is HKCorrelationType)
    }

    static func persistConceptIdentifier(_ identifier: HKHealthConceptIdentifier) -> String {
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: identifier, requiringSecureCoding: true) {
            return data.base64EncodedString()
        }
        return identifier.description
    }

    static func logStatus(from status: HKMedicationDoseEvent.LogStatus) -> MedicationLogStatus {
        switch status {
        case .taken:
            return .taken
        case .skipped:
            return .skipped
        default:
            return .unknown
        }
    }

    static func healthKitStatusName(_ status: HKMedicationDoseEvent.LogStatus) -> String {
        switch status {
        case .taken: return "taken"
        case .skipped: return "skipped"
        case .snoozed: return "snoozed"
        case .notInteracted: return "notInteracted"
        case .notLogged: return "notLogged"
        case .notificationNotSent: return "notificationNotSent"
        @unknown default: return "unknown"
        }
    }

    static func scheduleTypeName(_ type: HKMedicationDoseEvent.ScheduleType) -> String {
        switch type {
        case .schedule: return "schedule"
        case .asNeeded: return "asNeeded"
        @unknown default: return "unknown"
        }
    }

    /// Keep HealthKit's unit string. Do not convert tablet counts into milligrams here.
    static func unitString(_ unit: HKUnit) -> String {
        unit.unitString
    }

    static func workoutName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .walking: return "Walking"
        case .running: return "Running"
        case .cycling: return "Cycling"
        case .swimming: return "Swimming"
        case .yoga: return "Yoga"
        case .functionalStrengthTraining: return "Functional strength"
        case .traditionalStrengthTraining: return "Strength training"
        case .hiking: return "Hiking"
        case .coreTraining: return "Core training"
        case .highIntensityIntervalTraining: return "HIIT"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rowing"
        case .stairClimbing: return "Stair climbing"
        case .pilates: return "Pilates"
        case .dance: return "Dance"
        case .cooldown: return "Cooldown"
        case .mindAndBody: return "Mind and body"
        case .flexibility: return "Flexibility"
        case .mixedCardio: return "Mixed cardio"
        case .other: return "Workout"
        default: return "Workout"
        }
    }

    static func stepAvailability(sum: Double?, isToday: Bool) -> MetricAvailability {
        metricAvailability(value: sum, isToday: isToday)
    }

    static func metricAvailability(value: Double?, isToday: Bool) -> MetricAvailability {
        guard let value else { return .missing }
        if value == 0 { return isToday ? .partial : .zero }
        return isToday ? .partial : .present
    }

    static func availabilityAfterAuthError(_ error: Error) -> MetricAvailability {
        if let hkError = error as? HKError {
            switch hkError.code {
            case .errorAuthorizationDenied, .errorAuthorizationNotDetermined:
                return .denied
            default:
                break
            }
        }
        return .unavailable
    }

    static func sleepValueName(_ value: HKCategoryValueSleepAnalysis) -> String {
        switch value {
        case .inBed: return "inBed"
        case .asleepUnspecified: return "asleepUnspecified"
        case .awake: return "awake"
        case .asleepCore: return "asleepCore"
        case .asleepDeep: return "asleepDeep"
        case .asleepREM: return "asleepREM"
        @unknown default: return "unknown"
        }
    }

    static var bpmUnit: HKUnit { HKUnit.count().unitDivided(by: .minute()) }
    static var hrvUnit: HKUnit { HKUnit.secondUnit(with: .milli) }
    static var mmHgUnit: HKUnit { HKUnit.millimeterOfMercury() }
}
