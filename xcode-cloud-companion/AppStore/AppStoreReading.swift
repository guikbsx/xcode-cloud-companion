import Foundation

/// Where a version stands in the review, in the five steps Cumulus dates. Apple dates none of them.
nonisolated enum AppStoreReviewPhase: String, Codable, Sendable {
    case waiting, inReview, approved, rejected, live

    /// A version in preparation, or in a state with no step of its own, has none. A submission with unresolved issues refuses
    /// its version whatever state the version shows.
    static func of(_ version: AppStoreVersion, submissions: [ReviewSubmission]) -> AppStoreReviewPhase? {
        if ReviewSubmission.current(for: version.id, in: submissions)?.state == .unresolvedIssues { return .rejected }
        switch version.state {
        case .waitingForReview: return .waiting
        case .inReview: return .inReview
        case .pendingDeveloperRelease, .pendingAppleRelease, .processingForDistribution: return .approved
        case .rejected, .metadataRejected: return .rejected
        case .readyForDistribution: return .live
        default: return nil
        }
    }
}

nonisolated extension ReviewSubmission {
    /// The submission of a version that is not finished, else its latest one.
    static func current(for versionID: String, in submissions: [ReviewSubmission]) -> ReviewSubmission? {
        let mine = submissions.filter { $0.versionID == versionID }
        let open = mine.filter { $0.state != .complete }
        return (open.isEmpty ? mine : open).max { ($0.submittedDate ?? .distantPast) < ($1.submittedDate ?? .distantPast) }
    }
}

/// The times at which Cumulus itself saw a version move on, the last time it did. Apple dates none of these, so they are the
/// time of the read that first showed the new state, and only when the read before showed another one: the first read of a version
/// notes nothing, and a restart reads the cache and notes nothing again.
nonisolated struct AppStoreObservation: Codable, Sendable, Equatable {
    var waitingSeenAt: Date?
    var inReviewSeenAt: Date?
    /// Ready to release by hand, or on its way (pending Apple release, processing for distribution).
    var approvedSeenAt: Date?
    var rejectedSeenAt: Date?
    var liveSeenAt: Date?
    var phasedCompleteSeenAt: Date?
}

/// One trip of a version through the review as Cumulus saw it. `submittedDate` is Apple's, as it read when the version was seen
/// waiting: a submission sent again has it written over, so every trip keeps its own.
nonisolated struct AppStoreReviewCycle: Codable, Sendable, Equatable, Identifiable {
    enum Outcome: String, Codable, Sendable {
        case approved, rejected
    }

    var id: String
    var versionID: String
    var submissionID: String?
    var submittedDate: Date?
    var waitingSeenAt: Date?
    var inReviewSeenAt: Date?
    var endSeenAt: Date?
    var outcome: Outcome?

    var isOpen: Bool { endSeenAt == nil }
}

