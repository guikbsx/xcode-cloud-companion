import Foundation
import Synchronization
import Testing
@testable import XcodeCloudCompanion

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
}()

private func date(_ string: String) -> Date {
    (try? Date.ISO8601FormatStyle().parse(string)) ?? .distantPast
}

/// 19 November 2026, 12:00 UTC.
private let now = date("2026-11-19T12:00:00Z")

private func sample(_ day: String, _ average: Double?, count: Int = 10, version: String? = nil, released: String? = nil) -> RatingSample {
    RatingSample(
        date: date("\(day)T10:00:00Z"), average: average, count: count, version: version, versionAverage: nil, versionCount: nil,
        versionReleaseDate: released.map { date("\($0)T00:00:00Z") }
    )
}

private func review(_ id: String, _ day: String) -> CustomerReview {
    CustomerReview(id: id, rating: 5, title: nil, body: nil, nickname: nil, createdDate: date("\(day)T08:00:00Z"), territory: nil)
}

// MARK: - The lookup

struct ITunesLookupDecodingTests {
    @Test func aRatedIOSAppGivesItsAverageAndItsCurrentVersion() throws {
        let reading = try #require(ITunesLookup.decode(Fixture.data("itunesLookup-rated-ios"), appID: "1000000001", at: now))

        guard case .app(let kind, let sample) = reading else { Issue.record("an app was expected"); return }
        #expect(kind == "software" && sample.average == 5 && sample.count == 2)
        #expect(sample.version == "1.6.0" && sample.versionAverage == 5 && sample.versionCount == 2)
        #expect(sample.versionReleaseDate == date("2026-10-27T20:22:10Z") && sample.date == now)
    }

    @Test func anUnratedMacAppHasNoAverageNotAZero() throws {
        let reading = try #require(ITunesLookup.decode(Fixture.data("itunesLookup-unrated-mac"), appID: "1000000002", at: now))

        guard case .app(let kind, let sample) = reading else { Issue.record("an app was expected"); return }
        #expect(kind == "mac-software" && sample.count == 0)
        #expect(sample.average == nil && sample.versionAverage == nil, "a count of zero is no rating, never an average of 0")
    }

    @Test func anAppTheCountryDoesNotHaveIsNotInTheStore() throws {
        #expect(ITunesLookup.decode(try Fixture.data("itunesLookup-not-in-store"), appID: "1", at: now) == .notInStore)
    }

    @Test func anAnswerThatDoesNotReadIsNeitherAnAppNorAnAbsence() {
        #expect(ITunesLookup.decode(Data("<html>".utf8), appID: "1", at: now) == nil)
        #expect(ITunesLookup.decode(Data(#"{"resultCount": 1, "results": []}"#.utf8), appID: "1", at: now) == nil)
    }
}

struct ITunesLookupAddressTests {
    @Test func theRequestCarriesTheAppAndTheCountryAndNothingElse() throws {
        let request = try #require(URLSessionITunesLookupFetcher.request(appID: "1000000001", country: "FR"))

        #expect(request.url?.absoluteString == "https://itunes.apple.com/lookup?id=1000000001&country=fr")
        #expect(request.httpMethod == "GET" && request.httpShouldHandleCookies == false && (request.allHTTPHeaderFields ?? [:]).isEmpty)
    }

    @Test func anythingButDigitsAndTwoLettersPutsNothingInTheAddress() {
        #expect(URLSessionITunesLookupFetcher.address(appID: "10&x=1", country: "fr") == nil)
        #expect(URLSessionITunesLookupFetcher.address(appID: "", country: "fr") == nil)
        #expect(URLSessionITunesLookupFetcher.address(appID: "1", country: "fra") == nil)
        #expect(URLSessionITunesLookupFetcher.address(appID: "1", country: "f/") == nil)
    }
}

// MARK: - Samples

