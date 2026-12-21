import Foundation
import SwiftData

enum CheckInKind: String, Codable, CaseIterable {
    case morning
    case evening
}

enum OptionalYesNo: String, Codable, CaseIterable, Identifiable {
    case yes
    case no
    case notRecorded

    var id: String { rawValue }

    var label: String {
        switch self {
        case .yes: return "Yes"
        case .no: return "No"
        case .notRecorded: return "Not recorded"
        }
    }
}

enum WorkStressValue: String, Codable, CaseIterable, Identifiable {
    case one = "1"
    case two = "2"
    case three = "3"
    case four = "4"
    case five = "5"
    case notWorkday
    case notRecorded

    var id: String { rawValue }

    var label: String {
        switch self {
        case .one: return "1"
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .notWorkday: return "Not a workday"
        case .notRecorded: return "Not recorded"
        }
    }

    var numericScore: Int? {
        switch self {
        case .one: return 1
        case .two: return 2
        case .three: return 3
        case .four: return 4
        case .five: return 5
        case .notWorkday, .notRecorded: return nil
        }
    }
}

enum MedicationLogStatus: String, Codable {
    case taken
    case skipped
    case unknown
}

enum StepAvailability: String, Codable {
    case present
    case zero
    case missing
    case partial
}

@Model
final class CheckIn {
    @Attribute(.unique) var id: UUID
    var kindRaw: String
    var createdAt: Date
    var updatedAt: Date
    var occurredAt: Date
    var localDate: String
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int

    var bedtime: Date?
    var wakeTime: Date?
    var awakeningCount: Int?
    var awakeningCountIsExact: Bool
    var minutesAwake: Int?
    var minutesAwakeIsCustom: Bool
    var sleepQuality: Int?
    var morningEnergy: Int?
    var morningNote: String?

    var mentalWorkload: Int?
    var focus: Int?
    var mentalRestlessness: Int?
    var physicalFatigue: Int?
    var mood: Int?
    var workStressRaw: String?
    var sStatusRaw: String?
    var eveningNote: String?
    var suggestedBedtime: Date?

    init(
        id: UUID = UUID(),
        kind: CheckInKind,
        occurredAt: Date = Date(),
        timeZone: TimeZone = .current
    ) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.createdAt = occurredAt
        self.updatedAt = occurredAt
        self.occurredAt = occurredAt
        self.localDate = TimeFormatting.localDateString(for: occurredAt, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.awakeningCountIsExact = false
        self.minutesAwakeIsCustom = false
    }

    var kind: CheckInKind {
        get { CheckInKind(rawValue: kindRaw) ?? .morning }
        set { kindRaw = newValue.rawValue }
    }

    var workStress: WorkStressValue? {
        get { workStressRaw.flatMap(WorkStressValue.init(rawValue:)) }
        set { workStressRaw = newValue?.rawValue }
    }

    var sStatus: OptionalYesNo? {
        get { sStatusRaw.flatMap(OptionalYesNo.init(rawValue:)) }
        set { sStatusRaw = newValue?.rawValue }
    }

    func touch(at date: Date = Date(), timeZone: TimeZone = .current) {
        updatedAt = date
        localDate = TimeFormatting.localDateString(for: occurredAt, timeZone: timeZone)
        timeZoneIdentifier = timeZone.identifier
        utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
    }
}

@Model
final class NightEvent {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var occurredAt: Date
    var localDate: String
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var tagsCSV: String
    var returnToSleepAt: Date?
    var note: String?

    init(occurredAt: Date = Date(), timeZone: TimeZone = .current) {
        self.id = UUID()
        self.createdAt = occurredAt
        self.updatedAt = occurredAt
        self.occurredAt = occurredAt
        self.localDate = TimeFormatting.morningLocalDate(forNightEvent: occurredAt, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.tagsCSV = ""
    }

    var tags: [String] {
        get { tagsCSV.split(separator: ",").map(String.init).filter { !$0.isEmpty } }
        set { tagsCSV = newValue.joined(separator: ",") }
    }

    func touch(at date: Date = Date(), timeZone: TimeZone = .current) {
        updatedAt = date
        localDate = TimeFormatting.morningLocalDate(forNightEvent: occurredAt, timeZone: timeZone)
        timeZoneIdentifier = timeZone.identifier
        utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
    }
}

@Model
final class DaytimeEvent {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var occurredAt: Date
    var localDate: String
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var tagsCSV: String
    var intensity: Int?
    var note: String?
    var context: String?

