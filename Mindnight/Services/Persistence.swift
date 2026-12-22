import Foundation
import SwiftData

enum Persistence {
    static let modelTypes: [any PersistentModel.Type] = [
        CheckIn.self,
        NightEvent.self,
        DaytimeEvent.self,
        MedicationRecord.self,
        MedicationDose.self,
        WorkoutRecord.self,
        DailySteps.self,
        DailyRestingHeartRate.self,
        DailyHRV.self,
        DailyExerciseMinutes.self,
        BloodPressureSample.self,
        SleepAnalysisSample.self
    ]

    static func makeContainer() -> ModelContainer {
        let schema = Schema(modelTypes)
        let storeURL = storeDirectory().appendingPathComponent("Mindnight.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            applyFileProtection(to: storeDirectory())
            applyFileProtection(to: storeURL)
            return container
        } catch {
            fatalError("Could not open the local Mindnight store.")
        }
    }

    static func previewContainer() -> ModelContainer {
        let schema = Schema(modelTypes)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not open the Mindnight preview store.")
        }
    }

    static func storeDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("Mindnight", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        applyFileProtection(to: directory)
        return directory
    }

    static func applyFileProtection(to url: URL) {
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete],
            ofItemAtPath: url.path
        )
    }

    @MainActor
    static func deleteAll(in context: ModelContext) throws {
        try context.delete(model: CheckIn.self)
        try context.delete(model: NightEvent.self)
        try context.delete(model: DaytimeEvent.self)
        try context.delete(model: MedicationRecord.self)
        try context.delete(model: MedicationDose.self)
        try context.delete(model: WorkoutRecord.self)
        try context.delete(model: DailySteps.self)
        try context.delete(model: DailyRestingHeartRate.self)
        try context.delete(model: DailyHRV.self)
        try context.delete(model: DailyExerciseMinutes.self)
        try context.delete(model: BloodPressureSample.self)
        try context.delete(model: SleepAnalysisSample.self)
        try context.save()
    }
}