struct RatingSamplesTests {
    @Test func aDayKeepsItsFirstSampleAndTheNextDayGetsItsOwn() {
        var record = AppRatingsRecord(appID: "1")
        record.add(sample("2026-11-18", 4.0), country: "fr", calendar: utc)
        record.add(sample("2026-11-18", 1.0), country: "fr", calendar: utc)
        record.add(sample("2026-11-19", 4.5), country: "fr", calendar: utc)

        #expect(record.samples["fr"]?.map(\.average) == [4.0, 4.5])
    }

    @Test func eachCountryHasItsOwnSamples() {
        var record = AppRatingsRecord(appID: "1")
        record.add(sample("2026-11-18", 4.0), country: "fr", calendar: utc)
        record.add(sample("2026-11-18", 3.0), country: "us", calendar: utc)

        #expect(record.samples["fr"]?.count == 1 && record.samples["us"]?.first?.average == 3.0)
    }

    @Test func theDayIsTheMacsNotUTC() {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = TimeZone(identifier: "Europe/Paris") ?? .gmt
        var record = AppRatingsRecord(appID: "1")
        record.add(sample("2026-11-18", 4.0).with(date: date("2026-11-18T22:30:00Z")), country: "fr", calendar: paris)
        record.add(sample("2026-11-18", 4.1).with(date: date("2026-11-18T23:30:00Z")), country: "fr", calendar: paris)

        #expect(record.samples["fr"]?.count == 2, "22:30 UTC is the 18th in Paris, 23:30 UTC is already the 19th")
    }

    @Test func nothingOlderThanFourHundredDaysIsKept() {
        var record = AppRatingsRecord(appID: "1")
        record.add(sample("2025-10-01", 3.0), country: "fr", calendar: utc)
        record.add(sample("2025-10-20", 3.5), country: "fr", calendar: utc)
        record.add(sample("2026-11-19", 4.0), country: "fr", calendar: utc)

        #expect(record.samples["fr"]?.map(\.average) == [3.5, 4.0], "2025-10-01 is 414 days before, 2025-10-20 is 395")
    }

    @Test func reviewsKeepTheTwoHundredNewestAndNeverAKnownOneTwice() {
        var record = AppRatingsRecord(appID: "1")
        record.merge(reviews: (0..<150).map { review("a\($0)", "2026-01-01").with(offset: TimeInterval($0)) })
        record.merge(reviews: (0..<100).map { review("b\($0)", "2026-02-01").with(offset: TimeInterval($0)) })
        record.merge(reviews: [review("b5", "2026-03-01")])

        #expect(record.reviews.count == AppRatingsRecord.reviewLimit)
        #expect(record.reviews.filter { $0.id == "b5" }.count == 1 && record.reviews.first?.id == "b99")
        #expect(record.reviews.last?.id == "a50", "the oldest 50 went")
    }
}

private extension RatingSample {
    func with(date: Date) -> RatingSample {
        var copy = self
        copy.date = date
        return copy
    }
}

private extension CustomerReview {
    func with(offset: TimeInterval) -> CustomerReview {
        var copy = self
        copy.createdDate = createdDate?.addingTimeInterval(offset)
        return copy
    }
}

// MARK: - Reviews and summaries

struct CustomerReviewDecodingTests {
    @Test func reviewsReadAsTheDocumentationDescribesThem() throws {
        let document = try JSONDecoder.appStoreConnect.decode(CustomerReviewsDocument.self, from: Fixture.data("customerReviews-assumed"))
        let reviews = document.reviews

        #expect(reviews.map(\.id) == ["review-3", "review-2", "review-1"])
        #expect(reviews[0].rating == 5 && reviews[0].title == "Does the job" && reviews[0].nickname == "reviewer-a" && reviews[0].territory == "FRA")
        #expect(reviews[0].createdDate == date("2026-11-17T17:30:00Z"), "the offset Apple writes is honoured")
    }

    @Test func aFieldThatDoesNotReadLeavesTheReviewAndTheDocument() throws {
        let reviews = try JSONDecoder.appStoreConnect.decode(CustomerReviewsDocument.self, from: Fixture.data("customerReviews-assumed")).reviews

        let odd = reviews[2]
        #expect(odd.rating == nil && odd.title == nil && odd.body == nil && odd.createdDate == nil && odd.territory == "FRA")
    }

