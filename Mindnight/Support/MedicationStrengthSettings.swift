import Foundation

/// User-confirmed milligrams-per-count mapping for a HealthKit medication concept.
/// Suggestions such as Artige 10 mg are prefills only and never applied until confirmed.
struct MedicationStrengthMapping: Codable, Equatable, Identifiable {
    var conceptIdentifier: String
    var medicationLabel: String
    var milligramsPerCount: Double
    var isConfirmed: Bool
    var suggestedLabel: String?

    var id: String { conceptIdentifier }
}

enum MedicationStrengthSuggestions {
    /// Prefill only for medications whose HealthKit name/nickname looks like Artige.
    /// Never treat this as a universal default for other medications.
    static func artigeSuggestion(
        conceptIdentifier: String,
        displayName: String,
        nickname: String?
    ) -> MedicationStrengthMapping? {
        let haystack = [displayName, nickname ?? ""].joined(separator: " ")
        guard haystack.localizedCaseInsensitiveContains("Artige") else { return nil }
        let label = MedicationNaming.preferredLabel(displayName: displayName, nickname: nickname) ?? "Artige"
        return MedicationStrengthMapping(
            conceptIdentifier: conceptIdentifier,
            medicationLabel: label,
            milligramsPerCount: 10,
            isConfirmed: false,
            suggestedLabel: "Artige 10 mg per tablet"
        )
    }

    static func isCountUnit(_ unit: String) -> Bool {
        let normalized = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "count"
            || normalized == "tablet"
            || normalized == "tablets"
            || normalized.hasPrefix("count")
    }

    static func computedMilligrams(
        quantity: Double?,
        unit: String,
        status: MedicationLogStatus,
        mapping: MedicationStrengthMapping?
    ) -> Double? {
        guard status == .taken else { return nil }
        guard let mapping, mapping.isConfirmed else { return nil }
        guard isCountUnit(unit), let quantity else { return nil }
        return quantity * mapping.milligramsPerCount
    }
}
