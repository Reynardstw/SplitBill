import Fluent
import Foundation

final class GroupMember: Model, @unchecked Sendable {
    static let schema = "group_members"

    @ID(key: .id) var id: UUID?
    @Parent(key: "group_id") var group: BillGroup
    @Parent(key: "participant_id") var participant: Participant
    @Field(key: "role") var role: String
    @Field(key: "status") var status: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(groupID: UUID, participantID: UUID, role: GroupMemberRole, status: GroupMemberStatus = .accepted) {
        self.$group.id = groupID
        self.$participant.id = participantID
        self.role = role.rawValue
        self.status = status.rawValue
    }
}
