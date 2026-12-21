import Foundation
import HealthKit

enum HealthKitMapping {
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

    /// Keep HealthKit's unit string. Do not convert tablet counts into milligrams.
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

    static func stepAvailability(sum: Double?, isToday: Bool) -> StepAvailability {
        guard let sum else { return .missing }
        if sum == 0 { return isToday ? .partial : .zero }
        return isToday ? .partial : .present
    }
}
