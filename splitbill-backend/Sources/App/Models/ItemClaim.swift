import Fluent
import Foundation

final class ItemClaim: Model, @unchecked Sendable {
    static let schema = "item_claims"

    @ID(key: .id) var id: UUID?
    @Parent(key: "item_id") var item: ExpenseItem
    @Parent(key: "participant_id") var participant: Participant
    @OptionalParent(key: "assigned_by") var assignedBy: User?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(itemID: UUID, participantID: UUID, assignedBy: UUID?) {
        self.$item.id = itemID
        self.$participant.id = participantID
        self.$assignedBy.id = assignedBy
    }
}