    @Test func noReviewIsAnEmptyList() throws {
        let document = try JSONDecoder.appStoreConnect.decode(CustomerReviewsDocument.self, from: Fixture.data("customerReviews-empty"))
        #expect(document.reviews.isEmpty)
    }

    @Test func theSummaryKept_isTheLatestOneThatHasWords() throws {
        let summary = try JSONDecoder.appStoreConnect.decode(ReviewSummarizationsDocument.self, from: Fixture.data("customerReviewSummarizations-assumed")).summary

        #expect(summary?.text == "Reviewers like how simple the app is, and some report crashes at launch.")
        #expect(summary?.locale == "en-US" && summary?.createdDate == date("2026-11-10T00:00:00Z"))
    }

    @Test func noSummaryIsNothing() throws {
        let document = try JSONDecoder.appStoreConnect.decode(ReviewSummarizationsDocument.self, from: Fixture.data("customerReviewSummarizations-empty"))
        #expect(document.summary == nil)
    }
}

// MARK: - Version effect

struct VersionRatingEffectTests {
    private func effects(
        _ releases: [VersionRatingEffect.Release], _ samples: [RatingSample], reviews: [CustomerReview] = []
    ) -> [VersionRatingEffect] {
        VersionRatingEffect.effects(releases: releases, samples: samples, reviews: reviews, calendar: utc)
    }

    @Test func theDayCumulusSawAVersionLiveIsItsRelease() throws {
        let result = effects(
            [.init(version: "1.4", liveSeenAt: date("2026-11-05T08:00:00Z")), .init(version: "1.5", liveSeenAt: date("2026-11-15T09:00:00Z"))],
            [sample("2026-11-05", 4.0), sample("2026-11-10", 4.2), sample("2026-11-15", 4.4), sample("2026-11-19", 4.1)],
            reviews: [review("a", "2026-11-06"), review("b", "2026-11-14"), review("c", "2026-11-16")]
        )

        let first = try #require(result.first)
        #expect(result.map(\.version) == ["1.4", "1.5"] && first.source == .seenLive)
        #expect(first.before == 4.0 && first.after == 4.4 && first.untilVersion == "1.5" && first.reviewCount == 2)
        let delta = try #require(first.delta)
        #expect(abs(delta - 0.4) < 1e-9)
        #expect(result[1].untilVersion == nil && result[1].reviewCount == 1)
        #expect(abs((result[1].delta ?? 0) - (4.1 - 4.4)) < 1e-9, "the latest one runs to today's sample")
    }

    @Test func withoutASeenLiveTheLookupDatesTheVersionItLists() {
        let result = effects(
            [.init(version: "1.6.0", liveSeenAt: nil)],
            [sample("2026-11-10", 4.0, version: "1.6.0", released: "2026-11-10"), sample("2026-11-19", 4.5, version: "1.6.0", released: "2026-11-10")]
        )

        #expect(result.first?.source == .lookup && result.first?.delta == 0.5)
    }

    @Test func withNeitherTheFirstSampleThatNamesTheVersionDatesIt() {
        let result = effects(
            [.init(version: "1.7", liveSeenAt: nil)], [sample("2026-11-12", 4.0, version: "1.6"), sample("2026-11-14", 3.8, version: "1.7"), sample("2026-11-19", 3.6, version: "1.7")]
        )

        #expect(result.first?.source == .firstSample && result.first?.releasedAt == date("2026-11-14T10:00:00Z"))
        #expect(abs((result.first?.delta ?? 0) + 0.2) < 1e-9)
    }

    @Test func noSampleOnTheDayOfTheReleaseMeansNoEffectAtAll() {
        let result = effects(
            [.init(version: "1.3", liveSeenAt: date("2026-11-01T08:00:00Z")), .init(version: "1.4", liveSeenAt: nil)],
            [sample("2026-11-10", 4.0, version: "1.4", released: "2026-11-02"), sample("2026-11-19", 4.2, version: "1.4")]
        )

        #expect(result.isEmpty, "1.3 and 1.4 came out before the first sample: not followed yet")
    }

