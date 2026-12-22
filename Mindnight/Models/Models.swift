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

enum PersonalProjectIntensity: String, Codable, CaseIterable, Identifiable {
    case none
    case lessThanOneHour
    case oneToTwoHours
    case twoToFourHours
    case moreThanFourHours
    case notRecorded

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .lessThanOneHour: return "Less than 1 hour"
        case .oneToTwoHours: return "1–2 hours"
        case .twoToFourHours: return "2–4 hours"
        case .moreThanFourHours: return "More than 4 hours"
        case .notRecorded: return "Not recorded"
        }
    }
}

enum ADHDMedicationBenefit: String, Codable, CaseIterable, Identifiable {
    case one = "1"
    case two = "2"
    case three = "3"
    case four = "4"
    case five = "5"
    case notTaken
    case unableToAssess
    case notRecorded

    var id: String { rawValue }

    var label: String {
        switch self {
        case .one: return "1"
        case .two: return "2"
        case .three: return "3"
        case .four: return "4"
        case .five: return "5"
        case .notTaken: return "Not taken"
        case .unableToAssess: return "Unable to assess"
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
        case .notTaken, .unableToAssess, .notRecorded: return nil
        }
    }
}

enum AlcoholStatus: String, Codable, CaseIterable, Identifiable {
    case recorded
    case notRecorded

    var id: String { rawValue }
}

enum MedicationLogStatus: String, Codable {
    case taken
    case skipped
    case unknown
}

enum MetricAvailability: String, Codable {
    case present
    case zero
    case missing
    case partial
    case unavailable
    case denied
}

