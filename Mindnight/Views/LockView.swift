import SwiftUI

struct LockView: View {
    @ObservedObject var lock: LockController

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 44))
            Text("Mindnight is locked")
                .font(.title2.weight(.semibold))
            Text("Use Face ID or your device passcode.")
                .foregroundStyle(.secondary)
            if let lastError = lock.lastError {
                Text(lastError)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            Button("Unlock") {
                Task { @MainActor in
                    await lock.unlock()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Spacer()
        }
        .padding()
        .mindnightScreen()
        .task {
            await lock.unlock()
        }
    }
}
