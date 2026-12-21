import Foundation
import LocalAuthentication
import Combine

@MainActor
final class LockController: ObservableObject {
    @Published var isLocked: Bool
    @Published var lastError: String?

    init(lockEnabled: Bool = true) {
        isLocked = lockEnabled
    }

    func lockIfNeeded(enabled: Bool) {
        if enabled {
            isLocked = true
        } else {
            isLocked = false
        }
    }

    func unlock() async {
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastError = "Face ID or a device passcode is required to open Mindnight."
            isLocked = true
            return
        }

        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock Mindnight"
            )
            isLocked = !success
            lastError = success ? nil : "Could not unlock Mindnight."
        } catch {
            lastError = "Unlock cancelled."
            isLocked = true
        }
    }
}
