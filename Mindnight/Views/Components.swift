import SwiftUI

struct ScreenBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background {
                if colorScheme == .dark {
                    MindnightTheme.screenBackground
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.90, green: 0.93, blue: 0.98),
                            Color(red: 0.84, green: 0.89, blue: 0.96)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                }
            }
    }
}

extension View {
    func mindnightScreen() -> some View {
        modifier(ScreenBackground())
    }
}

struct LargeActionButton: View {
    let title: String
    let subtitle: String
    let systemImage: String
    var completed: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(MindnightTheme.accent)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if completed {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(MindnightTheme.accent)
                        .accessibilityLabel("Done")
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(
                colorScheme == .dark ? MindnightTheme.softCard : Color.white.opacity(0.88),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }
}

struct HalfWidthActionButton: View {
    let title: String
    let subtitle: String
    let systemImage: String
    var pressed: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: systemImage)
                        .font(.title3)
                        .foregroundStyle(pressed ? MindnightTheme.selectedForeground : MindnightTheme.accent)
                    Spacer(minLength: 0)
                    if pressed {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(pressed ? MindnightTheme.selectedForeground.opacity(0.95) : MindnightTheme.accent)
                            .accessibilityLabel("Saved")
                    }
                }
                Text(title)
                    .font(.headline)
                    .foregroundStyle(pressed ? MindnightTheme.selectedForeground : .primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(pressed ? MindnightTheme.selectedForeground.opacity(0.9) : .secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
            .background(
                pressed
                    ? MindnightTheme.selectedFill
                    : (colorScheme == .dark ? MindnightTheme.softCard : Color.white.opacity(0.88)),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }
}

struct ScalePicker: View {
    let title: String
    let lowLabel: String
    let highLabel: String
    @Binding var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { score in
                    Button {
                        value = (value == score) ? nil : score
                    } label: {
                        Text("\(score)")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(value == score ? MindnightTheme.selectedForeground : .primary)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(
                                value == score ? MindnightTheme.selectedFill : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) \(score)")
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(lowLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(highLabel)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            Button("Skip") { value = nil }
                .font(.subheadline)
        }
        .padding(.vertical, 6)
    }
}

struct ChipToggle: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? MindnightTheme.selectedForeground : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .background(
                    selected ? MindnightTheme.selectedFill : Color(.tertiarySystemFill),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}

struct OptionalNoteField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            TextField("Optional", text: $text, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
        }
    }
}

struct PrimarySaveButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .tint(MindnightTheme.accent)
    }
}

struct PrivacyCover: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                MindnightTheme.screenBackground
            } else {
                Color(.systemBackground)
                    .ignoresSafeArea()
            }
            VStack(spacing: 12) {
                Image(systemName: "moon.stars")
                    .font(.largeTitle)
                    .foregroundStyle(MindnightTheme.accent)
                Text("Mindnight")
                    .font(.title2.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}
