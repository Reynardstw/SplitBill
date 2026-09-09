import SwiftUI

struct AddParticipantTileButton: View {
    let caption: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color(white: 0.1))
                    .frame(width: 56, height: 56)
                    .glassEffect(.regular.interactive(), in: .circle)
                Text(caption)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 72)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(caption)
    }
}
