import Foundation
import Synchronization
import Testing
@testable import XcodeCloudCompanion

private let now = Date(timeIntervalSince1970: 1_795_000_000)
private let day: TimeInterval = 86_400
private let locale = Locale(identifier: "en_US")
private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func review(
    _ id: String, _ rating: Int? = 4, title: String? = nil, body: String? = "Nice app, works well.", daysAgo: Double = 3, territory: String? = "FRA"
) -> CustomerReview {
    CustomerReview(id: id, rating: rating, title: title, body: body, nickname: "someone", createdDate: now.addingTimeInterval(-daysAgo * day), territory: territory)
}

private func reviews(_ count: Int, prefix: String = "r") -> [CustomerReview] {
    (0..<count).map { review("\(prefix)\($0)", daysAgo: Double($0)) }
}

private struct StubGenerator: ReviewTopicsGenerating {
    var answer: @Sendable (ReviewTopicsInput) throws -> [ReviewTopicsValidator.Topic]

    func generate(for input: ReviewTopicsInput, language: FailureInsightLanguage) async throws -> [ReviewTopicsValidator.Topic] {
        try answer(input)
    }
}

struct ReviewTopicsInputTests {
    @Test func onlyReviewsWithWordsAreSentNewestFirstAndNumbered() throws {
        let list = [review("old", daysAgo: 10), review("blank", body: "  ", daysAgo: 1), review("new", title: "Great", daysAgo: 2)] + reviews(5, prefix: "x").map { review($0.id, daysAgo: 20) }
        let input = try #require(ReviewTopicsInput(reviews: list))
        #expect(input.reviewIDs.first == "new")
        #expect(!input.reviewIDs.contains("blank"))
        #expect(input.text.hasPrefix("[0] 4/5 | Great | Nice app"))
        #expect(input.text.contains("[1] "))
    }

    @Test func fewerThanSixReviewsWithWordsAskNothing() {
        #expect(ReviewTopicsInput(reviews: reviews(5)) == nil)
        #expect(ReviewTopicsInput(reviews: reviews(6)) != nil)
    }

    @Test func theTextFitsItsBudgetAndKeepsTheNewestReviews() throws {
        let long = String(repeating: "word ", count: 200)
        let list = (0..<80).map { review("r\($0)", body: long, daysAgo: Double($0)) }
        let input = try #require(ReviewTopicsInput(reviews: list))
        #expect(input.text.count <= ReviewTopicsInput.characterBudget)
        #expect(input.shownCount <= ReviewTopicsInput.maximumReviews)
        #expect(input.reviewIDs.first == "r0")
        #expect(input.reviewIDs == Array(list.prefix(input.shownCount)).map(\.id))
    }
}

struct ReviewTopicsValidatorTests {
    private let input = ReviewTopicsInput(reviews: reviews(20))!

    private func topic(_ name: String, _ indexes: [Int]) -> ReviewTopicsValidator.Topic {
        ReviewTopicsValidator.Topic(name: name, reviewIndexes: indexes)
    }

    @Test func validTopicsAreKeptBiggestFirst() throws {
        let result = try #require(ReviewTopicsValidator.validTopics([topic("Widgets", [0, 1, 2]), topic("Sync", [3, 4, 5, 6])], input: input))
        #expect(result.map(\.name) == ["Sync", "Widgets"])
    }

    @Test func aNameThatIsEmptyTooLongOrOnSeveralLinesDropsItsTopic() {
        let long = String(repeating: "a", count: 41)
        let result = ReviewTopicsValidator.validTopics(
            [topic("", [0, 1, 2]), topic(long, [3, 4, 5]), topic("Two\nlines", [6, 7, 8]), topic("A", [9, 10, 11]), topic("B", [12, 13, 14])], input: input
        )
        #expect(result?.map(\.name) == ["A", "B"])
    }

    @Test func indexesOutOfRangeOrTakenAreDroppedAndTopicsUnderThreeReviewsToo() {
        let result = ReviewTopicsValidator.validTopics(
            [topic("A", [0, 1, 2, 99, -1]), topic("B", [2, 3, 4]), topic("C", [5, 6, 7, 5])], input: input
        )
        #expect(result?.map(\.name) == ["A", "C"], "B keeps two reviews once index 2 is taken")
        #expect(result?.first { $0.name == "A" }?.reviewIndexes == [0, 1, 2])
        #expect(result?.first { $0.name == "C" }?.reviewIndexes == [5, 6, 7])
    }

