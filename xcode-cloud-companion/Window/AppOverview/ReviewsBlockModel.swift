import Foundation

/// The “what people say” block of an app's page: a headline that explains the rating, a pill for each version followed, the topics
/// of the reviews (grouped on this Mac), and Apple's summary. Pure: it reads what the stores know and asks for nothing.
nonisolated struct ReviewsBlockModel: Equatable, Sendable {
    static let blockID = "reviews.block"
    static let latestCount = 5
    static let maximumPills = 6
    static let extractLimit = 72

    enum Trend: Equatable, Sendable {
        case newSince(String)
        case noneSince(String)
    }

    struct ReviewLine: Identifiable, Equatable, Sendable {
        let id: String
        let rating: Int?
        let title: String?
        let body: String?
        let meta: String
        let spoken: String
    }

    struct Topic: Identifiable, Equatable, Sendable {
        /// What a click on the page's “to watch” line scrolls to.
        let id: String
        let name: String
        let count: Int
        /// Reviews with one star to five.
        let distribution: [Int]
        let average: Double?
        let trend: Trend?
        let trendText: String?
        let extract: String?
        let reviews: [ReviewLine]
        /// New since the latest version and rated three or less.
        let isWorrying: Bool
        let spoken: String
    }

    enum Direction: Equatable, Sendable {
        case up, down, flat
    }

    struct Pill: Identifiable, Equatable, Sendable {
        let id: String
        let version: String
        /// Nil when the version has no second sample yet to be measured against.
        let delta: String?
        let direction: Direction
        /// The version that is live: its pill is outlined.
        let isLatest: Bool
        let since: String
        let spoken: String
    }

    enum Content: Equatable, Sendable {
        /// Reviews were read and none has words in the chosen country.
        case empty(String)
        case topics([Topic], note: String, isLoading: Bool)
        case latest([ReviewLine])
        /// Nothing to show under the pills.
        case none
    }

    struct Quote: Equatable, Sendable {
        let text: String
        let date: String?
        let spoken: String
    }

    let title: [OverviewHeadline.Part]
    let subtitle: String?
    let pills: [Pill]
    /// “4.7 · 312 ratings”, for the button that opens the country menu.
    let figure: String?
    let source: String?
    let content: Content
    let summary: Quote?
    /// The new topic worth a line in “to watch”, for `AppBallModel`.
    let watch: AppBallModel.Watch?
    /// The colour of the headline's emphasized words.
    let tone: OverviewHeadline.Tone

    var titleText: String { title.map(\.text).joined() }

    struct Facts: Sendable {
        var headline: RatingsHeadline
        var samples: [RatingSample]
        var effects: [VersionRatingEffect]
        var reviews: [CustomerReview]
        var summary: ReviewSummary?
        /// Alpha-2, lower case.
        var country: String
        var countryName: String
        /// Nil while the feature is closed or nothing was grouped yet.
        var record: ReviewTopicsRecord?
        var isAIOpen: Bool
        var isGenerating: Bool
        var isReadingReviews: Bool
        var sourceLine: String?
        var now: Date
        var calendar: Calendar = .current
        var locale: Locale = .autoupdatingCurrent
    }

    static func scrollID(forTopic name: String) -> String {
        "reviews.topic." + name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "-")
    }

    static func make(_ facts: Facts) -> ReviewsBlockModel {
        let words = ReviewsBlockWords(locale: facts.locale, calendar: facts.calendar)
        let country = facts.reviews.filter { ReviewTerritory.matches($0.territory, country: facts.country) }
        let latest = facts.effects.last
        let withWords = country.filter(ReviewTopicsInput.hasWords)

        let isFirstReading = SkeletonRules.reviewsBlock(hasReviews: !facts.reviews.isEmpty, isReading: facts.isReadingReviews)
        let topics = facts.isAIOpen ? topics(facts: facts, reviews: country, latest: latest, words: words) : []
        let topicsLoading = facts.isAIOpen && SkeletonRules.reviewTopics(hasRecord: facts.record != nil, isGenerating: facts.isGenerating)
            && ReviewTopicsInput(reviews: facts.reviews) != nil

        let content: Content
        if isFirstReading {
            content = .topics(placeholderTopics, note: words.groupedNote, isLoading: true)
        } else if withWords.isEmpty {
            content = facts.samples.isEmpty && facts.reviews.isEmpty ? .none : .empty(words.empty(country: facts.countryName))
        } else if topicsLoading {
            content = .topics(placeholderTopics, note: words.groupedNote, isLoading: true)
        } else if topics.count >= ReviewTopicsValidator.minimumTopics {
            content = .topics(topics, note: words.groupedNote, isLoading: false)
        } else {
            content = .latest(lines(Array(withWords.sorted(by: newestFirst).prefix(latestCount)), words: words, countryName: facts.countryName, country: facts.country))
        }

        let shownTopics: [Topic] = if case .topics(let list, _, false) = content { list } else { [] }
        return ReviewsBlockModel(
            title: title(facts: facts, topics: shownTopics, words: words),
            subtitle: subtitle(facts: facts, words: words),
            pills: pills(facts.effects, words: words),
            figure: figure(facts: facts, words: words),
            source: facts.sourceLine,
            content: content,
            summary: facts.summary.map { quote($0, words: words) },
            watch: watch(from: shownTopics),
            tone: tone(kind: facts.headline.kind, topics: shownTopics, words: words)
        )
    }

    private static func newestFirst(_ a: CustomerReview, _ b: CustomerReview) -> Bool {
        (a.createdDate ?? .distantPast) > (b.createdDate ?? .distantPast)
    }

    // MARK: Topics

    private static func topics(facts: Facts, reviews country: [CustomerReview], latest: VersionRatingEffect?, words: ReviewsBlockWords) -> [Topic] {
        guard let record = facts.record, let kept = record.topics else { return [] }
        let byID = Dictionary(country.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let hasEarlier = latest.map { release in country.contains { ($0.createdDate ?? .distantFuture) < release.releasedAt } } ?? false
        let hasSince = latest.map { release in country.contains { ($0.createdDate ?? .distantPast) >= release.releasedAt } } ?? false

        let built = kept.compactMap { topic -> Topic? in
            let found = topic.reviewIDs.compactMap { byID[$0] }.sorted(by: newestFirst)
            guard found.count >= ReviewTopicsValidator.minimumReviewsPerTopic else { return nil }
            let ratings = found.compactMap(\.rating).filter { (1...5).contains($0) }
            var distribution = [Int](repeating: 0, count: 5)
            for rating in ratings { distribution[rating - 1] += 1 }
            let average = ratings.isEmpty ? nil : Double(ratings.reduce(0, +)) / Double(ratings.count)
            let trend = trend(of: found, latest: latest, hasEarlier: hasEarlier, hasSince: hasSince)
            let trendText = trend.map { value -> String in
                switch value {
                case .newSince(let version): words.newSince(version)
                case .noneSince(let version): words.noneSince(version)
                }
            }
            let worrying: Bool = if case .newSince? = trend, let average { average <= 3 } else { false }
            return Topic(
                id: scrollID(forTopic: topic.name), name: topic.name, count: found.count, distribution: distribution, average: average,
                trend: trend, trendText: trendText, extract: found.lazy.compactMap(extract).first,
                reviews: lines(found, words: words, countryName: facts.countryName, country: facts.country), isWorrying: worrying,
                spoken: words.topicSpoken(name: topic.name, count: found.count, average: average.map { (($0 * 10).rounded() / 10) }, trend: trendText)
            )
        }
        .enumerated().sorted { first, second in
            first.element.count != second.element.count ? first.element.count > second.element.count : first.offset < second.offset
        }
        .map(\.element)
        return built
    }

    /// “New” when none of the topic's reviews is older than the latest version; “none since” when all of them are, and others
    /// have been written since. Reviews without a date, or no earlier review to compare with, say nothing.
    static func trend(of reviews: [CustomerReview], latest: VersionRatingEffect?, hasEarlier: Bool, hasSince: Bool) -> Trend? {
        guard let latest, !reviews.isEmpty else { return nil }
        let dates = reviews.compactMap(\.createdDate)
        guard dates.count == reviews.count else { return nil }
        if hasEarlier, dates.allSatisfy({ $0 >= latest.releasedAt }) { return .newSince(latest.version) }
        if hasSince, dates.allSatisfy({ $0 < latest.releasedAt }) { return .noneSince(latest.version) }
        return nil
    }

    /// The first sentence of the review, as the person wrote it, kept short.
    static func extract(of review: CustomerReview) -> String? {
        let body = (review.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let source = body.isEmpty ? (review.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : body
        guard !source.isEmpty else { return nil }
        let flat = source.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var sentence = flat
        if let end = flat.range(of: #"[.!?…](\s|$)"#, options: .regularExpression) {
            sentence = String(flat[..<end.upperBound]).trimmingCharacters(in: .whitespaces)
        }
        guard sentence.count > extractLimit else { return sentence }
        let cut = sentence.prefix(extractLimit)
        let atWord = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)
        return atWord.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.-")) + "…"
    }

    private static func lines(_ reviews: [CustomerReview], words: ReviewsBlockWords, countryName: String, country: String) -> [ReviewLine] {
        reviews.map { review in
            let title = (review.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = (review.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let place = ReviewTerritory.alpha2(review.territory).map { RatingsCountry.name(of: $0, locale: words.locale) }
            let meta = words.reviewMeta(nickname: review.nickname, country: place, date: review.createdDate)
            var spoken: [String] = []
            if let rating = review.rating { spoken.append(words.stars(rating)) }
            if !title.isEmpty { spoken.append(title) }
            if !body.isEmpty { spoken.append(body) }
            if !meta.isEmpty { spoken.append(meta) }
            return ReviewLine(
                id: review.id, rating: review.rating, title: title.isEmpty ? nil : title, body: body.isEmpty ? nil : body, meta: meta,
                spoken: spoken.joined(separator: ". ")
            )
        }
    }

    static func watch(from topics: [Topic]) -> AppBallModel.Watch? {
        guard let topic = topics.first(where: \.isWorrying), let average = topic.average else { return nil }
        return AppBallModel.Watch(id: topic.id, topic: topic.name, reviewCount: topic.count, averageRating: average, isNewSinceLastVersion: true)
    }

    /// Greyed stand-ins for the topics, the length of typical ones: never shown as text.
    static let placeholderTopics: [Topic] = (0..<3).map { index in
        Topic(
            id: "placeholder-\(index)", name: "Reminders and notifications", count: 12, distribution: [1, 1, 3, 4, 3], average: 3.8, trend: nil, trendText: "new since 1.4",
            extract: "Finally reminders that do not get lost.", reviews: [], isWorrying: false, spoken: ""
        )
    }

    // MARK: Headline, figures and pills

    private static func title(facts: Facts, topics: [Topic], words: ReviewsBlockWords) -> [OverviewHeadline.Part] {
        var parts = facts.headline.parts
        guard let second = secondHalf(kind: facts.headline.kind, topics: topics, words: words) else { return parts }
        parts.append(OverviewHeadline.Part(text: " ", isEmphasized: false))
        parts += OverviewHeadlineWords.parts(of: second)
        return parts
    }

    /// The topic that explains the move: a complaint that stopped when the rating rose, a new one when it did not.
    static func secondHalf(kind: RatingsHeadline.Kind, topics: [Topic], words: ReviewsBlockWords) -> String? {
        switch kind {
        case .rose, .roseSince:
            guard let topic = topics.first(where: { if case .noneSince? = $0.trend { ($0.average ?? 5) <= 3 } else { false } }) else { return nil }
            return words.complaintsStopped(topic: topic.name)
        case .fell, .fellSince, .steady:
            guard let topic = topics.first(where: \.isWorrying) else { return nil }
            return words.complaintsAreNew(topic: topic.name)
        case .notInStore, .notRated, .collecting:
            return nil
        }
    }

    private static func tone(kind: RatingsHeadline.Kind, topics: [Topic], words: ReviewsBlockWords) -> OverviewHeadline.Tone {
        switch kind {
        case .rose, .roseSince: .good
        case .fell, .fellSince: .warning
        case .steady: secondHalf(kind: kind, topics: topics, words: words) == nil ? .neutral : .warning
        case .notInStore, .notRated, .collecting: .neutral
        }
    }

    private static func subtitle(facts: Facts, words: ReviewsBlockWords) -> String? {
        let samples = facts.samples.sorted { $0.date < $1.date }
        guard let last = samples.last, let average = last.average, last.count > 0 else { return nil }
        var change: Double?
        var days = 0
        if let first = samples.first(where: { $0.average != nil }), let start = first.average {
            days = facts.calendar.dateComponents([.day], from: facts.calendar.startOfDay(for: first.date), to: facts.calendar.startOfDay(for: last.date)).day ?? 0
            let moved = average - start
            if days >= RatingsHeadline.collectingDays, abs(moved) >= VersionRatingEffect.steadyMargin { change = moved }
        }
        return words.subtitle(country: facts.countryName, average: average, ratings: last.count, change: change, days: days)
    }

    private static func figure(facts: Facts, words: ReviewsBlockWords) -> String? {
        guard let last = facts.samples.max(by: { $0.date < $1.date }), let average = last.average, last.count > 0 else { return nil }
        return words.figure(average: average, ratings: last.count)
    }

    private static func pills(_ effects: [VersionRatingEffect], words: ReviewsBlockWords) -> [Pill] {
        let shown = effects.suffix(maximumPills)
        return shown.enumerated().map { offset, effect in
            let delta = effect.delta
            let direction: Direction = switch delta {
            case let value? where value >= VersionRatingEffect.steadyMargin: .up
            case let value? where value <= -VersionRatingEffect.steadyMargin: .down
            default: .flat
            }
            return Pill(
                id: effect.version, version: effect.version, delta: delta.map(words.delta), direction: direction,
                isLatest: offset == shown.count - 1, since: words.reviewsSince(effect.reviewCount),
                spoken: words.versionSpoken(version: effect.version, delta: delta, reviews: effect.reviewCount)
            )
        }
    }

    private static func quote(_ summary: ReviewSummary, words: ReviewsBlockWords) -> Quote {
        Quote(text: summary.text, date: summary.createdDate.map(words.day), spoken: words.summarySpoken(summary.text))
    }
}
