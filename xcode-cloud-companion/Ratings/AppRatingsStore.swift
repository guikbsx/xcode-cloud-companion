import Foundation
import Observation

/// The ratings of the account's apps. The average is read once a day in a country from the public lookup of the App Store (it
/// needs no key and spends none of the key's budget), and kept: Apple keeps no history of it. The latest reviews and Apple's
/// summary of them come from the App Store Connect API, once a day too. Nothing is asked of the API while the hour's requests are
/// nearly spent, a failed read is tried again after an hour, and a key Apple says cannot read the reviews is not asked again until
/// the app is restarted.
@Observable
final class AppRatingsStore {
    static let retryInterval: TimeInterval = 3600
    static let readInterval: TimeInterval = 24 * 3600

    /// What a lookup said about an app in a country: no sample is kept for an app the country's store does not have.
    enum Availability: Equatable, Sendable {
        case unknown
        case available
        case notInStore
    }

    /// By Apple's app identifier.
    private(set) var records: [String: AppRatingsRecord] = [:]
    private(set) var reading: Set<String> = []
    /// Apple answered 403: the key cannot read the reviews.
    private(set) var isForbidden = false
    private var availability: [String: Availability] = [:]
    /// What the user chose, by app; the Mac's region otherwise.
    private(set) var chosenCountries: [String: String] = [:]

    @ObservationIgnored private let cache: RatingsCache
    @ObservationIgnored private let fetcher: (any ITunesLookupFetching)?
    @ObservationIgnored private let client: () async -> AppStoreConnectClient?
    @ObservationIgnored private let budget: () async -> RateLimit?
    @ObservationIgnored private let appStoreReading: (String) -> AppStoreAppReading?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var hasLoadedCache = false
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var lookupFailures: [String: Date] = [:]
    @ObservationIgnored private var lookupAnswers: [String: Date] = [:]
    @ObservationIgnored private var apiFailures: [String: Date] = [:]
    @ObservationIgnored private var knownApps: [String: String] = [:]

    static let countriesKey = "ratings.countries"

    /// A nil `fetcher` reads no rating, ever: tests, and an account that is not followed. `appStoreReading` gives the versions
    /// of an app by its identifier, for the platform and the day a version came out.
    init(
        cache: RatingsCache, fetcher: (any ITunesLookupFetching)?, client: @escaping () async -> AppStoreConnectClient?,
        budget: @escaping () async -> RateLimit?, appStoreReading: @escaping (String) -> AppStoreAppReading? = { _ in nil },
        defaults: UserDefaults = .standard, locale: Locale = .current, calendar: Calendar = .current, now: @escaping () -> Date = { Date() }
    ) {
        self.cache = cache
        self.fetcher = fetcher
        self.client = client
        self.budget = budget
        self.appStoreReading = appStoreReading
        self.defaults = defaults
        self.locale = locale
        self.calendar = calendar
        self.now = now
        chosenCountries = (defaults.dictionary(forKey: Self.countriesKey) as? [String: String]) ?? [:]
    }

    // MARK: - Country

    /// The country the rating of the app is read in, alpha-2 in lower case. One choice for the app whatever the account: an app
    /// identifier is Apple's, so it is the same in every account.
    func country(forAppID appID: String) -> String {
        RatingsCountry.normalized(chosenCountries[appID]) ?? RatingsCountry.defaultCode(locale: locale)
    }

    func isCountryChosen(forAppID appID: String) -> Bool {
        RatingsCountry.normalized(chosenCountries[appID]) != nil
    }

    /// Choosing the Mac's own region gives the choice back. Nothing is read here: `refresh(appID:)` reads the new country.
    func setCountry(_ code: String?, forAppID appID: String) {
        if let code = RatingsCountry.normalized(code), code != RatingsCountry.defaultCode(locale: locale) {
            chosenCountries[appID] = code
        } else {
            chosenCountries[appID] = nil
        }
        defaults.set(chosenCountries, forKey: Self.countriesKey)
    }

    var countryChoices: [RatingsCountry.Choice] {
        RatingsCountry.choices(locale: locale)
    }

    func countryName(forAppID appID: String) -> String {
        RatingsCountry.name(of: country(forAppID: appID), locale: locale)
    }

    // MARK: - What is known

    func record(forAppID appID: String) -> AppRatingsRecord? {
        records[appID]
    }

    /// The samples of the app's country, oldest first.
    func samples(forAppID appID: String) -> [RatingSample] {
        records[appID]?.samples[country(forAppID: appID)] ?? []
    }

    func availability(forAppID appID: String) -> Availability {
        availability[appID + "/" + country(forAppID: appID)] ?? (samples(forAppID: appID).isEmpty ? .unknown : .available)
    }

    func reviews(forAppID appID: String) -> [CustomerReview] {
        records[appID]?.reviews ?? []
    }

    func summary(forAppID appID: String) -> ReviewSummary? {
        records[appID]?.summary
    }

    func isReading(_ appID: String) -> Bool {
        reading.contains(appID)
    }

    /// What each version did to the rating, oldest release first, from the versions of the App Store reading of the app.
    func effects(forAppID appID: String) -> [VersionRatingEffect] {
        let releases = (appStoreReading(appID).map { reading in
            reading.versions.reversed().map { VersionRatingEffect.Release(version: $0.versionString, liveSeenAt: reading.observations[$0.id]?.liveSeenAt) }
        } ?? [])
        let samples = samples(forAppID: appID)
        let lookupVersion = samples.last?.version.map { [VersionRatingEffect.Release(version: $0, liveSeenAt: nil)] } ?? []
        let known = Set(releases.map(\.version))
        return VersionRatingEffect.effects(
            releases: releases + lookupVersion.filter { !known.contains($0.version) }, samples: samples,
            reviews: reviews(forAppID: appID), calendar: calendar
        )
    }