    @Test func fewerThanTwoTopicsIsNone() {
        #expect(ReviewTopicsValidator.validTopics([topic("A", [0, 1, 2])], input: input) == nil)
        #expect(ReviewTopicsValidator.validTopics([], input: input) == nil)
    }

    @Test func aTopicNamedLikeAnEarlierOneAndMoreThanSixTopicsAreCut() throws {
        let many = (0..<8).map { topic("T\($0)", [$0 * 3, $0 * 3 + 1, $0 * 3 + 2]) }
        let capped = try #require(ReviewTopicsValidator.validTopics(many, input: ReviewTopicsInput(reviews: reviews(60))!))
        #expect(capped.count == 6)
        let duplicate = ReviewTopicsValidator.validTopics([topic("Sync", [0, 1, 2]), topic("sync", [3, 4, 5]), topic("Other", [6, 7, 8])], input: input)
        #expect(duplicate?.map(\.name) == ["Sync", "Other"])
    }
}

struct ReviewTopicsServiceTests {
    @Test func theModelAnswerBecomesTopicsNamingTheirReviews() async throws {
        let service = ReviewTopicsService(generator: StubGenerator { _ in
            [.init(name: "A", reviewIndexes: [0, 1, 2]), .init(name: "B", reviewIndexes: [3, 4, 5])]
        })
        let outcome = try #require(await service.topics(for: reviews(10), language: .english))
        #expect(outcome.topics?.map(\.name) == ["A", "B"])
        #expect(outcome.topics?.first?.reviewIDs == ["r0", "r1", "r2"])
        #expect(outcome.shownReviewIDs.count == 10)
    }

    @Test func anAnswerWithoutTwoValidTopicsIsKeptAsNone() async throws {
        let service = ReviewTopicsService(generator: StubGenerator { _ in [.init(name: "A", reviewIndexes: [0])] })
        let outcome = try #require(await service.topics(for: reviews(10), language: .english))
        #expect(outcome.topics == nil)
    }

    @Test func aModelThatCannotAnswerLeavesNothingToKeep() async {
        let service = ReviewTopicsService(generator: UnavailableReviewTopicsGenerator())
        #expect(await service.topics(for: reviews(10), language: .english) == nil)
        #expect(await service.topics(for: reviews(2), language: .english) == nil)
    }
}

@MainActor
struct ReviewTopicsStoreTests {
    private func store(_ directory: URL, open: Bool = true, calls: CallCounter = CallCounter(), clock: Clock = Clock(), answer: [ReviewTopicsValidator.Topic]? = nil) -> ReviewTopicsStore {
        let topics = answer ?? [.init(name: "A", reviewIndexes: [0, 1, 2]), .init(name: "B", reviewIndexes: [3, 4, 5])]
        let store = ReviewTopicsStore(
            cache: ReviewTopicsCache(directory: directory), service: ReviewTopicsService(generator: StubGenerator { _ in
                calls.increment()
                return topics
            }),
            language: { .english }, now: { clock.date }
        )
        store.isOpen = { open }
        return store
    }

    final class CallCounter: Sendable {
        private let value = Mutex(0)
        var count: Int { value.withLock { $0 } }
        func increment() { value.withLock { $0 += 1 } }
    }

    final class Clock: Sendable {
        private let value = Mutex(now)
        var date: Date {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    private func record(_ list: [CustomerReview]) -> [String: AppRatingsRecord] {
        var record = AppRatingsRecord(appID: "42")
        record.reviews = list
        return ["42": record]
    }

    private func temporary() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "topics-\(UUID().uuidString)")
    }

