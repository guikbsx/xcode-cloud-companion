import Foundation

/// The sentence a page of ratings opens on. It says what the samples Cumulus took show, never more: a rating has no history at
/// Apple, so nothing here is Apple's to claim. The second half is the subject of the page's other data (the reviews), when it has one.
nonisolated struct RatingsHeadline: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// The app is not in the store of the chosen country.
        case notInStore
        /// Nobody has rated the app there.
        case notRated
        /// Fewer than seven days of samples.
        case collecting(since: Date)
        case rose(sinceVersion: String)
        case fell(afterVersion: String)
        case steady
        /// No version to blame: the first sample against the last.
        case roseSince(Date)
        case fellSince(Date)
    }

    struct Facts: Sendable {
        var appName: String
        var isNotInStore = false
        /// The country's, oldest first.
        var samples: [RatingSample]
        var effects: [VersionRatingEffect] = []
        var now: Date
        var calendar: Calendar = .current
    }

    static let collectingDays = 7

    var kind: Kind
    var parts: [OverviewHeadline.Part]
    /// The other half of the sentence, when the page has one to add.
    var secondParts: [OverviewHeadline.Part]

    var text: String {
        let first = parts.map(\.text).joined()
        let second = secondParts.map(\.text).joined()
        return second.isEmpty ? first : first + " " + second
    }

    static func kind(for facts: Facts) -> Kind {
        if facts.isNotInStore { return .notInStore }
        let samples = facts.samples.sorted { $0.date < $1.date }
        guard let first = samples.first, let last = samples.last, last.average != nil else { return .notRated }
        let days = facts.calendar.dateComponents(
            [.day], from: facts.calendar.startOfDay(for: first.date), to: facts.calendar.startOfDay(for: facts.now)
        ).day ?? 0
        if days < collectingDays { return .collecting(since: first.date) }
        let margin = VersionRatingEffect.steadyMargin
        if let effect = facts.effects.last(where: { $0.delta != nil }), let delta = effect.delta {
            if delta >= margin { return .rose(sinceVersion: effect.version) }
            if delta <= -margin { return .fell(afterVersion: effect.version) }
            return .steady
        }
        guard let start = samples.first(where: { $0.average != nil })?.average, let end = last.average else { return .steady }
        let delta = end - start
        if delta >= margin { return .roseSince(first.date) }
        if delta <= -margin { return .fellSince(first.date) }
        return .steady
    }

    /// `secondHalf` is a marked sentence of the page's other subject, `**` around the part to put forward.
    static func make(_ facts: Facts, secondHalf: String? = nil, words: RatingsWords = RatingsWords()) -> RatingsHeadline {
        let kind = kind(for: facts)
        let marked = words.sentence(for: kind, appName: facts.appName, now: facts.now)
        return RatingsHeadline(
            kind: kind, parts: OverviewHeadlineWords.parts(of: marked),
            secondParts: secondHalf.map(OverviewHeadlineWords.parts(of:)) ?? []
        )
    }

    /// “Read every day by Cumulus since Nov 18.” Nil before the first sample.
    static func sourceLine(samples: [RatingSample], now: Date, words: RatingsWords = RatingsWords()) -> String? {
        samples.map(\.date).min().map { words.sourceLine(since: $0, now: now) }
    }
}
