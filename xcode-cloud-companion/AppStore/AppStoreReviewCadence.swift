import Foundation

/// When an app's App Store versions are asked for. A version in the review or being released is followed closely, one that waits
/// for the developer to release it every hour, and the rest of the time a day is enough. Nothing is asked while the hour's
/// requests are nearly spent.
nonisolated enum AppStoreReviewCadence {
    static let activeInterval: TimeInterval = 15 * 60
    static let publishInterval: TimeInterval = 3600
    static let idleInterval: TimeInterval = 24 * 3600

    /// Something is about to change by itself: a version waits for the review, is reviewed, is being processed after its
    /// approval, or is being released in phases.
    static func isActive(_ reading: AppStoreAppReading) -> Bool {
        reading.versions.contains {
            [.waitingForReview, .inReview, .processingForDistribution, .pendingAppleRelease].contains($0.state) || $0.phasedRelease?.state == .active
        } || reading.submissions.contains { [.waitingForReview, .inReview, .canceling, .completing].contains($0.state) }
    }

    /// An approved version only waits for the developer to release it.
    static func waitsForDeveloper(_ reading: AppStoreAppReading) -> Bool {
        reading.versions.contains { $0.state == .pendingDeveloperRelease }
    }

    static func interval(for reading: AppStoreAppReading) -> TimeInterval {
        if isActive(reading) { return activeInterval }
        return waitsForDeveloper(reading) ? publishInterval : idleInterval
    }

    /// `lastFailure` is when the last attempt failed in this session: a failed read is tried again at the quick pace, not at once.
    static func isDue(reading: AppStoreAppReading?, lastFailure: Date? = nil, now: Date, remainingRequests: Int? = nil) -> Bool {
        if let remainingRequests, remainingRequests <= SyncSchedule.criticalRemaining { return false }
        if let lastFailure, now.timeIntervalSince(lastFailure) < activeInterval { return false }
        guard let reading else { return true }
        return now.timeIntervalSince(reading.readAt) >= interval(for: reading)
    }
}
