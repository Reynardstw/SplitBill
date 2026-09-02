import Foundation

actor AuthRateLimiter {
    private struct Bucket: Sendable {
        var attempts: [Date]
    }

    private var buckets: [String: Bucket] = [:]
    private let maximumAttempts: Int
    private let window: TimeInterval

    init(maximumAttempts: Int = 10, window: TimeInterval = 60) {
        self.maximumAttempts = maximumAttempts
        self.window = window
    }

    func consume(key: String, now: Date = .init()) -> Bool {
        let cutoff = now.addingTimeInterval(-window)
        var attempts = buckets[key]?.attempts.filter { $0 > cutoff } ?? []
        guard attempts.count < maximumAttempts else {
            buckets[key] = .init(attempts: attempts)
            return false
        }
        attempts.append(now)
        buckets[key] = .init(attempts: attempts)
        return true
    }
}
