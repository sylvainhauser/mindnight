import SwiftUI

struct LockView: View {
    @ObservedObject var lock: LockController
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            // Opaque full-bleed cover so Today never leaks at the safe-area edges.
            lockBackground
                .ignoresSafeArea()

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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            await lock.unlock()
        }
    }

    @ViewBuilder
    private var lockBackground: some View {
        if colorScheme == .dark {
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.10, blue: 0.18),
                    Color(red: 0.10, green: 0.14, blue: 0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            Color(.systemBackground)
        }
    }
}
