import SwiftUI

/// Alur pembuatan bill dari Home, dua tahap dalam satu sheet.
///
/// Tahap 1 memilih peserta, tahap 2 mengisi bill. Masuk dari dalam grup berarti
/// langsung ke tahap 2, karena pesertanya sudah jelas.
///
/// Kalau yang dipilih **hanya satu grup utuh** tanpa tambahan siapa pun, bill
/// dianggap milik grup itu -- persis seperti dibuat dari dalam grupnya. Selain
/// itu bill dibuat lepas, tanpa grup penampung apa pun.
struct NewBillFlowScreen: View {
    private enum Stage {
        case picking
        case group(GroupDetail)
        case standalone(participants: [GroupParticipant], pendingGuests: [NewGuestParticipantRequest])
    }

    @State private var adHocPicker: AdHocParticipantPickerViewModel
    @State private var stage: Stage = .picking
    @State private var isPreparing = false
    @Environment(\.dismiss) private var dismiss

    private let groupClient: any GroupClient
    private let expenseClient: any ExpenseClient
    private let receiptImporter: any ReceiptImporter
    let onCreated: @MainActor (ExpenseDetail) -> Void

    init(
        groupClient: any GroupClient,
        friendshipClient: any FriendshipClient,
        expenseClient: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        onCreated: @escaping @MainActor (ExpenseDetail) -> Void
    ) {
        _adHocPicker = State(initialValue: .init(groupClient: groupClient, friendshipClient: friendshipClient))
        self.groupClient = groupClient
        self.expenseClient = expenseClient
        self.receiptImporter = receiptImporter
        self.onCreated = onCreated
    }

    var body: some View {
        switch stage {
        case .picking:
            // Ditampilkan langsung sebagai isi sheet, bukan sheet di atas sheet.
            AdHocParticipantPickerSheet(model: adHocPicker) { draft, _ in
                Task { await prepare(draft) }
            } onCancel: {
                dismiss()
            }
            .overlay {
                if isPreparing {
                    ProgressView()
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .disabled(isPreparing)

        case .group(let group):
            ManualExpenseScreen(
                group: group,
                client: expenseClient,
                receiptImporter: receiptImporter,
                onCreated: onCreated
            )

        case .standalone(let participants, let pendingGuests):
            ManualExpenseScreen(
                participants: participants,
                pendingGuests: pendingGuests,
                client: expenseClient,
                receiptImporter: receiptImporter,
                onChangeParticipants: { stage = .picking },
                onCreated: onCreated
            )
        }
    }

    /// Menentukan bill ini milik grup atau lepas, lalu menyiapkan pesertanya.
    private func prepare(_ draft: AdHocParticipantDraft) async {
        isPreparing = true
        adHocPicker.pickerErrorMessage = nil
        defer { isPreparing = false }

        let isWholeGroup = draft.groupIDs.count == 1 && draft.friendEmails.isEmpty && draft.guestNames.isEmpty

        do {
            if isWholeGroup, let groupID = draft.groupIDs.first {
                stage = .group(try await groupClient.group(id: groupID))
                return
            }

            var participants: [GroupParticipant] = []
            var seen: Set<UUID> = []

            for groupID in draft.groupIDs {
                for member in try await groupClient.group(id: groupID).members where seen.insert(member.participantID).inserted {
                    participants.append(member)
                }
            }

            let resolved = try await expenseClient.resolveParticipants(friendEmails: Array(draft.friendEmails))
            for participant in resolved where seen.insert(participant.participantID).inserted {
                participants.append(participant.asGroupParticipant)
            }

            // UUID tamu dibuat di sini dan barisnya baru lahir di server saat
            // Create ditekan, supaya draf yang ditinggal tidak menyisakan apa pun.
            var pendingGuests: [NewGuestParticipantRequest] = []
            for name in draft.guestNames {
                let guest = NewGuestParticipantRequest(id: UUID(), name: name)
                pendingGuests.append(guest)
                participants.append(
                    GroupParticipant(
                        membershipID: nil,
                        participantID: guest.id,
                        role: .member,
                        status: .accepted,
                        kind: "guest",
                        user: nil,
                        guestName: name
                    )
                )
            }

            guard participants.count >= 2 else {
                adHocPicker.pickerErrorMessage = "A bill needs at least two participants."
                return
            }

            stage = .standalone(participants: participants, pendingGuests: pendingGuests)
        } catch {
            adHocPicker.pickerErrorMessage = error.localizedDescription
        }
    }
}
