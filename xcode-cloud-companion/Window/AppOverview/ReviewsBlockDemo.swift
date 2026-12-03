#if DEBUG
import Foundation

/// Reviews, samples and topics written by hand, for `XCC_REVIEWS=topics|noAI|empty|oneVersion` in a Debug build and for the renders:
/// the real account has no written review (XCO-211), so nothing else can show the block. Built from `now`, so each looks the same any day.
nonisolated enum ReviewsBlockDemo {
    enum Mode: String, CaseIterable, Sendable {
        /// Three versions followed, four topics, Apple's summary.
        case topics
        /// The same reviews, the model closed: pills, summary and the five latest reviews.
        case noAI
        /// A rating and its pills, no written review.
        case empty
        /// One version followed, no topic.
        case oneVersion
    }

    static var mode: Mode? {
        ProcessInfo.processInfo.environment["XCC_REVIEWS"].flatMap(Mode.init(rawValue:))
    }

    static let day: TimeInterval = 86_400

    private struct Spec {
        let topic: String
        let stars: [Int]
        let daysAgo: [Int]
        let texts: [String]
    }

    private static let specs: [Spec] = [
        Spec(
            topic: "reminders", stars: [1, 1, 3, 6, 13], daysAgo: [2, 4, 6, 9, 12, 15, 19, 23, 27, 31, 35, 38, 41, 44, 47, 50, 12, 20, 25, 8, 14, 29, 33, 46],
            texts: ["Finally reminders that do not get lost. Simple and quick.", "Does the job. Nothing to add.", "Notifications arrive on time, which is rare."]
        ),
        Spec(
            topic: "ipad", stars: [6, 4, 1, 0, 0], daysAgo: [22, 24, 26, 28, 30, 32, 34, 36, 38, 40, 42],
            texts: ["Crashes on launch on my iPad Air. Please fix this.", "Unusable on iPad since the last update.", "The layout is broken on the big screen."]
        ),
        Spec(
            topic: "sync", stars: [1, 1, 3, 1, 1], daysAgo: [1, 3, 5, 7, 10, 13, 16],
            texts: ["It works, but not always on the first try.", "What I create on the Mac takes minutes to show on the iPhone.", "iCloud sync is the feature I was waiting for."]
        ),
        Spec(
            topic: "widgets", stars: [0, 0, 2, 2, 1], daysAgo: [5, 18, 30, 40, 48],
            texts: ["A widget to see today's reminders, please.", "Would love a lock screen widget."]
        ),
    ]

    private static func topicName(_ key: String) -> String {
        switch key {
        case "reminders": "Reminders and notifications"
        case "ipad": "iPad"
        case "sync": "iCloud sync"
        default: "Widgets"
        }
    }

    static func reviews(now: Date) -> [CustomerReview] {
        let titles = ["Disappointed", "Not quite there", "Does the job", "Very handy", "Love it"]
        let nicknames = ["Camille_R", "tomlbt", "Maelle", "k.dupont", "sam_b", "lea.m", "jb_75", "noemie"]
        var made: [CustomerReview] = []
        for spec in specs {
            var ratings: [Int] = []
            for (index, count) in spec.stars.enumerated() { ratings += Array(repeating: index + 1, count: count) }
            for (offset, rating) in ratings.enumerated() {
                made.append(CustomerReview(
                    id: "\(spec.topic)-\(offset)", rating: rating, title: offset % 3 == 0 ? titles[rating - 1] : nil,
                    body: spec.texts[offset % spec.texts.count], nickname: nicknames[(offset + spec.topic.count) % nicknames.count],
                    createdDate: now.addingTimeInterval(-Double(spec.daysAgo[offset % spec.daysAgo.count]) * day), territory: "FRA"
                ))
            }
        }
        return made.sorted { ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast) }
    }

    static func record(for reviews: [CustomerReview], now: Date) -> ReviewTopicsRecord {
        let topics = specs.map { spec in
            ReviewTopicsRecord.Topic(name: topicName(spec.topic), reviewIDs: reviews.filter { $0.id.hasPrefix(spec.topic + "-") }.map(\.id))
        }
        return ReviewTopicsRecord(generatedAt: now, shownReviewIDs: reviews.map(\.id), topics: topics)
    }

    static func samples(now: Date, calendar: Calendar) -> [RatingSample] {
        (0...21).map { back in
            let progress = Double(back) / 21
            return RatingSample(
                date: now.addingTimeInterval(-Double(back) * day), average: 4.58 + 0.12 * (1 - progress), count: 290 + Int(22 * (1 - progress)),
                version: "1.4", versionAverage: nil, versionCount: nil, versionReleaseDate: nil
            )
        }
        .reversed()
    }

    static func effects(now: Date, mode: Mode) -> [VersionRatingEffect] {
        func effect(_ version: String, ago: Double, before: Double, after: Double?, until: String?, reviews: Int) -> VersionRatingEffect {
            VersionRatingEffect(
                version: version, releasedAt: now.addingTimeInterval(-ago * day), source: .seenLive, before: before, after: after,
                untilVersion: until, reviewCount: reviews
            )
        }
        let latest = effect("1.4", ago: 18, before: 4.58, after: 4.70, until: nil, reviews: 27)
        if mode == .oneVersion { return [latest] }
        return [
            effect("1.3.1", ago: 54, before: 4.66, after: 4.58, until: "1.3.2", reviews: 14),
            effect("1.3.2", ago: 36, before: 4.56, after: 4.58, until: "1.4", reviews: 21),
            latest,
        ]
    }

    static let summary = "People like the simple reminders and the speed of the app. Some would like widgets and more reliable syncing."

    static func facts(_ mode: Mode, now: Date, calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent) -> ReviewsBlockModel.Facts {
        let samples = samples(now: now, calendar: calendar)
        let effects = effects(now: now, mode: mode)
        let reviews = mode == .empty ? [] : reviews(now: now)
        let headline = RatingsHeadline.make(
            RatingsHeadline.Facts(appName: "Demo", samples: samples, effects: effects, now: now, calendar: calendar),
            words: RatingsWords(locale: locale, calendar: calendar)
        )
        return ReviewsBlockModel.Facts(
            headline: headline, samples: samples, effects: effects, reviews: reviews,
            summary: mode == .empty || mode == .oneVersion ? nil : ReviewSummary(text: summary, locale: nil, territory: nil, createdDate: now.addingTimeInterval(-6 * day)),
            country: "fr", countryName: RatingsCountry.name(of: "fr", locale: locale),
            record: mode == .topics ? record(for: reviews, now: now) : nil, isAIOpen: mode == .topics, isGenerating: false, isReadingReviews: false,
            sourceLine: RatingsHeadline.sourceLine(samples: samples, now: now, words: RatingsWords(locale: locale, calendar: calendar)),
            now: now, calendar: calendar, locale: locale
        )
    }
}
#endif
