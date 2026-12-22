import Foundation
import SwiftData

enum CustomLabel {
    static let maxNameLength = 24

    /// Trims whitespace and caps the name at 24 characters. Empty means the field stays hidden.
    static func normalizedName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= maxNameLength { return trimmed }
        return String(trimmed.prefix(maxNameLength))
    }

    /// Caps typing length without trimming, so a space between words can still be entered.
    static func cappedTyping(_ raw: String) -> String {
        if raw.count <= maxNameLength { return raw }
        return String(raw.prefix(maxNameLength))
    }

    static func migratedStatusRaw(legacySRaw: String?, customRaw: String?) -> String? {
        if let customRaw, !customRaw.isEmpty { return customRaw }
        if let legacySRaw, !legacySRaw.isEmpty { return legacySRaw }
        return nil
    }

    static func migrate(_ checkIn: CheckIn) {
        let migrated = migratedStatusRaw(legacySRaw: checkIn.sStatusRaw, customRaw: checkIn.customLabelStatusRaw)
        checkIn.customLabelStatusRaw = migrated
        checkIn.sStatusRaw = nil
    }

    @MainActor
    static func migrateStoredValues(in context: ModelContext) throws {
        let checkIns = try context.fetch(FetchDescriptor<CheckIn>())
        var changed = false
        for checkIn in checkIns {
            let beforeCustom = checkIn.customLabelStatusRaw
            let beforeLegacy = checkIn.sStatusRaw
            migrate(checkIn)
            if checkIn.customLabelStatusRaw != beforeCustom || checkIn.sStatusRaw != beforeLegacy {
                changed = true
            }
        }
        if changed {
            try context.save()
        }
    }
}
