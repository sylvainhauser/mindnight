import Foundation
import Combine

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    @Published var morningReminderHour: Int {
        didSet { defaults.set(morningReminderHour, forKey: Keys.morningHour) }
    }
    @Published var morningReminderMinute: Int {
        didSet { defaults.set(morningReminderMinute, forKey: Keys.morningMinute) }
    }
    @Published var eveningReminderHour: Int {
        didSet { defaults.set(eveningReminderHour, forKey: Keys.eveningHour) }
    }
    @Published var eveningReminderMinute: Int {
        didSet { defaults.set(eveningReminderMinute, forKey: Keys.eveningMinute) }
    }
    @Published var morningReminderEnabled: Bool {
        didSet { defaults.set(morningReminderEnabled, forKey: Keys.morningEnabled) }
    }
    @Published var eveningReminderEnabled: Bool {
        didSet { defaults.set(eveningReminderEnabled, forKey: Keys.eveningEnabled) }
    }
    @Published var customLabelName: String {
        didSet { defaults.set(customLabelName, forKey: Keys.customLabelName) }
    }
    @Published var showCustomLabelField: Bool {
        didSet { defaults.set(showCustomLabelField, forKey: Keys.showCustomLabelField) }
    }
    @Published var includeCustomLabelInExport: Bool {
        didSet { defaults.set(includeCustomLabelInExport, forKey: Keys.includeCustomLabelInExport) }
    }
    @Published var lockEnabled: Bool {
        didSet { defaults.set(lockEnabled, forKey: Keys.lockEnabled) }
    }
    @Published var importHistoryDays: Int {
        didSet { defaults.set(importHistoryDays, forKey: Keys.importHistoryDays) }
    }
    @Published var lastExportAt: Date? {
        didSet { defaults.set(lastExportAt, forKey: Keys.lastExportAt) }
    }
    @Published var lastFolderExportAt: Date? {
        didSet { defaults.set(lastFolderExportAt, forKey: Keys.lastFolderExportAt) }
    }
    @Published var folderBookmark: Data? {
        didSet { defaults.set(folderBookmark, forKey: Keys.folderBookmark) }
    }
    @Published var healthAccessRequested: Bool {
        didSet { defaults.set(healthAccessRequested, forKey: Keys.healthAccessRequested) }
    }
    @Published var pendingBedtime: Date? {
        didSet { defaults.set(pendingBedtime, forKey: Keys.pendingBedtime) }
    }
    @Published var pendingWakeTime: Date? {
        didSet { defaults.set(pendingWakeTime, forKey: Keys.pendingWakeTime) }
    }
    @Published var medicationStrengthMappings: [MedicationStrengthMapping] {
        didSet { saveMedicationStrengthMappings() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        morningReminderHour = defaults.object(forKey: Keys.morningHour) as? Int ?? 7
        morningReminderMinute = defaults.object(forKey: Keys.morningMinute) as? Int ?? 0
        eveningReminderHour = defaults.object(forKey: Keys.eveningHour) as? Int ?? 22
        eveningReminderMinute = defaults.object(forKey: Keys.eveningMinute) as? Int ?? 0
        morningReminderEnabled = defaults.object(forKey: Keys.morningEnabled) as? Bool ?? true
        eveningReminderEnabled = defaults.object(forKey: Keys.eveningEnabled) as? Bool ?? true
        customLabelName = CustomLabel.normalizedName(defaults.string(forKey: Keys.customLabelName) ?? "")
        showCustomLabelField = Self.migratedBool(
            defaults: defaults,
            newKey: Keys.showCustomLabelField,
            legacyKey: Keys.showSField
        )
        includeCustomLabelInExport = Self.migratedBool(
            defaults: defaults,
            newKey: Keys.includeCustomLabelInExport,
            legacyKey: Keys.includeSInExport
        )
        lockEnabled = defaults.object(forKey: Keys.lockEnabled) as? Bool ?? true
        let storedDays = defaults.object(forKey: Keys.importHistoryDays) as? Int ?? 30
        importHistoryDays = max(1, storedDays)
        lastExportAt = defaults.object(forKey: Keys.lastExportAt) as? Date
        lastFolderExportAt = defaults.object(forKey: Keys.lastFolderExportAt) as? Date
        folderBookmark = defaults.data(forKey: Keys.folderBookmark)
        healthAccessRequested = defaults.bool(forKey: Keys.healthAccessRequested)
        pendingBedtime = defaults.object(forKey: Keys.pendingBedtime) as? Date
        pendingWakeTime = defaults.object(forKey: Keys.pendingWakeTime) as? Date
        medicationStrengthMappings = Self.loadMedicationStrengthMappings(from: defaults)
        persistMigratedPrivacySettings()
    }

    var normalizedCustomLabelName: String {
        CustomLabel.normalizedName(customLabelName)
    }

    var isCustomLabelVisible: Bool {
        showCustomLabelField && !normalizedCustomLabelName.isEmpty
    }

    var shouldIncludeCustomLabelInExport: Bool {
        includeCustomLabelInExport && !normalizedCustomLabelName.isEmpty
    }

    func setCustomLabelName(_ raw: String) {
        customLabelName = CustomLabel.normalizedName(raw)
        if customLabelName.isEmpty {
            includeCustomLabelInExport = false
        }
    }

    var morningReminderDate: Date {
        get { date(hour: morningReminderHour, minute: morningReminderMinute) }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            morningReminderHour = parts.hour ?? 7
            morningReminderMinute = parts.minute ?? 0
        }
    }

    var eveningReminderDate: Date {
        get { date(hour: eveningReminderHour, minute: eveningReminderMinute) }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            eveningReminderHour = parts.hour ?? 22
            eveningReminderMinute = parts.minute ?? 0
        }
    }

    func recordSleepNow() {
        pendingBedtime = Date()
    }

    func recordWakeNow() {
        pendingWakeTime = Date()
    }

    /// First tap records now; second tap clears the saved time.
    @discardableResult
    func toggleSleepNow() -> Bool {
        if pendingBedtime != nil {
            pendingBedtime = nil
            return false
        }
        pendingBedtime = Date()
        return true
    }

    /// First tap records now; second tap clears the saved time.
    @discardableResult
    func toggleWakeNow() -> Bool {
        if pendingWakeTime != nil {
            pendingWakeTime = nil
            return false
        }
        pendingWakeTime = Date()
        return true
    }

    func clearPendingSleepTimes() {
        pendingBedtime = nil
        pendingWakeTime = nil
    }

    func strengthMapping(for conceptIdentifier: String) -> MedicationStrengthMapping? {
        medicationStrengthMappings.first { $0.conceptIdentifier == conceptIdentifier }
    }

    func upsertStrengthMapping(_ mapping: MedicationStrengthMapping) {
        if let index = medicationStrengthMappings.firstIndex(where: { $0.conceptIdentifier == mapping.conceptIdentifier }) {
            medicationStrengthMappings[index] = mapping
        } else {
            medicationStrengthMappings.append(mapping)
        }
    }

    func ensureStrengthSuggestion(for record: MedicationRecord) {
        if strengthMapping(for: record.conceptIdentifier) != nil { return }
        if let suggestion = MedicationStrengthSuggestions.artigeSuggestion(
            conceptIdentifier: record.conceptIdentifier,
            displayName: record.displayName,
            nickname: record.nickname
        ) {
            medicationStrengthMappings.append(suggestion)
        }
    }

    private func persistMigratedPrivacySettings() {
        defaults.set(customLabelName, forKey: Keys.customLabelName)
        defaults.set(showCustomLabelField, forKey: Keys.showCustomLabelField)
        defaults.set(includeCustomLabelInExport, forKey: Keys.includeCustomLabelInExport)
        defaults.removeObject(forKey: Keys.showSField)
        defaults.removeObject(forKey: Keys.includeSInExport)
    }

    private static func migratedBool(defaults: UserDefaults, newKey: String, legacyKey: String) -> Bool {
        if defaults.object(forKey: newKey) != nil {
            return defaults.bool(forKey: newKey)
        }
        if defaults.object(forKey: legacyKey) != nil {
            return defaults.bool(forKey: legacyKey)
        }
        return false
    }

    private func saveMedicationStrengthMappings() {
        if let data = try? JSONEncoder().encode(medicationStrengthMappings) {
            defaults.set(data, forKey: Keys.medicationStrengthMappings)
        }
    }

    private static func loadMedicationStrengthMappings(from defaults: UserDefaults) -> [MedicationStrengthMapping] {
        guard let data = defaults.data(forKey: Keys.medicationStrengthMappings),
              let decoded = try? JSONDecoder().decode([MedicationStrengthMapping].self, from: data) else {
            return []
        }
        return decoded
    }

    private func date(hour: Int, minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(hour: hour, minute: minute)) ?? Date()
    }

    private enum Keys {
        static let morningHour = "morningReminderHour"
        static let morningMinute = "morningReminderMinute"
        static let eveningHour = "eveningReminderHour"
        static let eveningMinute = "eveningReminderMinute"
        static let morningEnabled = "morningReminderEnabled"
        static let eveningEnabled = "eveningReminderEnabled"
        static let customLabelName = "customLabelName"
        static let showCustomLabelField = "showCustomLabelField"
        static let includeCustomLabelInExport = "includeCustomLabelInExport"
        static let showSField = "showSField"
        static let includeSInExport = "includeSInExport"
        static let lockEnabled = "lockEnabled"
        static let importHistoryDays = "importHistoryDays"
        static let lastExportAt = "lastExportAt"
        static let lastFolderExportAt = "lastFolderExportAt"
        static let folderBookmark = "folderBookmark"
        static let healthAccessRequested = "healthAccessRequested"
        static let pendingBedtime = "pendingBedtime"
        static let pendingWakeTime = "pendingWakeTime"
        static let medicationStrengthMappings = "medicationStrengthMappings"
    }
}