    func headline(forAppID appID: String, appName: String, secondHalf: String? = nil) -> RatingsHeadline {
        let current = now()
        return RatingsHeadline.make(
            RatingsHeadline.Facts(
                appName: appName, isNotInStore: availability(forAppID: appID) == .notInStore, samples: samples(forAppID: appID),
                effects: effects(forAppID: appID), now: current, calendar: calendar
            ),
            secondHalf: secondHalf, words: RatingsWords(locale: locale, calendar: calendar)
        )
    }

    func sourceLine(forAppID appID: String) -> String? {
        RatingsHeadline.sourceLine(
            samples: samples(forAppID: appID), now: now(), words: RatingsWords(locale: locale, calendar: calendar)
        )
    }

    /// Brings back what the last session read, so that no day is read twice.
    func loadCache() async {
        guard !hasLoadedCache else { return }
        hasLoadedCache = true
        if let file = await cache.load(), records.isEmpty {
            records = file.apps
        }
    }

    // MARK: - Reading

    /// Called after each sync that succeeded: reads the apps whose day has not been read, then their reviews and summary.
    func sync(snapshot: BuildSnapshot) async {
        await loadCache()
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        var seen: Set<String> = []
        let apps = AppStoreApp.all(in: snapshot).filter { seen.insert($0.appID).inserted }
        for app in apps { knownApps[app.appID] = app.name }
        for app in apps { await readRating(appID: app.appID) }
        await readReviews(of: apps.map(\.appID))
    }

    /// Reads the rating of one app again in its country, for a country just chosen. Once a day and country still holds.
    func refresh(appID: String) async {
        await loadCache()
        await readRating(appID: appID)
    }

    private func readRating(appID: String) async {
        guard let fetcher else { return }
        let country = country(forAppID: appID)
        let key = appID + "/" + country
        let moment = now()
        if records[appID]?.hasSample(on: moment, country: country, calendar: calendar) == true { return }
        if let answered = lookupAnswers[key], calendar.isDate(answered, inSameDayAs: moment) { return }
        if let failed = lookupFailures[key], moment.timeIntervalSince(failed) < Self.retryInterval { return }

        reading.insert(appID)
        defer { reading.remove(appID) }
        guard let data = try? await fetcher.lookup(appID: appID, country: country),
              let result = ITunesLookup.decode(data, appID: appID, at: moment)
        else {
            lookupFailures[key] = moment
            return
        }
        lookupFailures[key] = nil
        lookupAnswers[key] = moment
        switch result {
        case .notInStore:
            availability[key] = .notInStore
        case .app(let kind, let sample):
            availability[key] = .available
            var record = records[appID] ?? AppRatingsRecord(appID: appID)
            record.kind = kind ?? record.kind
            record.add(sample, country: country, calendar: calendar)
            records[appID] = record
            await cache.save(RatingsFile(apps: records))
        }
    }

    private func platform(of appID: String) -> String {
        if let kind = records[appID]?.kind { return kind == "mac-software" ? "MAC_OS" : "IOS" }
        if let platform = appStoreReading(appID)?.versions.first?.platform, platform == "MAC_OS" || platform == "IOS" { return platform }
        return "IOS"
    }

    private func readReviews(of appIDs: [String]) async {
        guard !isForbidden else { return }
        let remaining = await budget()?.remaining
        if let remaining, remaining <= SyncSchedule.criticalRemaining { return }
        for appID in appIDs {
            let moment = now()
            let record = records[appID]
            let reviewsDue = record?.reviewsReadAt.map { moment.timeIntervalSince($0) >= Self.readInterval } ?? true
            let summaryDue = record?.summaryReadAt.map { moment.timeIntervalSince($0) >= Self.readInterval } ?? true
            guard reviewsDue || summaryDue else { continue }
            if let failed = apiFailures[appID], moment.timeIntervalSince(failed) < Self.retryInterval { continue }
            guard let client = await client() else { return }
            reading.insert(appID)
            defer { reading.remove(appID) }
            var updated = record ?? AppRatingsRecord(appID: appID)
            do {
                if reviewsDue {
                    updated.merge(reviews: try await client.customerReviews(appID: appID))
                    updated.reviewsReadAt = moment
                }
                if summaryDue {
                    updated.summary = try await client.reviewSummary(appID: appID, platform: platform(of: appID))
                    updated.summaryReadAt = moment
                }
                apiFailures[appID] = nil
            } catch .forbidden {
                isForbidden = true
                records[appID] = updated
                await cache.save(RatingsFile(apps: records))
                return
            } catch .rateLimited {
                apiFailures[appID] = moment
                records[appID] = updated
                await cache.save(RatingsFile(apps: records))
                return
            } catch {
                apiFailures[appID] = moment
            }
            records[appID] = updated
            await cache.save(RatingsFile(apps: records))
        }
    }

    /// The key was reset or the account removed: what was read goes. The countries chosen stay: they are the user's, not the account's.
    func reset() async {
        records = [:]
        availability = [:]
        lookupFailures = [:]
        lookupAnswers = [:]
        apiFailures = [:]
        isForbidden = false
        await cache.delete()
    }
}