typealias StepAvailability = MetricAvailability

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
    /// Legacy S values. Launch migration copies these onto `customLabelStatusRaw`.
    var sStatusRaw: String?
    var customLabelStatusRaw: String?
    var eveningNote: String?
    var suggestedBedtime: Date?

    var personalProjectIntensityRaw: String?
    var adhdMedicationBenefitRaw: String?
    var alcoholStatusRaw: String?
    var alcoholStandardDrinks: Double?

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

    var customLabelStatus: OptionalYesNo? {
        get {
            let raw = CustomLabel.migratedStatusRaw(legacySRaw: sStatusRaw, customRaw: customLabelStatusRaw)
            return raw.flatMap(OptionalYesNo.init(rawValue:))
        }
        set {
            customLabelStatusRaw = newValue?.rawValue
            sStatusRaw = nil
        }
    }

    var personalProjectIntensity: PersonalProjectIntensity? {
        get { personalProjectIntensityRaw.flatMap(PersonalProjectIntensity.init(rawValue:)) }
        set { personalProjectIntensityRaw = newValue?.rawValue }
    }

    var adhdMedicationBenefit: ADHDMedicationBenefit? {
        get { adhdMedicationBenefitRaw.flatMap(ADHDMedicationBenefit.init(rawValue:)) }
        set { adhdMedicationBenefitRaw = newValue?.rawValue }
    }

    var alcoholStatus: AlcoholStatus? {
        get { alcoholStatusRaw.flatMap(AlcoholStatus.init(rawValue:)) }
        set { alcoholStatusRaw = newValue?.rawValue }
    }

    func touch(at date: Date = Date(), timeZone: TimeZone = .current) {
        updatedAt = date
        localDate = TimeFormatting.localDateString(for: occurredAt, timeZone: timeZone)
        timeZoneIdentifier = timeZone.identifier
        utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
        schemaVersion = TimeFormatting.schemaVersion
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
        schemaVersion = TimeFormatting.schemaVersion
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
        schemaVersion = TimeFormatting.schemaVersion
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
    /// HealthKit medication display text (not nickname).
    var medicationDisplayName: String = ""
    /// HealthKit nickname when the person set one.
    var medicationNickname: String?
    /// Legacy combined label kept for schema 1 readers; prefer display/nickname fields.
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
        medicationDisplayName: String,
        medicationNickname: String?,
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
        self.medicationDisplayName = medicationDisplayName
        self.medicationNickname = medicationNickname
        self.medicationName = MedicationNaming.preferredLabel(
            displayName: medicationDisplayName,
            nickname: medicationNickname
        ) ?? medicationDisplayName
        self.statusRaw = status.rawValue
        self.healthKitStatusRaw = healthKitStatusRaw
        self.doseQuantity = doseQuantity
        self.scheduledDoseQuantity = scheduledDoseQuantity
        self.unit = unit
        self.scheduleType = scheduleType
        self.sourceName = sourceName
    }

    var status: MedicationLogStatus {
        get { MedicationLogStatus(rawValue: statusRaw) ?? .unknown }
        set { statusRaw = newValue.rawValue }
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
    var averageHeartRateBPM: Double?
    var maxHeartRateBPM: Double?
    var heartRateAvailabilityRaw: String = MetricAvailability.missing.rawValue

    init(
        healthKitUUID: String,
        startedAt: Date,
        endedAt: Date,
        durationSeconds: Double,
        activityName: String,
        sourceName: String?,
        averageHeartRateBPM: Double? = nil,
        maxHeartRateBPM: Double? = nil,
        heartRateAvailability: MetricAvailability = .missing,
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
        self.averageHeartRateBPM = averageHeartRateBPM
        self.maxHeartRateBPM = maxHeartRateBPM
        self.heartRateAvailabilityRaw = heartRateAvailability.rawValue
    }

    var heartRateAvailability: MetricAvailability {
        get { MetricAvailability(rawValue: heartRateAvailabilityRaw) ?? .missing }
        set { heartRateAvailabilityRaw = newValue.rawValue }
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
        availability: MetricAvailability,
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

    var availability: MetricAvailability {
        get { MetricAvailability(rawValue: availabilityRaw) ?? .missing }
        set { availabilityRaw = newValue.rawValue }
    }
}

@Model
final class DailyRestingHeartRate {
    @Attribute(.unique) var localDate: String
    var createdAt: Date
    var updatedAt: Date
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var bpm: Double?
    var unit: String
    var availabilityRaw: String
    var source: String
    var sourceName: String?

    init(
        localDate: String,
        bpm: Double?,
        availability: MetricAvailability,
        sourceName: String? = nil,
        timeZone: TimeZone = .current
    ) {
        self.localDate = localDate
        self.createdAt = Date()
        self.updatedAt = Date()
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: Date(), timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.bpm = bpm
        self.unit = "count/min"
        self.availabilityRaw = availability.rawValue
        self.source = "HealthKit"
        self.sourceName = sourceName
    }

    var availability: MetricAvailability {
        get { MetricAvailability(rawValue: availabilityRaw) ?? .missing }
        set { availabilityRaw = newValue.rawValue }
    }
}

@Model
final class DailyHRV {
    @Attribute(.unique) var localDate: String
    var createdAt: Date
    var updatedAt: Date
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var sdnnMilliseconds: Double?
    var unit: String
    var availabilityRaw: String
    var source: String
    var sourceName: String?

    init(
        localDate: String,
        sdnnMilliseconds: Double?,
        availability: MetricAvailability,
        sourceName: String? = nil,
        timeZone: TimeZone = .current
    ) {
        self.localDate = localDate
        self.createdAt = Date()
        self.updatedAt = Date()
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: Date(), timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.sdnnMilliseconds = sdnnMilliseconds
        self.unit = "ms"
        self.availabilityRaw = availability.rawValue
        self.source = "HealthKit"
        self.sourceName = sourceName
    }

    var availability: MetricAvailability {
        get { MetricAvailability(rawValue: availabilityRaw) ?? .missing }
        set { availabilityRaw = newValue.rawValue }
    }
}

@Model
final class DailyExerciseMinutes {
    @Attribute(.unique) var localDate: String
    var createdAt: Date
    var updatedAt: Date
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var minutes: Double?
    var unit: String
    var availabilityRaw: String
    var source: String

    init(
        localDate: String,
        minutes: Double?,
        availability: MetricAvailability,
        timeZone: TimeZone = .current
    ) {
        self.localDate = localDate
        self.createdAt = Date()
        self.updatedAt = Date()
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: Date(), timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.minutes = minutes
        self.unit = "min"
        self.availabilityRaw = availability.rawValue
        self.source = "HealthKit"
    }

    var availability: MetricAvailability {
        get { MetricAvailability(rawValue: availabilityRaw) ?? .missing }
        set { availabilityRaw = newValue.rawValue }
    }
}

@Model
final class BloodPressureSample {
    @Attribute(.unique) var healthKitUUID: String
    var createdAt: Date
    var updatedAt: Date
    var occurredAt: Date
    var localDate: String
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var systolicMMHg: Double?
    var diastolicMMHg: Double?
    var unit: String
    var availabilityRaw: String
    var source: String
    var sourceName: String?

    init(
        healthKitUUID: String,
        occurredAt: Date,
        systolicMMHg: Double?,
        diastolicMMHg: Double?,
        availability: MetricAvailability,
        sourceName: String?,
        timeZone: TimeZone = .current
    ) {
        self.healthKitUUID = healthKitUUID
        self.createdAt = Date()
        self.updatedAt = Date()
        self.occurredAt = occurredAt
        self.localDate = TimeFormatting.localDateString(for: occurredAt, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: occurredAt, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.systolicMMHg = systolicMMHg
        self.diastolicMMHg = diastolicMMHg
        self.unit = "mmHg"
        self.availabilityRaw = availability.rawValue
        self.source = "HealthKit"
        self.sourceName = sourceName
    }

    var availability: MetricAvailability {
        get { MetricAvailability(rawValue: availabilityRaw) ?? .missing }
        set { availabilityRaw = newValue.rawValue }
    }
}

@Model
final class SleepAnalysisSample {
    @Attribute(.unique) var healthKitUUID: String
    var createdAt: Date
    var updatedAt: Date
    var startedAt: Date
    var endedAt: Date
    var localDate: String
    var timeZoneIdentifier: String
    var utcOffsetSeconds: Int
    var schemaVersion: Int
    var valueRaw: String
    var availabilityRaw: String
    var source: String
    var sourceName: String?

    init(
        healthKitUUID: String,
        startedAt: Date,
        endedAt: Date,
        valueRaw: String,
        availability: MetricAvailability = .present,
        sourceName: String?,
        timeZone: TimeZone = .current
    ) {
        self.healthKitUUID = healthKitUUID
        self.createdAt = Date()
        self.updatedAt = Date()
        self.startedAt = startedAt
        self.endedAt = endedAt
        // Overnight sleep that crosses midnight is attributed to the morning wake date.
        self.localDate = TimeFormatting.morningLocalDate(forNightEvent: endedAt, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = TimeFormatting.utcOffsetSeconds(for: startedAt, timeZone: timeZone)
        self.schemaVersion = TimeFormatting.schemaVersion
        self.valueRaw = valueRaw
        self.availabilityRaw = availability.rawValue
        self.source = "HealthKit"
        self.sourceName = sourceName
    }

    var availability: MetricAvailability {
        get { MetricAvailability(rawValue: availabilityRaw) ?? .missing }
        set { availabilityRaw = newValue.rawValue }
    }
}

enum MedicationNaming {
    static func preferredLabel(displayName: String?, nickname: String?) -> String? {
        let nick = nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let nick, !nick.isEmpty { return nick }
        let display = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let display, !display.isEmpty { return display }
        return nil
    }

    static func isGenericPlaceholder(_ name: String?) -> Bool {
        guard let name else { return true }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty || trimmed == "medication" || trimmed == "meds" || trimmed == "med"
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
