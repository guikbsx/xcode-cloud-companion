import Foundation

/// How long Apple's review takes, from what Cumulus saw of past trips through it. The wait runs from Apple's `submittedDate`
/// to the moment the review was seen to start, the review from there to the moment its end was seen; a trip seen in part gives
/// only what is known.
nonisolated enum AppStoreReviewTimes {
    static let sampleSize = 6
    static let minimumSamples = 3

    struct Measure: Sendable, Equatable {
        var versionID: String
        /// Submitted to review started.
        var waiting: TimeInterval?
        /// Review started to review ended.
        var review: TimeInterval?
        /// When the last known end of the trip was seen, to put the trips in order.
        var seenAt: Date
        var outcome: AppStoreReviewCycle.Outcome?
    }

    /// The median of the latest measures and the range they span, for the mini-bar.
    struct Usual: Sendable, Equatable {
        var median: TimeInterval
        var shortest: TimeInterval
        var longest: TimeInterval
        var count: Int

        /// When a thing that started at `start` is likely to end; nil once the median has gone by, when it is “longer than usual”.
        func probableEnd(start: Date, now: Date) -> Date? {
            let end = start.addingTimeInterval(median)
            return end > now ? end : nil
        }

        func isLonger(sinceStart start: Date, now: Date) -> Bool {
            now.timeIntervalSince(start) > median
        }
    }

    static func measures(of cycles: [AppStoreReviewCycle]) -> [Measure] {
        cycles.compactMap { cycle in
            var waiting: TimeInterval?
            if let submitted = cycle.submittedDate, let started = cycle.inReviewSeenAt, started >= submitted {
                waiting = started.timeIntervalSince(submitted)
            }
            var review: TimeInterval?
            if let started = cycle.inReviewSeenAt, let ended = cycle.endSeenAt, ended >= started {
                review = ended.timeIntervalSince(started)
            }
            guard waiting != nil || review != nil, let seenAt = cycle.endSeenAt ?? cycle.inReviewSeenAt else { return nil }
            return Measure(versionID: cycle.versionID, waiting: waiting, review: review, seenAt: seenAt, outcome: cycle.outcome)
        }
    }

    /// The usual wait and the usual review: the median of the latest six measured, and nothing under three.
    static func usual(from cycles: [AppStoreReviewCycle]) -> (waiting: Usual?, review: Usual?) {
        let measured = measures(of: cycles).sorted { $0.seenAt < $1.seenAt }
        return (usual(measured.compactMap(\.waiting)), usual(measured.compactMap(\.review)))
    }

    /// `durations` oldest first.
    private static func usual(_ durations: [TimeInterval]) -> Usual? {
        let latest = Array(durations.suffix(sampleSize))
        guard latest.count >= minimumSamples else { return nil }
        let sorted = latest.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        return Usual(median: median, shortest: sorted[0], longest: sorted[sorted.count - 1], count: sorted.count)
    }
}
