import Foundation

/// One day's reading of an app's rating in one country. Apple keeps no history of the rating: this is Cumulus's own, one sample a
/// calendar day (in the Mac's time zone), never written over. A nil `average` is an app nobody has rated yet.
nonisolated struct RatingSample: Codable, Sendable, Equatable {
    var date: Date
    var average: Double?
    var count: Int
    /// The version the store lists, with its own rating and the day Apple dates it.
    var version: String?
    var versionAverage: Double?
    var versionCount: Int?
    var versionReleaseDate: Date?
}

/// A written review as the App Store Connect API gives it. Every field but the identifier may be missing or unreadable.
nonisolated struct CustomerReview: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var rating: Int?
    var title: String?
    var body: String?
    var nickname: String?
    var createdDate: Date?
    /// Alpha-3, such as `FRA`.
    var territory: String?
}

/// The summary Apple writes of an app's reviews.
nonisolated struct ReviewSummary: Codable, Sendable, Equatable {
    var text: String
    var locale: String?
    var territory: String?
    var createdDate: Date?
}

/// Everything kept about one app, by Apple's app identifier.
nonisolated struct AppRatingsRecord: Codable, Sendable, Equatable {
    static let sampleDays = 400
    static let reviewLimit = 200

    var appID: String
    /// What the last lookup said the app is (`software`, `mac-software`).
    var kind: String?
    /// By country (alpha-2, lower case), oldest first.
    var samples: [String: [RatingSample]] = [:]
    /// Newest first.
    var reviews: [CustomerReview] = []
    var reviewsReadAt: Date?
    var summary: ReviewSummary?
    var summaryReadAt: Date?

    /// Adds the sample unless the calendar day of that country already has one, and lets go of what is older than 400 days.
    mutating func add(_ sample: RatingSample, country: String, calendar: Calendar) {
        var list = samples[country] ?? []
        guard !list.contains(where: { calendar.isDate($0.date, inSameDayAs: sample.date) }) else { return }
        list.append(sample)
        list.sort { $0.date < $1.date }
        if let limit = calendar.date(byAdding: .day, value: -Self.sampleDays, to: sample.date) {
            list.removeAll { $0.date < limit }
        }
        samples[country] = list
    }

    func hasSample(on day: Date, country: String, calendar: Calendar) -> Bool {
        samples[country]?.contains { calendar.isDate($0.date, inSameDayAs: day) } ?? false
    }

    /// The new ones first, then what was known, 200 at most. A review that comes back is the one already kept.
    mutating func merge(reviews incoming: [CustomerReview]) {
        let known = Set(reviews.map(\.id))
        let fresh = incoming.filter { !known.contains($0.id) }
        reviews = (fresh + reviews).sorted { ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast) }
        if reviews.count > Self.reviewLimit { reviews.removeLast(reviews.count - Self.reviewLimit) }
    }
}

nonisolated struct RatingsFile: Codable, Sendable, Equatable {
    static let currentVersion = 1

    var schemaVersion = RatingsFile.currentVersion
    /// By Apple's app identifier.
    var apps: [String: AppRatingsRecord] = [:]
}

