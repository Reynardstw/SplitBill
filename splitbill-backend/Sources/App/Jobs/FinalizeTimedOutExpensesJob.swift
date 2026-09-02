import Fluent
import Queues

struct FinalizeTimedOutExpensesJob: AsyncScheduledJob {
    func run(context: QueueContext) async throws {
        try await ExpenseFinalizationService().finalizeTimedOutExpenses(on: context.application.db)
    }
}