/// What the last read of an app said, kept on disk with the times Cumulus saw things change.
nonisolated struct AppStoreAppReading: Codable, Sendable, Equatable {
    static let cycleLimit = 30

    var appID: String
    /// Newest first.
    var versions: [AppStoreVersion]
    var submissions: [ReviewSubmission]
    var readAt: Date
    /// By version.
    var observations: [String: AppStoreObservation] = [:]
    /// Oldest first.
    var cycles: [AppStoreReviewCycle] = []

    func version(id: String) -> AppStoreVersion? {
        versions.first { $0.id == id }
    }

    /// The reading that follows `previous`: what changed between the two reads is dated by this one.
    static func following(
        _ previous: AppStoreAppReading?, appID: String, versions: [AppStoreVersion], submissions: [ReviewSubmission], at now: Date
    ) -> AppStoreAppReading {
        var observations: [String: AppStoreObservation] = [:]
        var cycles = previous?.cycles ?? []
        for version in versions {
            var seen = previous?.observations[version.id] ?? AppStoreObservation()
            if let previous, let before = previous.version(id: version.id) {
                let beforePhase = AppStoreReviewPhase.of(before, submissions: previous.submissions)
                let afterPhase = AppStoreReviewPhase.of(version, submissions: submissions)
                if let afterPhase, afterPhase != beforePhase {
                    note(afterPhase, of: version, in: &seen, cycles: &cycles, submissions: submissions, at: now)
                }
                if version.phasedRelease?.state == .complete, before.phasedRelease?.state != .complete {
                    seen.phasedCompleteSeenAt = now
                }
            }
            if seen != AppStoreObservation() { observations[version.id] = seen }
        }
        let kept = Set(versions.map(\.id))
        cycles = cycles.filter { kept.contains($0.versionID) }.suffix(cycleLimit).map { $0 }
        return AppStoreAppReading(appID: appID, versions: versions, submissions: submissions, readAt: now, observations: observations, cycles: cycles)
    }

    private static func note(
        _ phase: AppStoreReviewPhase, of version: AppStoreVersion, in seen: inout AppStoreObservation, cycles: inout [AppStoreReviewCycle],
        submissions: [ReviewSubmission], at now: Date
    ) {
        let submission = ReviewSubmission.current(for: version.id, in: submissions)
        let openIndex = cycles.lastIndex { $0.versionID == version.id }.flatMap { cycles[$0].isOpen ? $0 : nil }
        switch phase {
        case .waiting:
            seen.waitingSeenAt = now
            seen.inReviewSeenAt = nil
            seen.approvedSeenAt = nil
            seen.rejectedSeenAt = nil
            cycles.append(AppStoreReviewCycle(
                id: "\(version.id)-\(Int(now.timeIntervalSince1970))", versionID: version.id, submissionID: submission?.id,
                submittedDate: submission?.submittedDate, waitingSeenAt: now
            ))
        case .inReview:
            seen.inReviewSeenAt = now
            seen.approvedSeenAt = nil
            seen.rejectedSeenAt = nil
            if let openIndex {
                cycles[openIndex].inReviewSeenAt = now
            } else {
                cycles.append(AppStoreReviewCycle(
                    id: "\(version.id)-\(Int(now.timeIntervalSince1970))", versionID: version.id, submissionID: submission?.id,
                    submittedDate: submission?.submittedDate, inReviewSeenAt: now
                ))
            }
        case .approved:
            seen.approvedSeenAt = now
            if let openIndex {
                cycles[openIndex].endSeenAt = now
                cycles[openIndex].outcome = .approved
            }
        case .rejected:
            seen.rejectedSeenAt = now
            if let openIndex {
                cycles[openIndex].endSeenAt = now
                cycles[openIndex].outcome = .rejected
            }
        case .live:
            seen.liveSeenAt = now
        }
    }
}

/// Every app's last reading, in one file of the account's folder: it goes with the account.
nonisolated struct AppStoreFile: Codable, Sendable, Equatable {
    static let currentVersion = 1

    var schemaVersion = AppStoreFile.currentVersion
    /// By Xcode Cloud product.
    var readings: [String: AppStoreAppReading] = [:]
}

nonisolated struct AppStoreCache: Sendable {
    var fileURL: URL

    @concurrent func load() async -> AppStoreFile? {
        guard let data = try? Data(contentsOf: fileURL), let file = try? JSONDecoder().decode(AppStoreFile.self, from: data),
              file.schemaVersion == AppStoreFile.currentVersion
        else { return nil }
        return file
    }

    @concurrent func save(_ file: AppStoreFile) async {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(file).write(to: fileURL, options: [.atomic])
    }

    @concurrent func delete() async {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// An app that has an App Store Connect app to ask about, as a sync knows it.
nonisolated struct AppStoreApp: Sendable, Equatable, Identifiable {
    /// The Xcode Cloud product: what a muted app and a palette are keyed by.
    var productID: String
    var appID: String
    var name: String

    var id: String { productID }

    static func all(in snapshot: BuildSnapshot) -> [AppStoreApp] {
        snapshot.products.compactMap { product in
            product.appID.map { AppStoreApp(productID: product.id, appID: $0, name: product.displayName) }
        }
    }
}
