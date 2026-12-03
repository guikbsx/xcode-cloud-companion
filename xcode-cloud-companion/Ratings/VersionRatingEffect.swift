import Foundation

/// What a version did to the rating: the average on the day it came out against the one of the next release, or today's.
/// Only Cumulus's own samples can say it, so a version whose day no sample covers has no effect to show (not followed yet).
nonisolated struct VersionRatingEffect: Equatable, Sendable {
    enum Source: Sendable, Equatable {
        /// Cumulus saw the version go live (`AppStoreObservation.liveSeenAt`).
        case seenLive
        /// The release date the lookup gives for the version the store lists.
        case lookup
        /// The first sample that already names the version.
        case firstSample
    }

    struct Release: Sendable, Equatable {
        var version: String
        var liveSeenAt: Date?
    }

    var version: String
    var releasedAt: Date
    var source: Source
    var before: Double?
    var after: Double?
    /// The next version whose day closes the window; nil while this one is the latest.
    var untilVersion: String?
    /// The reviews written from the release to the next one, or to now.
    var reviewCount: Int

    var delta: Double? {
        guard let before, let after else { return nil }
        return after - before
    }

    /// Below this, a move of the average is not worth saying.
    static let steadyMargin = 0.03

    static func releaseDate(of release: Release, samples: [RatingSample]) -> (date: Date, source: Source)? {
        if let seen = release.liveSeenAt { return (seen, .seenLive) }
        if let date = samples.first(where: { $0.version == release.version && $0.versionReleaseDate != nil })?.versionReleaseDate {
            return (date, .lookup)
        }
        if let first = samples.first(where: { $0.version == release.version }) { return (first.date, .firstSample) }
        return nil
    }

    /// From the oldest release to the latest. `samples` is the country's, oldest first.
    static func effects(
        releases: [Release], samples: [RatingSample], reviews: [CustomerReview], calendar: Calendar = .current
    ) -> [VersionRatingEffect] {
        let samples = samples.sorted { $0.date < $1.date }
        let dated = releases.compactMap { release in
            releaseDate(of: release, samples: samples).map { (version: release.version, date: $0.date, source: $0.source) }
        }
        .sorted { $0.date < $1.date }

        var result: [VersionRatingEffect] = []
        for (index, release) in dated.enumerated() {
            guard let start = samples.first(where: { calendar.isDate($0.date, inSameDayAs: release.date) }) else { continue }
            let next = dated.indices.contains(index + 1) ? dated[index + 1] : nil
            let end: RatingSample? = if let next {
                samples.first { calendar.isDate($0.date, inSameDayAs: next.date) } ?? samples.last { $0.date <= next.date }
            } else {
                samples.last
            }
            let closing = end.flatMap { $0.date > start.date ? $0 : nil }
            let written = reviews.filter { review in
                guard let created = review.createdDate, created >= release.date else { return false }
                return next.map { created < $0.date } ?? true
            }
            result.append(VersionRatingEffect(
                version: release.version, releasedAt: release.date, source: release.source, before: start.average,
                after: closing?.average, untilVersion: next?.version, reviewCount: written.count
            ))
        }
        return result
    }
}