    @Test func aVersionWithNoDateAtAllIsLeftOut() {
        #expect(effects([.init(version: "9.9", liveSeenAt: nil)], [sample("2026-11-10", 4.0, version: "1.0")]).isEmpty)
    }

    @Test func theOnlySampleOfADayHasNothingToCompareWith() {
        let result = effects([.init(version: "1.4", liveSeenAt: date("2026-11-19T08:00:00Z"))], [sample("2026-11-19", 4.0)])

        #expect(result.count == 1 && result.first?.before == 4.0 && result.first?.after == nil && result.first?.delta == nil)
    }
}

// MARK: - Headline

struct RatingsHeadlineTests {
    private let words = RatingsWords(locale: Locale(identifier: "en_US"), calendar: utc)

    private func make(_ samples: [RatingSample], effects: [VersionRatingEffect] = [], notInStore: Bool = false, second: String? = nil) -> RatingsHeadline {
        RatingsHeadline.make(
            .init(appName: "Elan", isNotInStore: notInStore, samples: samples, effects: effects, now: now, calendar: utc), secondHalf: second, words: words
        )
    }

    private func effect(_ version: String, before: Double?, after: Double?) -> VersionRatingEffect {
        VersionRatingEffect(version: version, releasedAt: now, source: .seenLive, before: before, after: after, untilVersion: nil, reviewCount: 0)
    }

    private let longRun = [sample("2026-11-01", 4.0), sample("2026-11-19", 4.0)]

    @Test func underAWeekOfSamplesSaysSinceWhenTheyBegan() {
        let headline = make([sample("2026-11-18", 4.0), sample("2026-11-19", 4.0)])

        #expect(headline.kind == .collecting(since: date("2026-11-18T10:00:00Z")))
        #expect(headline.text == "Cumulus has tracked the rating since Nov 18.")
        #expect(headline.parts.filter(\.isEmphasized).map(\.text) == ["since Nov 18"])
    }

    @Test func sevenDaysEndTheCollecting() {
        #expect(make([sample("2026-11-12", 4.0), sample("2026-11-19", 4.0)]).kind == .steady)
        #expect(make([sample("2026-11-13", 4.0), sample("2026-11-19", 4.0)]).kind == .collecting(since: date("2026-11-13T10:00:00Z")))
    }

    @Test func aRiseNamesTheVersionItFollowed() {
        let headline = make(longRun, effects: [effect("1.3", before: 4.0, after: 3.9), effect("1.4", before: 3.9, after: 4.3)])

        #expect(headline.kind == .rose(sinceVersion: "1.4") && headline.text == "The rating has gone up since version 1.4.")
    }

    @Test func aFallNamesTheVersionItFollowed() {
        let headline = make(longRun, effects: [effect("1.3.1", before: 4.5, after: 4.1)])

        #expect(headline.kind == .fell(afterVersion: "1.3.1") && headline.text == "The rating dropped after version 1.3.1.")
    }

    @Test func underThreeHundredthsIsSteady() {
        #expect(make(longRun, effects: [effect("1.4", before: 4.00, after: 4.029)]).kind == .steady)
        #expect(make(longRun, effects: [effect("1.4", before: 4.00, after: 3.971)]).kind == .steady)
        #expect(make(longRun, effects: [effect("1.4", before: 4.00, after: 4.03)]).kind == .rose(sinceVersion: "1.4"))
        #expect(make(longRun).text == "The rating is steady.")
    }

    @Test func aVersionWithNoMeasureIsSkippedForTheOneBefore() {
        let headline = make(longRun, effects: [effect("1.4", before: 4.0, after: 3.5), effect("1.5", before: 3.5, after: nil)])

        #expect(headline.kind == .fell(afterVersion: "1.4"))
    }