nonisolated struct RatingsCache: Sendable {
    var fileURL: URL

    @concurrent func load() async -> RatingsFile? {
        guard let data = try? Data(contentsOf: fileURL), let file = try? JSONDecoder().decode(RatingsFile.self, from: data),
              file.schemaVersion == RatingsFile.currentVersion
        else { return nil }
        return file
    }

    @concurrent func save(_ file: RatingsFile) async {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(file).write(to: fileURL, options: [.atomic])
    }

    @concurrent func delete() async {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

// MARK: - The lookup

/// What `itunes.apple.com/lookup` answers. Nothing in it is trusted to be there: a field that does not read is nil.
nonisolated struct ITunesLookup: Decodable, Sendable {
    let resultCount: Int?
    let results: [Item]?

    struct Item: Decodable, Sendable {
        let trackId: Tolerant<Int>?
        let kind: Tolerant<String>?
        let version: Tolerant<String>?
        let currentVersionReleaseDate: Tolerant<Date>?
        let averageUserRating: Tolerant<Double>?
        let userRatingCount: Tolerant<Int>?
        let averageUserRatingForCurrentVersion: Tolerant<Double>?
        let userRatingCountForCurrentVersion: Tolerant<Int>?
    }

    /// An app that is not in the store of the country has no result.
    enum Reading: Sendable, Equatable {
        case notInStore
        case app(kind: String?, sample: RatingSample)
    }

    static func decode(_ data: Data, appID: String, at date: Date) -> Reading? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let lookup = try? decoder.decode(ITunesLookup.self, from: data) else { return nil }
        let items = lookup.results ?? []
        guard let item = items.first(where: { $0.trackId?.value.map(String.init) == appID }) ?? items.first else {
            return (lookup.resultCount ?? 0) == 0 ? .notInStore : nil
        }
        let count = max(item.userRatingCount?.value ?? 0, 0)
        let versionCount = item.userRatingCountForCurrentVersion?.value.map { max($0, 0) }
        let sample = RatingSample(
            date: date,
            average: count > 0 ? item.averageUserRating?.value : nil,
            count: count,
            version: item.version?.value,
            versionAverage: (versionCount ?? 0) > 0 ? item.averageUserRatingForCurrentVersion?.value : nil,
            versionCount: versionCount,
            versionReleaseDate: item.currentVersionReleaseDate?.value
        )
        return .app(kind: item.kind?.value, sample: sample)
    }
}

// MARK: - The reviews and their summary

nonisolated struct CustomerReviewsDocument: Decodable, Sendable {
    let data: [Resource]

    struct Resource: Decodable, Sendable {
        let id: String
        let attributes: Attributes?
    }

    struct Attributes: Decodable, Sendable {
        let rating: Tolerant<Int>?
        let title: Tolerant<String>?
        let body: Tolerant<String>?
        let reviewerNickname: Tolerant<String>?
        let createdDate: Tolerant<Date>?
        let territory: Tolerant<String>?
    }

    var reviews: [CustomerReview] {
        data.map { resource in
            let attributes = resource.attributes
            return CustomerReview(
                id: resource.id, rating: attributes?.rating?.value, title: attributes?.title?.value, body: attributes?.body?.value,
                nickname: attributes?.reviewerNickname?.value, createdDate: attributes?.createdDate?.value, territory: attributes?.territory?.value
            )
        }
    }
}

/// The attributes are those the documentation describes (`text`, `locale`, `platform`, `territory`, `createdDate`); none was ever seen.
nonisolated struct ReviewSummarizationsDocument: Decodable, Sendable {
    let data: [Resource]

    struct Resource: Decodable, Sendable {
        let id: String
        let attributes: Attributes?
    }

    struct Attributes: Decodable, Sendable {
        let text: Tolerant<String>?
        let locale: Tolerant<String>?
        let territory: Tolerant<String>?
        let createdDate: Tolerant<Date>?
    }

    /// The most recent one that has words.
    var summary: ReviewSummary? {
        data.compactMap { resource -> ReviewSummary? in
            guard let attributes = resource.attributes, let text = attributes.text?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else { return nil }
            return ReviewSummary(
                text: text, locale: attributes.locale?.value, territory: attributes.territory?.value, createdDate: attributes.createdDate?.value
            )
        }
        .max { ($0.createdDate ?? .distantPast) < ($1.createdDate ?? .distantPast) }
    }
}

extension AppStoreConnectClient {
    /// The newest reviews of an app: one page, no paging.
    func customerReviews(appID: String) async throws(AppStoreConnectError) -> [CustomerReview] {
        let document: CustomerReviewsDocument = try await decoded(at: AppStoreConnectEndpoint.customerReviews(appID: appID))
        return document.reviews
    }

    func reviewSummary(appID: String, platform: String) async throws(AppStoreConnectError) -> ReviewSummary? {
        let document: ReviewSummarizationsDocument = try await decoded(at: AppStoreConnectEndpoint.customerReviewSummarizations(appID: appID, platform: platform))
        return document.summary
    }
}
