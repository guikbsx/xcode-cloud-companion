import Foundation

/// What is kept of an app's topics: each names its reviews by identifier, not by a position in a list that changes.
nonisolated struct ReviewTopicsRecord: Codable, Sendable, Equatable {
    static let currentVersion = 1

    struct Topic: Codable, Sendable, Equatable {
        var name: String
        var reviewIDs: [String]
    }

    var schemaVersion: Int? = ReviewTopicsRecord.currentVersion
    var generatedAt: Date
    /// The reviews the model was shown: a review that is not here is new.
    var shownReviewIDs: [String]
    /// Nil when the model gave nothing usable: that is kept too, so the same reviews are not asked again.
    var topics: [Topic]?

    var hasTopics: Bool { topics?.isEmpty == false }
}

nonisolated struct ReviewTopicsCache: Sendable {
    var directory: URL

    private func fileURL(appID: String, language: FailureInsightLanguage) -> URL {
        directory.appending(path: "\(appID)-\(language.cacheKey).json")
    }

    @concurrent func load(appID: String, language: FailureInsightLanguage) async -> ReviewTopicsRecord? {
        guard Self.isSafe(appID), let data = try? Data(contentsOf: fileURL(appID: appID, language: language)),
              let record = try? JSONDecoder().decode(ReviewTopicsRecord.self, from: data),
              record.schemaVersion == ReviewTopicsRecord.currentVersion
        else { return nil }
        return record
    }

    @concurrent func save(_ record: ReviewTopicsRecord, appID: String, language: FailureInsightLanguage) async {
        guard Self.isSafe(appID) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(record).write(to: fileURL(appID: appID, language: language), options: [.atomic])
    }

    @concurrent func deleteAll() async {
        try? FileManager.default.removeItem(at: directory)
    }

    private static func isSafe(_ appID: String) -> Bool {
        !appID.isEmpty && appID.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
}
