import Fluent
import Vapor

struct SettlementActionResponse: Content {
    let id: UUID
    let status: SettlementStatus
    let transferredAt: Date?
    let confirmedAt: Date?

    init(settlement: Settlement) throws {
        self.id = try settlement.requireID()
        self.status = SettlementStatus(rawValue: settlement.status) ?? .pending
        self.transferredAt = settlement.transferredAt
        self.confirmedAt = settlement.confirmedAt
    }

    init(adjustment: SettlementAdjustment) throws {
        self.id = try adjustment.requireID()
        self.status = SettlementStatus(rawValue: adjustment.status) ?? .pending
        self.transferredAt = adjustment.transferredAt
        self.confirmedAt = adjustment.confirmedAt
    }
}