    init(occurredAt: Date = Date(), timeZone: TimeZone = .current) {
        self.id = UUID()
        self.createdAt = occurredAt
        self.updatedAt = occurredAt
        self.occurredAt = occurredAt
        self.localDate = TimeFormatting.localDateString(for: occurredAt, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.tagsCSV = ""
    }

    var tags: [String] {
        get { tagsCSV.split(separator: ",").map(String.init).filter { !$0.isEmpty } }
        set { tagsCSV = newValue.joined(separator: ",") }
    }

    func touch(at date: Date = Date(), timeZone: TimeZone = .current) {
        updatedAt = date
        localDate = TimeFormatting.localDateString(for: occurredAt, timeZone: timeZone)
        timeZoneIdentifier = timeZone.identifier
        utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
    }
}

@Model
final class MedicationRecord {
    @Attribute(.unique) var conceptIdentifier: String
    var displayName: String
    var nickname: String?
    var generalForm: String?
    var isArchived: Bool
    var hasSchedule: Bool
    var updatedAt: Date

    init(
        conceptIdentifier: String,
        displayName: String,
        nickname: String?,
        generalForm: String?,
        isArchived: Bool,
        hasSchedule: Bool
    ) {
        self.conceptIdentifier = conceptIdentifier
        self.displayName = displayName
        self.nickname = nickname
        self.generalForm = generalForm
        self.isArchived = isArchived
        self.hasSchedule = hasSchedule
        self.updatedAt = Date()
    }
}

@Model
final class MedicationDose {
    @Attribute(.unique) var healthKitUUID: String
    var createdAt: Date
    var updatedAt: Date
    var occurredAt: Date
    var scheduledAt: Date?
    var localDate: String
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var conceptIdentifier: String
    var medicationName: String
    var statusRaw: String
    var healthKitStatusRaw: String
    var doseQuantity: Double?
    var scheduledDoseQuantity: Double?
    var unit: String
    var scheduleType: String
    var sourceName: String?

    init(
        healthKitUUID: String,
        occurredAt: Date,
        scheduledAt: Date?,
        conceptIdentifier: String,
        medicationName: String,
        status: MedicationLogStatus,
        healthKitStatusRaw: String,
        doseQuantity: Double?,
        scheduledDoseQuantity: Double?,
        unit: String,
        scheduleType: String,
        sourceName: String?,
        timeZone: TimeZone = .current
    ) {
        self.healthKitUUID = healthKitUUID
        self.createdAt = Date()
        self.updatedAt = Date()
        self.occurredAt = occurredAt
        self.scheduledAt = scheduledAt
        self.localDate = TimeFormatting.localDateString(for: occurredAt, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.conceptIdentifier = conceptIdentifier
        self.medicationName = medicationName
        self.statusRaw = status.rawValue
        self.healthKitStatusRaw = healthKitStatusRaw
        self.doseQuantity = doseQuantity
        self.scheduledDoseQuantity = scheduledDoseQuantity
        self.unit = unit
        self.scheduleType = scheduleType
        self.sourceName = sourceName
    }
}

@Model
final class WorkoutRecord {
    @Attribute(.unique) var healthKitUUID: String
    var createdAt: Date
    var updatedAt: Date
    var startedAt: Date
    var endedAt: Date
    var durationSeconds: Double
    var localDate: String
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var activityName: String
    var sourceName: String?

    init(
        healthKitUUID: String,
        startedAt: Date,
        endedAt: Date,
        durationSeconds: Double,
        activityName: String,
        sourceName: String?,
        timeZone: TimeZone = .current
    ) {
        self.healthKitUUID = healthKitUUID
        self.createdAt = Date()
        self.updatedAt = Date()
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.localDate = TimeFormatting.localDateString(for: startedAt, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: startedAt, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.activityName = activityName
        self.sourceName = sourceName
    }
}

@Model
final class DailySteps {
    @Attribute(.unique) var localDate: String
    var createdAt: Date
    var updatedAt: Date
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var stepCount: Double?
    var availabilityRaw: String
    var source: String

    init(
        localDate: String,
        stepCount: Double?,
        availability: StepAvailability,
        timeZone: TimeZone = .current
    ) {
        self.localDate = localDate
        self.createdAt = Date()
        self.updatedAt = Date()
        self.timeZoneIdentifier = timeZone.identifier
        let noon = TimeFormatting.calendar(timeZone: timeZone).date(from: DateComponents()) ?? Date()
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: noon, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.stepCount = stepCount
        self.availabilityRaw = availability.rawValue
        self.source = "HealthKit"
    }

    var availability: StepAvailability {
        get { StepAvailability(rawValue: availabilityRaw) ?? .missing }
        set { availabilityRaw = newValue.rawValue }
    }
}

enum TagCatalog {
    static let night = ["ideas", "planning", "problem-solving", "worries", "other"]
    static let daytime = [
        "exceptional focus",
        "calm mind",
        "high motivation",
        "energy crash",
        "distractibility",
        "overstimulation",
        "low mood",
        "unusual side effect",
        "other"
    ]
    static let morningThoughts = ["ideas", "planning", "worries", "other"]
}