    @Test func newReviewsAreGroupedOnceAndKeptOnDisk() async throws {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let calls = CallCounter()
        let store = store(directory, calls: calls)
        await store.sync(record(reviews(10)))
        #expect(calls.count == 1)
        #expect(store.record(forAppID: "42")?.topics?.count == 2)
        await store.sync(record(reviews(10)))
        #expect(calls.count == 1, "nothing new: nothing asked")

        let reopened = self.store(directory)
        await reopened.loadCached(appID: "42")
        #expect(reopened.record(forAppID: "42")?.topics?.map(\.name) == ["A", "B"])
    }

    @Test func aNewReviewIsNotGroupedBeforeADayHasPassed() async {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let calls = CallCounter()
        let clock = Clock()
        let store = store(directory, calls: calls, clock: clock)
        await store.sync(record(reviews(10)))
        let more = reviews(10) + [review("fresh", daysAgo: 0)]
        clock.date = now.addingTimeInterval(3600)
        await store.sync(record(more))
        #expect(calls.count == 1)
        clock.date = now.addingTimeInterval(day + 60)
        await store.sync(record(more))
        #expect(calls.count == 2)
    }

    @Test func nothingIsAskedOrShownWhileTheFeatureIsClosed() async {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let calls = CallCounter()
        let store = store(directory, open: false, calls: calls)
        await store.sync(record(reviews(10)))
        #expect(calls.count == 0)
        #expect(store.record(forAppID: "42") == nil)
    }

    @Test func aFirstGenerationIsSeenWhileItRunsAndOpeningAPageAsksNothing() async {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let calls = CallCounter()
        let store = store(directory, calls: calls)
        await store.loadCached(appID: "42")
        #expect(calls.count == 0)
        #expect(!store.isGenerating("42"))
    }

