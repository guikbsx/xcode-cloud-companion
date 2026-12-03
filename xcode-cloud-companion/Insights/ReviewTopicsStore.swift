import Foundation
import Observation

/// The topics of each app's reviews for one account. They are made when new reviews with words have arrived, at most once a day
/// per app, by the sync that read the reviews: opening a page asks the model for nothing, it only brings what is on disk.
@Observable
final class ReviewTopicsStore {
    static let interval: TimeInterval = 24 * 3600

    /// By Apple's app identifier, for the language the app runs in.
    private(set) var records: [String: ReviewTopicsRecord] = [:]
    private(set) var generating: Set<String> = []
    /// The apps whose record was looked for on disk: a skeleton never waits for one that is not there.
    private(set) var looked: Set<String> = []

    /// Whether the feature is open for this account right now: the model and the setting.
    @ObservationIgnored var isOpen: () -> Bool = { true }

    @ObservationIgnored private let cache: ReviewTopicsCache
    @ObservationIgnored private let service: ReviewTopicsService
    @ObservationIgnored private let language: () -> FailureInsightLanguage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var lastAttempts: [String: Date] = [:]
    @ObservationIgnored private var isSyncing = false

    init(
        cache: ReviewTopicsCache, service: ReviewTopicsService, language: @escaping () -> FailureInsightLanguage = { .current },
        now: @escaping () -> Date = { Date() }
    ) {
        self.cache = cache
        self.service = service
        self.language = language
        self.now = now
    }

    /// What is known now; asks for nothing, and nothing while the feature is closed.
    func record(forAppID appID: String) -> ReviewTopicsRecord? {
        isOpen() ? records[appID] : nil
    }

    func isGenerating(_ appID: String) -> Bool {
        generating.contains(appID)
    }

    /// Brings into memory what the last session made for this app. It reads the disk and nothing else.
    func loadCached(appID: String) async {
        guard isOpen(), records[appID] == nil, !looked.contains(appID) else { return }
        let found = await cache.load(appID: appID, language: language())
        looked.insert(appID)
        if let found, records[appID] == nil { records[appID] = found }
    }

    /// Called after the ratings were read: asks the model about each app that has new reviews with words and has not been asked
    /// today. One app at a time, the model working off the main actor.
    func sync(_ ratings: [String: AppRatingsRecord]) async {
        guard isOpen(), !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        for appID in ratings.keys.sorted() {
            guard let reviews = ratings[appID]?.reviews else { continue }
            await generate(appID: appID, reviews: reviews)
        }
    }

    func isDue(appID: String, reviews: [CustomerReview], at moment: Date) -> Bool {
        guard ReviewTopicsInput(reviews: reviews) != nil else { return false }
        if let last = lastAttempts[appID], moment.timeIntervalSince(last) < Self.interval { return false }
        guard let record = records[appID] else { return true }
        let known = Set(record.shownReviewIDs)
        let hasNew = reviews.contains { ReviewTopicsInput.hasWords($0) && !known.contains($0.id) }
        return hasNew && moment.timeIntervalSince(record.generatedAt) >= Self.interval
    }

    private func generate(appID: String, reviews: [CustomerReview]) async {
        let language = language()
        await loadCached(appID: appID)
        let moment = now()
        guard isDue(appID: appID, reviews: reviews, at: moment), isOpen() else { return }
        lastAttempts[appID] = moment
        generating.insert(appID)
        defer { generating.remove(appID) }
        guard let outcome = await service.topics(for: reviews, language: language) else { return }
        let record = ReviewTopicsRecord(generatedAt: moment, shownReviewIDs: outcome.shownReviewIDs, topics: outcome.topics)
        records[appID] = record
        await cache.save(record, appID: appID, language: language)
    }

    /// Forgets what is in memory and on disk, when the account loses its key.
    func reset() async {
        records = [:]
        looked = []
        lastAttempts = [:]
        await cache.deleteAll()
    }
}
