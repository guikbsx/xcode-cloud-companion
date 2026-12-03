import Foundation
import Observation

/// The App Store versions, review submissions and phased releases of the account's apps: asked for after a sync that succeeded,
/// when the pace of `AppStoreReviewCadence` allows it, and kept in the account's folder with the times Cumulus saw a version
/// change. A key that Apple says cannot read them is not asked again until the app is restarted.
@Observable
final class AppStoreReviewStore {
    /// How many submissions in progress have their items named in one read.
    static let itemReadLimit = 3

    private(set) var readings: [String: AppStoreAppReading] = [:]
    /// The products being read right now.
    private(set) var reading: Set<String> = []
    /// Apple answered 403: the key cannot read the App Store versions.
    private(set) var isForbidden = false
    /// Called with each read, once it is kept: the previous reading of the app (the one on disk, for the first read of a session),
    /// the new one, and whether it is the first of this app since the app started.
    @ObservationIgnored var onRead: ((_ app: AppStoreApp, _ previous: AppStoreAppReading?, _ reading: AppStoreAppReading, _ isFirstReadInSession: Bool) -> Void)?

    #if DEBUG
    /// What a Debug build shows of the App Store instead of what it read (`XCC_APP_STORE`); a test sets its own, so that no test
    /// leaks into another.
    @ObservationIgnored var demoMode: AppBallDemo.Mode? = AppBallDemo.mode
    /// The reviews and topics shown instead of the real ones (`XCC_REVIEWS`, or `topics` whenever `XCC_APP_STORE` is set).
    @ObservationIgnored var reviewsDemoMode: ReviewsBlockDemo.Mode? = ReviewsBlockDemo.mode ?? (AppBallDemo.mode == nil ? nil : .topics)
    #endif

    private let cache: AppStoreCache
    private let client: () async -> AppStoreConnectClient?
    private let budget: () async -> RateLimit?
    private let now: () -> Date
    private var hasLoadedCache = false
    private var isSyncing = false
    private var failures: [String: Date] = [:]
    private var readThisSession: Set<String> = []

    init(
        cache: AppStoreCache, client: @escaping () async -> AppStoreConnectClient?, budget: @escaping () async -> RateLimit?,
        now: @escaping () -> Date = { Date() }
    ) {
        self.cache = cache
        self.client = client
        self.budget = budget
        self.now = now
    }

    func reading(for productID: String) -> AppStoreAppReading? {
        #if DEBUG
        if let demo = demoMode { return AppBallDemo.reading(demo, now: now()) }
        #endif
        return readings[productID]
    }

    func isReading(_ productID: String) -> Bool {
        reading.contains(productID)
    }

    /// Brings back what the last session read, so that nothing is asked again before its time and what was dated stays dated.
    func loadCache() async {
        guard !hasLoadedCache else { return }
        hasLoadedCache = true
        if let file = await cache.load(), readings.isEmpty {
            readings = file.readings
        }
    }

    /// Asks for the apps whose turn it is. Called after each sync that succeeded; two requests per app that is due, and one more
    /// for each submission in progress whose items are not named yet.
    func sync(snapshot: BuildSnapshot) async {
        #if DEBUG
        if demoMode != nil { return }
        #endif
        await loadCache()
        guard !isForbidden, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let remaining = await budget()?.remaining
        for app in AppStoreApp.all(in: snapshot) {
            let moment = now()
            guard AppStoreReviewCadence.isDue(
                reading: readings[app.productID], lastFailure: failures[app.productID], now: moment, remainingRequests: remaining
            ) else { continue }
            guard let client = await client() else { return }
            reading.insert(app.productID)
            defer { reading.remove(app.productID) }
            do {
                let previous = readings[app.productID]
                let versions = try await client.appStoreVersions(appID: app.appID)
                let listed = try await client.reviewSubmissions(appID: app.appID).map { submission in
                    submission.carryingNames(from: previous?.submissions.first { $0.id == submission.id })
                }
                let submissions = try await Self.namingItems(of: listed, with: client)
                let reading = AppStoreAppReading.following(previous, appID: app.appID, versions: versions, submissions: submissions, at: now())
                readings[app.productID] = reading
                failures[app.productID] = nil
                let isFirst = readThisSession.insert(app.productID).inserted
                await cache.save(AppStoreFile(readings: readings))
                onRead?(app, previous, reading, isFirst)
            } catch .forbidden {
                isForbidden = true
                return
            } catch .rateLimited {
                failures[app.productID] = now()
                return
            } catch {
                failures[app.productID] = now()
            }
        }
    }

    /// Names the items of the submissions in progress, a few at a time. A read that fails for another reason than the key or the
    /// budget leaves its items unnamed, to be asked again next time.
    private static func namingItems(
        of submissions: [ReviewSubmission], with client: AppStoreConnectClient
    ) async throws(AppStoreConnectError) -> [ReviewSubmission] {
        var result = submissions
        var reads = 0
        for index in result.indices where result[index].needsItemNames && reads < itemReadLimit {
            reads += 1
            do {
                result[index] = result[index].naming(try await client.reviewSubmissionItems(submissionID: result[index].id))
            } catch {
                switch error {
                case .rateLimited, .forbidden: throw error
                default: continue
                }
            }
        }
        return result
    }

    /// The key was reset or the account removed: what was read goes, and the next key is asked again.
    func reset() async {
        readings = [:]
        failures = [:]
        readThisSession = []
        isForbidden = false
        await cache.delete()
    }
}
