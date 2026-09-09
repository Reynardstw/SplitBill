import SwiftUI

struct ParticipantAvatarButton: View {
    let name: String
    let isGuest: Bool
    let isSelected: Bool
    let action: () -> Void

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .bottomTrailing) {
                    Circle()
                        .fill(isGuest ? Color.gray.opacity(0.25) : Color.accentColor.opacity(0.2))
                        .frame(width: 56, height: 56)
                        .overlay(
                            Text(initials)
                                .font(.headline)
                                .foregroundStyle(isGuest ? Color.secondary : Color.accentColor)
                        )
                        .overlay(
                            Circle().strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2)
                        )
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .font(.system(size: 18))
                            .background(Circle().fill(.white))
                    }
                }
                Text(name)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: 72)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