    @Test func withoutAnyVersionTheFirstSampleIsAgainstTheLast() {
        #expect(make([sample("2026-11-01", 3.5), sample("2026-11-19", 4.0)]).kind == .roseSince(date("2026-11-01T10:00:00Z")))
        #expect(make([sample("2026-11-01", 4.2), sample("2026-11-19", 4.0)]).text == "The rating has dropped since Nov 1.")
    }

    @Test func anUnratedAppAndAMissingAppSayTheirOwnThing() {
        #expect(make([sample("2026-11-19", nil, count: 0)]).text == "No one has rated Elan yet.")
        #expect(make([], notInStore: true).text == "Elan is not on the App Store of this country.")
        #expect(make([sample("2026-11-01", 4.0)], notInStore: true).kind == .notInStore)
    }

    @Test func theSecondHalfComesAfterTheFirstAndAMarkerInANameIsDropped() {
        let headline = make(longRun, second: "Two reviews **mention** a crash.")

        #expect(headline.secondParts.filter(\.isEmphasized).map(\.text) == ["mention"])
        #expect(headline.text == "The rating is steady. Two reviews mention a crash.")
        #expect(RatingsHeadline.make(.init(appName: "A**b", isNotInStore: true, samples: [], now: now, calendar: utc), words: words).text == "Ab is not on the App Store of this country.")
    }

    @Test func theSourceLineSaysTheSamplesAreCumulussOwn() {
        #expect(RatingsHeadline.sourceLine(samples: longRun, now: now, words: words) == "Read every day by Cumulus since Nov 1.")
        #expect(RatingsHeadline.sourceLine(samples: [sample("2025-12-30", 4.0)], now: now, words: words) == "Read every day by Cumulus since Dec 30, 2025.")
        #expect(RatingsHeadline.sourceLine(samples: [], now: now, words: words) == nil)
    }
}

struct RatingsCountryTests {
    @Test func theRegionOfTheMacIsTheDefaultAndIsLowerCase() {
        #expect(RatingsCountry.defaultCode(locale: Locale(identifier: "fr_FR")) == "fr")
        #expect(RatingsCountry.defaultCode(locale: Locale(identifier: "en")) == RatingsCountry.fallback)
    }

    @Test func theChoicesAreNamedInTheLanguageOfTheLocaleAndSorted() {
        let choices = RatingsCountry.choices(locale: Locale(identifier: "fr_FR"))

        #expect(choices.first { $0.code == "fr" }?.name == "France" && choices.first { $0.code == "de" }?.name == "Allemagne")
        #expect(choices.allSatisfy { $0.code.count == 2 && $0.code == $0.code.lowercased() } && choices.count > 200)
        #expect(choices.map(\.name) == choices.map(\.name).sorted { $0.localizedCompare($1) == .orderedAscending })
    }
}

// MARK: - The store

private final class LookupDouble: ITunesLookupFetching, Sendable {
    private let state = Mutex<(bodies: [String: Data], fails: Bool, calls: [String])>(([:], false, []))

    func set(_ fixture: String, for country: String) throws {
        let data = try Fixture.data(fixture)
        state.withLock { $0.bodies[country] = data }
    }

    func failing(_ fails: Bool) {
        state.withLock { $0.fails = fails }
    }

    var calls: [String] { state.withLock { $0.calls } }

    func lookup(appID: String, country: String) async throws -> Data {
        let result = state.withLock { state -> Data? in
            state.calls.append("\(appID)/\(country)")
            return state.fails ? nil : state.bodies[country]
        }
        guard let result else { throw ITunesLookupError.badResponse }
        return result
    }
}

private final class APIScript: Sendable {
    private let status = Mutex(200)
    private let reviews = Mutex("customerReviews-assumed")

    func set(status: Int) { self.status.withLock { $0 = status } }

    func reply(to request: URLRequest) -> MockTransport.Reply {
        let code = status.withLock { $0 }
        let path = request.url?.path() ?? ""
        if code != 200 { return MockTransport.Reply(status: code, body: (try? Fixture.data("errorResponse")) ?? Data()) }
        let name = path.hasSuffix("/customerReviews") ? "customerReviews-assumed" : "customerReviewSummarizations-assumed"
        return MockTransport.Reply(body: (try? Fixture.data(name)) ?? Data())
    }
}

