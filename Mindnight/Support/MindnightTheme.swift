import SwiftUI

enum MindnightTheme {
    /// Calm mid blue used for tints and selected controls.
    static let accent = Color(red: 0.32, green: 0.45, blue: 0.70)

    /// Stronger fill so selected 1–5 and chips stay readable.
    static let selectedFill = Color(red: 0.24, green: 0.38, blue: 0.64)

    static let selectedForeground = Color.white

    static let softCard = Color(red: 0.14, green: 0.18, blue: 0.28).opacity(0.92)

    static var screenBackground: some View {
        LinearGradient(
            colors: [
                Color(red: 0.07, green: 0.10, blue: 0.18),
                Color(red: 0.10, green: 0.14, blue: 0.24)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    static let midnightFolderName = "Midnight"
}
