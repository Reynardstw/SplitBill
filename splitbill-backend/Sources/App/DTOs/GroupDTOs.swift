import Fluent
import Vapor

struct CreateGroupRequest: Content {
    let name: String
}

struct AddGroupMemberRequest: Content {
    let email: String
}

struct AddGuestRequest: Content {
    let name: String
}

struct GroupSummaryResponse: Content {
    let id: UUID
    let name: String
    let role: GroupMemberRole
    let createdAt: Date?

    init(membership: GroupMember) throws {
        self.id = try membership.group.requireID()
        self.name = membership.group.name
        self.role = GroupMemberRole(rawValue: membership.role) ?? .member
        self.createdAt = membership.group.createdAt
    }
}

struct GroupDetailResponse: Content {
    let id: UUID
    let name: String
    let createdBy: UUID
    let createdAt: Date?
    let members: [GroupParticipantResponse]

    init(group: BillGroup, members: [GroupParticipantResponse]) throws {
        self.id = try group.requireID()
        self.name = group.name
        self.createdBy = group.$creator.id
        self.createdAt = group.createdAt
        self.members = members
    }
}

struct GroupParticipantResponse: Content {
    let membershipID: UUID
    let participantID: UUID
    let role: GroupMemberRole
    let status: GroupMemberStatus
    let kind: String
    let user: UserResponse?
    let guestName: String?

    init(member: GroupMember) throws {
        self.membershipID = try member.requireID()
        self.participantID = try member.participant.requireID()
        self.role = GroupMemberRole(rawValue: member.role) ?? .member
        self.status = GroupMemberStatus(rawValue: member.status) ?? .accepted
        if let user = member.participant.user {
            self.kind = "user"
            self.user = try .init(user: user)
            self.guestName = nil
        } else {
            self.kind = "guest"
            self.user = nil
            self.guestName = member.participant.guestName
        }
    }
}

struct GroupInvitationResponse: Content {
    let membershipID: UUID
    let groupID: UUID
    let groupName: String
    let invitedBy: UserResponse
    let createdAt: Date?

    init(membership: GroupMember) throws {
        self.membershipID = try membership.requireID()
        self.groupID = try membership.group.requireID()
        self.groupName = membership.group.name
        self.invitedBy = try .init(user: membership.group.creator)
        self.createdAt = membership.createdAt
    }
}
