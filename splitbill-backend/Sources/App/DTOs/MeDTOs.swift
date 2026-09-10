import Foundation
import Vapor

struct RecentBillsResponse: Content {

    let youAreOwedTotal: Int64

    let youOweTotal: Int64
    let bills: [RecentBillResponse]
}

struct RecentBillResponse: Content {
    let id: UUID
    let groupID: UUID?
    let groupName: String?
    let title: String
    let occurredAt: Date

    let netAmount: Int64

    let isSettled: Bool
    let payerDisplayName: String

    let needsAction: Bool
}