    @Test func resetForgetsMemoryAndDisk() async {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = store(directory)
        await store.sync(record(reviews(10)))
        await store.reset()
        #expect(store.record(forAppID: "42") == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

struct ReviewTerritoryTests {
    @Test func threeLetterCodesBecomeTwoLetterOnes() {
        #expect(ReviewTerritory.alpha2("FRA") == "fr")
        #expect(ReviewTerritory.alpha2("USA") == "us")
        #expect(ReviewTerritory.alpha2("fr") == "fr")
        #expect(ReviewTerritory.alpha2("??") == nil)
        #expect(ReviewTerritory.alpha2(nil) == nil)
        #expect(ReviewTerritory.matches("FRA", country: "fr"))
        #expect(!ReviewTerritory.matches("USA", country: "fr"))
        #expect(ReviewTerritory.matches(nil, country: "fr"))
    }
}

struct ReviewsBlockModelTests {
    private func model(_ mode: ReviewsBlockDemo.Mode, adjust: (inout ReviewsBlockModel.Facts) -> Void = { _ in }) -> ReviewsBlockModel {
        var facts = ReviewsBlockDemo.facts(mode, now: now, calendar: calendar, locale: locale)
        adjust(&facts)
        return ReviewsBlockModel.make(facts)
    }

    private func topics(_ model: ReviewsBlockModel) -> [ReviewsBlockModel.Topic] {
        if case .topics(let list, _, _) = model.content { return list }
        return []
    }

    @Test func theTopicsCountStarsAndAverages() {
        let list = topics(model(.topics))
        #expect(list.map(\.name) == ["Reminders and notifications", "iPad", "iCloud sync", "Widgets"])
        #expect(list.map(\.count) == [24, 11, 7, 5])
        #expect(list[1].distribution == [6, 4, 1, 0, 0])
        let sync = list[2]
        #expect(sync.distribution == [1, 1, 3, 1, 1])
        #expect(abs((sync.average ?? 0) - 3.0) < 0.001)
    }

    @Test func aTopicWithNoReviewOlderThanTheLatestVersionIsNewAndOneWithNoneNewerIsGone() {
        let list = topics(model(.topics))
        #expect(list[2].trend == .newSince("1.4"))
        #expect(list[1].trend == .noneSince("1.4"))
        #expect(list[0].trend == nil)
        #expect(list[3].trend == nil)
        #expect(list[2].isWorrying, "new and rated 3.0")
        #expect(!list[1].isWorrying)
    }

    @Test func noEarlierReviewMeansNothingToCompareWith() {
        let latest = VersionRatingEffect(version: "1.4", releasedAt: now.addingTimeInterval(-10 * day), source: .seenLive, before: 4, after: 4.1, untilVersion: nil, reviewCount: 3)
        let after = [review("a", daysAgo: 2), review("b", daysAgo: 3)]
        #expect(ReviewsBlockModel.trend(of: after, latest: latest, hasEarlier: false, hasSince: true) == nil)
        #expect(ReviewsBlockModel.trend(of: after, latest: latest, hasEarlier: true, hasSince: true) == .newSince("1.4"))
        let before = [review("c", daysAgo: 20)]
        #expect(ReviewsBlockModel.trend(of: before, latest: latest, hasEarlier: true, hasSince: false) == nil, "nobody has written since: not gone, just quiet")
        #expect(ReviewsBlockModel.trend(of: before, latest: latest, hasEarlier: true, hasSince: true) == .noneSince("1.4"))
        let undated = [CustomerReview(id: "u", rating: 3, title: nil, body: "x", nickname: nil, createdDate: nil, territory: nil)]
        #expect(ReviewsBlockModel.trend(of: undated, latest: latest, hasEarlier: true, hasSince: true) == nil)
    }

    @Test func theExtractIsTheFirstSentenceOfARealReviewKeptShort() {
        #expect(ReviewsBlockModel.extract(of: review("a", body: "Works well. I would add widgets.")) == "Works well.")
        #expect(ReviewsBlockModel.extract(of: review("b", title: "Great app", body: nil)) == "Great app")
        #expect(ReviewsBlockModel.extract(of: review("c", title: nil, body: " ")) == nil)
        let long = "This is a very long sentence that goes on and on without any full stop for much longer than a line can hold"
        let cut = ReviewsBlockModel.extract(of: review("d", body: long)) ?? ""
        #expect(cut.hasSuffix("…"))
        #expect(cut.count <= ReviewsBlockModel.extractLimit + 1)
        #expect(long.hasPrefix(String(cut.dropLast())))
    }

    @Test func theHeadlineAddsTheTopicThatExplainsTheMove() {
        let withTopics = model(.topics)
        #expect(withTopics.titleText.contains("Complaints about “iPad” have stopped."))
        #expect(withTopics.tone == .good)
        #expect(withTopics.title.contains { $0.isEmphasized && $0.text.contains("iPad") })
        let without = model(.noAI)
        #expect(!without.titleText.contains("Complaints"))
    }

    @Test func aFallingRatingNamesTheNewComplaint() {
        let result = model(.topics) { facts in
            facts.headline = RatingsHeadline(kind: .fell(afterVersion: "1.4"), parts: [.init(text: "The rating dropped after version 1.4.", isEmphasized: false)], secondParts: [])
        }
        #expect(result.titleText.hasSuffix("Complaints about “iCloud sync” are new."))
        #expect(result.tone == .warning)
    }

    @Test func noSecondHalfBeforeTheRatingHasAStory() {
        let result = model(.topics) { facts in
            facts.headline = RatingsHeadline(kind: .collecting(since: now), parts: [.init(text: "Cumulus has tracked the rating since today.", isEmphasized: false)], secondParts: [])
        }
        #expect(!result.titleText.contains("Complaints"))
    }

    @Test func theSubtitleSaysTheRatingTheCountAndTheMove() {
        let result = model(.topics)
        #expect(result.subtitle == "France: 4.7 from 312 ratings · +0.12 over 3 weeks.")
        #expect(result.figure == "4.7 · 312 ratings")
    }

    @Test func oneUnderlinedPillPerVersionFollowed() {
        let pills = model(.topics).pills
        #expect(pills.map(\.version) == ["1.3.1", "1.3.2", "1.4"])
        #expect(pills.map(\.delta) == ["\u{2212}0.08", "\u{B1}0.02", "+0.12"])
        #expect(pills.map(\.direction) == [.down, .flat, .up])
        #expect(pills.map(\.isLatest) == [false, false, true])
        #expect(pills.last?.since == "27 reviews since")
        #expect(model(.oneVersion).pills.count == 1)
    }

    @Test func aVersionWithNoSecondSampleHasNoNumber() {
        let result = model(.topics) { facts in
            facts.effects = [VersionRatingEffect(version: "1.5", releasedAt: now, source: .seenLive, before: 4.5, after: nil, untilVersion: nil, reviewCount: 0)]
        }
        #expect(result.pills.first?.delta == nil)
        #expect(result.pills.first?.direction == .flat)
    }

    @Test func theWatchIsTheNewTopicRatedThreeOrLess() {
        let watch = model(.topics).watch
        #expect(watch?.topic == "iCloud sync")
        #expect(watch?.reviewCount == 7)
        #expect(watch?.isWorthWatching == true)
        #expect(watch?.id == ReviewsBlockModel.scrollID(forTopic: "iCloud sync"))
        #expect(model(.noAI).watch == nil)
    }

    @Test func withoutTheModelTheFiveLatestReviewsAndAppleSummaryStay() {
        let result = model(.noAI)
        guard case .latest(let lines) = result.content else { Issue.record("expected the latest reviews"); return }
        #expect(lines.count == ReviewsBlockModel.latestCount)
        #expect(result.summary?.text == ReviewsBlockDemo.summary)
        #expect(result.pills.count == 3)
    }

    @Test func noWrittenReviewLeavesThePillsAlone() {
        let result = model(.empty)
        #expect(result.content == .empty("No written reviews yet (France)."))
        #expect(result.pills.count == 3)
        #expect(result.summary == nil)
    }

    @Test func reviewsOfAnotherCountryDoNotCountHere() {
        let result = model(.topics) { facts in facts.country = "us"; facts.countryName = "United States" }
        #expect(result.content == .empty("No written reviews yet (United States)."))
    }

    @Test func aGroupingOfFewerThanThreeReviewsInTheCountryIsNotShown() {
        let result = model(.topics) { facts in
            let keep = Set(["sync", "widgets"].flatMap { key in facts.reviews.filter { $0.id.hasPrefix(key + "-") }.prefix(2).map(\.id) } + facts.reviews.filter { $0.id.hasPrefix("ipad-") }.map(\.id))
            facts.reviews = facts.reviews.filter { keep.contains($0.id) }
        }
        guard case .latest(let lines) = result.content else { Issue.record("one topic alone is no grouping: the latest reviews"); return }
        #expect(lines.count == ReviewsBlockModel.latestCount)
    }

    @Test func theFirstReadingIsASkeletonAndNeverAnOverwrite() {
        let reading = model(.topics) { facts in facts.reviews = []; facts.record = nil; facts.isReadingReviews = true }
        guard case .topics(_, _, let loading) = reading.content else { Issue.record("expected placeholder topics"); return }
        #expect(loading)

        let generating = model(.topics) { facts in facts.record = nil; facts.isGenerating = true }
        guard case .topics(_, _, let first) = generating.content else { Issue.record("expected placeholder topics"); return }
        #expect(first)

        let refreshing = model(.topics) { facts in facts.isGenerating = true }
        guard case .topics(_, _, let refresh) = refreshing.content else { Issue.record("expected topics"); return }
        #expect(!refresh, "a record exists: the old topics stay while the new ones are made")
    }

    @Test func eachPillAndTopicReadsAsOneSentence() {
        let result = model(.topics)
        #expect(result.pills.last?.spoken == "Version 1.4, rating up 0.12, 27 reviews since")
        #expect(topics(result)[2].spoken == "iCloud sync, 7 reviews, average rating 3.0, new since 1.4")
    }
}

struct ReviewsSkeletonRulesTests {
    @Test func theBlockIsASkeletonOnlyWhileTheFirstReadingKnowsNothing() {
        #expect(SkeletonRules.reviewsBlock(hasReviews: false, isReading: true))
        #expect(!SkeletonRules.reviewsBlock(hasReviews: true, isReading: true))
        #expect(!SkeletonRules.reviewsBlock(hasReviews: false, isReading: false))
    }

    @Test func theTopicsAreASkeletonOnlyForAFirstGeneration() {
        #expect(SkeletonRules.reviewTopics(hasRecord: false, isGenerating: true))
        #expect(!SkeletonRules.reviewTopics(hasRecord: true, isGenerating: true))
        #expect(!SkeletonRules.reviewTopics(hasRecord: false, isGenerating: false))
    }
}