@MainActor
struct AppRatingsStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "ratings-\(UUID().uuidString)")
    private let clock = TestClock(now)
    private let defaults = UserDefaults(suiteName: "ratings-\(UUID().uuidString)") ?? .standard

    private var snapshot: BuildSnapshot {
        BuildSnapshot(
            products: [
                CIProduct(id: "p1", name: "Elan", productType: "APP", appID: "1000000001", appName: nil, bundleID: nil),
                CIProduct(id: "p2", name: "Duplicate", productType: "APP", appID: "1000000001", appName: nil, bundleID: nil),
                CIProduct(id: "p3", name: "No app", productType: "APP", appID: nil, appName: nil, bundleID: nil),
            ],
            workflows: [], lastSuccessfulSync: now
        )
    }

    private func store(
        lookup: (any ITunesLookupFetching)? = nil, transport: MockTransport? = nil, budget: RateLimit? = nil,
        appStoreReading: @escaping (String) -> AppStoreAppReading? = { _ in nil }, locale: String = "fr_FR"
    ) -> AppRatingsStore {
        let client = transport.map { AppStoreConnectClient(credentials: .sample(), transport: $0) }
        return AppRatingsStore(
            cache: RatingsCache(fileURL: directory.appending(path: "Ratings.json")), fetcher: lookup, client: { client }, budget: { budget },
            appStoreReading: appStoreReading, defaults: defaults, locale: Locale(identifier: locale), calendar: utc, now: { [clock] in clock.now }
        )
    }

    @Test func oneLookupADayInTheCountryOfTheMacKeepsOneSample() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        let store = store(lookup: lookup)

        await store.sync(snapshot: snapshot)
        await store.sync(snapshot: snapshot)
        #expect(lookup.calls == ["1000000001/fr"], "one app, asked once, in the region of the Mac")
        #expect(store.samples(forAppID: "1000000001").map(\.average) == [5] && store.availability(forAppID: "1000000001") == .available)

        clock.advance(by: 24 * 3600)
        await store.sync(snapshot: snapshot)
        #expect(lookup.calls.count == 2 && store.samples(forAppID: "1000000001").count == 2)
        #expect(store.record(forAppID: "1000000001")?.kind == "software")
    }

    @Test func aSampleSurvivesARestartAndIsNotAskedAgainThatDay() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        await store(lookup: lookup).sync(snapshot: snapshot)

        let again = store(lookup: lookup)
        await again.sync(snapshot: snapshot)
        #expect(lookup.calls.count == 1 && again.samples(forAppID: "1000000001").count == 1)
    }

    @Test func aCountryWithoutTheAppRecordsNothingAndSaysSo() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-not-in-store", for: "fr")
        let store = store(lookup: lookup)

        await store.sync(snapshot: snapshot)
        await store.sync(snapshot: snapshot)
        #expect(store.availability(forAppID: "1000000001") == .notInStore && store.samples(forAppID: "1000000001").isEmpty)
        #expect(store.record(forAppID: "1000000001") == nil && lookup.calls.count == 1, "nothing is written, and the day is not asked twice")
        #expect(store.headline(forAppID: "1000000001", appName: "Elan").kind == .notInStore)
    }

    @Test func anUnratedAppKeepsASampleWithoutAnAverage() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-unrated-mac", for: "fr")
        let store = store(lookup: lookup)

        await store.sync(snapshot: snapshot)
        let kept = try #require(store.samples(forAppID: "1000000001").first)
        #expect(kept.average == nil && kept.count == 0 && store.record(forAppID: "1000000001")?.kind == "mac-software")
        #expect(store.headline(forAppID: "1000000001", appName: "Elan").kind == .notRated)
    }

    @Test func theCountryIsChosenPerAppAndKeepsItsOwnSamples() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        try lookup.set("itunesLookup-unrated-mac", for: "us")
        let store = store(lookup: lookup)
        await store.sync(snapshot: snapshot)

        #expect(store.country(forAppID: "1000000001") == "fr" && !store.isCountryChosen(forAppID: "1000000001"))
        store.setCountry("US", forAppID: "1000000001")
        #expect(store.country(forAppID: "1000000001") == "us" && store.countryName(forAppID: "1000000001").contains("États-Unis"))
        #expect(store.samples(forAppID: "1000000001").isEmpty, "the samples of France are not those of the United States")
        await store.refresh(appID: "1000000001")
        #expect(lookup.calls == ["1000000001/fr", "1000000001/us"] && store.samples(forAppID: "1000000001").first?.count == 0)

        store.setCountry("fr", forAppID: "1000000001")
        #expect(!store.isCountryChosen(forAppID: "1000000001") && store.samples(forAppID: "1000000001").first?.average == 5)
        #expect(store.setCountryIgnoresBadCodes())
    }

    @Test func theChoiceOfACountryIsRememberedAcrossStores() {
        store().setCountry("jp", forAppID: "1000000001")

        #expect(store().country(forAppID: "1000000001") == "jp" && store().country(forAppID: "2") == "fr")
    }

    @Test func aFailedLookupIsTriedAgainAfterAnHourNotBefore() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        lookup.failing(true)
        let store = store(lookup: lookup)

        await store.sync(snapshot: snapshot)
        clock.advance(by: 59 * 60)
        await store.sync(snapshot: snapshot)
        #expect(lookup.calls.count == 1 && store.samples(forAppID: "1000000001").isEmpty)

        lookup.failing(false)
        clock.advance(by: 61)
        await store.sync(snapshot: snapshot)
        #expect(lookup.calls.count == 2 && store.samples(forAppID: "1000000001").count == 1)
    }

    @Test func withoutAFetcherNothingIsReadOrKept() async {
        let store = store()

        await store.sync(snapshot: snapshot)
        #expect(store.records.isEmpty)
    }

    @Test func reviewsAndSummaryAreReadOnceADayAndKept() async throws {
        let script = APIScript()
        let transport = MockTransport { script.reply(to: $0) }
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        let store = store(lookup: lookup, transport: transport)

        await store.sync(snapshot: snapshot)
        let paths = await transport.requests.map { $0.url?.path() ?? "" }
        #expect(paths == ["/v1/apps/1000000001/customerReviews", "/v1/apps/1000000001/customerReviewSummarizations"])
        let sent = await transport.requests
        let first = try #require(sent.first)
        #expect(first.queryValue("sort") == "-createdDate" && first.queryValue("limit") == "50")
        #expect(first.queryValue("fields[customerReviews]") == "rating,title,body,reviewerNickname,createdDate,territory")
        var requests = await transport.requests
        #expect(requests.last?.queryValue("filter[platform]") == "IOS")
        #expect(store.reviews(forAppID: "1000000001").map(\.id) == ["review-3", "review-2", "review-1"])
        #expect(store.summary(forAppID: "1000000001")?.locale == "en-US")

        await store.sync(snapshot: snapshot)
        requests = await transport.requests
        #expect(requests.count == 2, "a day holds")
        clock.advance(by: 24 * 3600)
        await store.sync(snapshot: snapshot)
        requests = await transport.requests
        #expect(requests.count == 4 && store.reviews(forAppID: "1000000001").count == 3, "known reviews are not kept twice")
    }

    @Test func aMacAppAsksForTheMacSummary() async throws {
        let transport = MockTransport { APIScript().reply(to: $0) }
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-unrated-mac", for: "fr")
        let store = store(lookup: lookup, transport: transport)

        await store.sync(snapshot: snapshot)
        let requests = await transport.requests
        #expect(requests.last?.queryValue("filter[platform]") == "MAC_OS")
    }

    @Test func nothingIsAskedOfTheAPIWhenTheHourIsNearlySpentButTheRatingIsStillRead() async throws {
        let transport = MockTransport { APIScript().reply(to: $0) }
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        let store = store(lookup: lookup, transport: transport, budget: RateLimit(limit: 3600, remaining: SyncSchedule.criticalRemaining))

        await store.sync(snapshot: snapshot)
        let requests = await transport.requests
        #expect(requests.isEmpty && store.samples(forAppID: "1000000001").count == 1)
    }

    @Test func aForbiddenKeyIsNotAskedAgainButTheRatingKeepsComing() async throws {
        let script = APIScript()
        script.set(status: 403)
        let transport = MockTransport { script.reply(to: $0) }
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        let store = store(lookup: lookup, transport: transport)

        await store.sync(snapshot: snapshot)
        var requests = await transport.requests
        #expect(store.isForbidden && requests.count == 1)
        clock.advance(by: 48 * 3600)
        await store.sync(snapshot: snapshot)
        requests = await transport.requests
        #expect(requests.count == 1 && store.samples(forAppID: "1000000001").count == 2)
    }

    @Test func aFailedAPIReadWaitsAnHour() async throws {
        let script = APIScript()
        script.set(status: 500)
        let transport = MockTransport { script.reply(to: $0) }
        let store = store(lookup: LookupDouble(), transport: transport)

        await store.sync(snapshot: snapshot)
        clock.advance(by: 30 * 60)
        await store.sync(snapshot: snapshot)
        var requests = await transport.requests
        #expect(requests.count == 1)
        script.set(status: 200)
        clock.advance(by: 31 * 60)
        await store.sync(snapshot: snapshot)
        requests = await transport.requests
        #expect(requests.count == 3 && store.reviews(forAppID: "1000000001").count == 3)
    }

    @Test func theVersionsAppleStoreSawGoLiveDateTheEffects() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        let versions = [
            AppStoreVersion(
                id: "v2", versionString: "1.6.0", platform: "IOS", state: .readyForDistribution, releaseType: .manual, earliestReleaseDate: nil,
                createdDate: nil, buildNumber: nil, phasedRelease: nil
            ),
        ]
        let reading = AppStoreAppReading(
            appID: "1000000001", versions: versions, submissions: [], readAt: now, observations: ["v2": AppStoreObservation(liveSeenAt: now)]
        )
        let store = store(lookup: lookup, appStoreReading: { $0 == "1000000001" ? reading : nil })

        await store.sync(snapshot: snapshot)
        let effect = try #require(store.effects(forAppID: "1000000001").first)
        #expect(effect.version == "1.6.0" && effect.source == .seenLive && effect.delta == nil, "one sample: nothing to compare yet")
    }

    @Test func resettingForgetsEverythingButTheCountries() async throws {
        let lookup = LookupDouble()
        try lookup.set("itunesLookup-rated-ios", for: "fr")
        let store = store(lookup: lookup)
        store.setCountry("de", forAppID: "1000000001")
        try lookup.set("itunesLookup-rated-ios", for: "de")
        await store.sync(snapshot: snapshot)
        #expect(!store.records.isEmpty)

        await store.reset()
        #expect(store.records.isEmpty && store.country(forAppID: "1000000001") == "de")
        let cached = await RatingsCache(fileURL: directory.appending(path: "Ratings.json")).load()
        #expect(cached == nil)
    }

    @Test func theFileIsInTheAccountsFolderAndGoesWithIt() {
        let paths = AccountPaths(accountID: "acc", supportRoot: directory, cachesRoot: directory)

        #expect(paths.ratings.lastPathComponent == "Ratings.json" && paths.ratings.path().hasPrefix(paths.support.path()))
    }
}

private extension AppRatingsStore {
    func setCountryIgnoresBadCodes() -> Bool {
        let before = country(forAppID: "1000000001")
        setCountry("zzz", forAppID: "1000000001")
        setCountry("1", forAppID: "1000000001")
        return country(forAppID: "1000000001") == RatingsCountry.defaultCode(locale: Locale(identifier: "fr_FR")) && before == "fr"
    }
}
