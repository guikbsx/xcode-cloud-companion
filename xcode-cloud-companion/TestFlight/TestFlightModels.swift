import Foundation

/// `processingState` of a build. Only `VALID` was seen on a real account (13/10/2026); the others are Apple's documented values.
nonisolated enum TestFlightProcessing: String, Codable, Sendable {
    case processing, failed, invalid, valid, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "PROCESSING": self = .processing
        case "FAILED": self = .failed
        case "INVALID": self = .invalid
        case "VALID": self = .valid
        default: self = .unknown
        }
    }
}

/// `internalBuildState` and `externalBuildState` of a build. Seen on a real account: `READY_FOR_BETA_SUBMISSION`,
/// `READY_FOR_BETA_TESTING`, `IN_BETA_TESTING`, `EXPIRED`. The review, processing and rejection values are Apple's
/// documented names, not yet seen; any other reads as `unknown`. A missing export compliance is named because the card
/// that gives a build to groups has to say Apple is waiting for the answer.
nonisolated enum TestFlightBetaState: String, Codable, Sendable {
    case processing, readyForSubmission, waitingForReview, inReview, rejected, approved, ready, testing, expired, missingCompliance, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "PROCESSING": self = .processing
        case "READY_FOR_BETA_SUBMISSION": self = .readyForSubmission
        case "WAITING_FOR_BETA_REVIEW": self = .waitingForReview
        case "IN_BETA_REVIEW": self = .inReview
        case "BETA_REJECTED": self = .rejected
        case "BETA_APPROVED": self = .approved
        case "READY_FOR_BETA_TESTING": self = .ready
        case "IN_BETA_TESTING": self = .testing
        case "EXPIRED": self = .expired
        case "MISSING_EXPORT_COMPLIANCE": self = .missingCompliance
        default: self = .unknown
        }
    }
}

/// `betaReviewState` of the submission of a build to the beta review. Only `APPROVED` was seen on a real account.
nonisolated enum TestFlightReviewState: String, Codable, Sendable {
    case waiting, inReview, rejected, approved, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "WAITING_FOR_REVIEW": self = .waiting
        case "IN_REVIEW": self = .inReview
        case "REJECTED": self = .rejected
        case "APPROVED": self = .approved
        default: self = .unknown
        }
    }
}

nonisolated struct TestFlightGroup: Codable, Sendable, Equatable {
    var name: String
    var isInternal: Bool
    /// Apple's identifier; nil in a reading kept by an earlier version.
    var id: String? = nil
}

/// Where a TestFlight build stands, in the one word the card says.
nonisolated enum TestFlightStatus: Sendable, Equatable {
    case processing
    case processingFailed
    case waitingForReview
    case inReview
    case rejected
    /// In testing with at least one group of testers.
    case available
    /// Processed, but in no group yet.
    case ready
    case expired
    case unknown
}

/// A build of an app as TestFlight lists it. Apple dates the upload, the expiry and the sending to the beta review;
/// the end of the processing and the approval are states without a date.
nonisolated struct TestFlightBuild: Codable, Sendable, Equatable, Identifiable {
    var id: String
    /// The build number (`version` of the build in Apple's words).
    var buildNumber: String?
    /// “1.4”: the version of the app the build belongs to.
    var marketingVersion: String?
    var platform: String?
    var uploadedDate: Date?
    var expirationDate: Date?
    var isMarkedExpired: Bool
    var processing: TestFlightProcessing
    var internalState: TestFlightBetaState
    var externalState: TestFlightBetaState
    /// Nil when the build was never sent to the beta review.
    var review: TestFlightReviewState?
    var reviewSubmittedDate: Date?
    var groups: [TestFlightGroup]
    /// Whether Apple tells the testers by itself when the build reaches them; nil when it did not say.
    var autoNotifyEnabled: Bool? = nil
    /// The identifier of the build's beta detail, which carries `autoNotifyEnabled`.
    var betaDetailID: String? = nil

    /// Apple waits for the answer about encryption before any tester gets the build.
    var needsExportCompliance: Bool {
        internalState == .missingCompliance || externalState == .missingCompliance
    }

    /// “1.4 (412)”, or the number alone when the version is not known.
    var label: String {
        switch (marketingVersion?.nilIfBlank, buildNumber?.nilIfBlank) {
        case let (version?, number?): "\(version) (\(number))"
        case let (version?, nil): version
        case let (nil, number?): number
        case (nil, nil): "?"
        }
    }

    func isExpired(at now: Date) -> Bool {
        isMarkedExpired || (internalState == .expired && externalState == .expired) || (expirationDate.map { $0 <= now } ?? false)
    }

    func status(at now: Date) -> TestFlightStatus {
        if isExpired(at: now) { return .expired }
        switch processing {
        case .failed, .invalid: return .processingFailed
        case .processing: return .processing
        case .valid, .unknown: break
        }
        if internalState == .processing || externalState == .processing { return .processing }
        // The beta review speaks first: a build that tests inside while it waits for its review is still waiting for it.
        if externalState != .testing {
            if externalState == .rejected || review == .rejected { return .rejected }
            if externalState == .inReview || review == .inReview { return .inReview }
            if externalState == .waitingForReview || review == .waiting { return .waitingForReview }
        }
        if internalState == .testing || externalState == .testing { return .available }
        if internalState == .ready || externalState == .ready || externalState == .readyForSubmission || externalState == .approved { return .ready }
        return .unknown
    }

    /// The groups of `groups` the build is in: only those Apple lists for it. A group that is meant to get every build is not
    /// assumed to have it: Xcode Cloud builds do not enter it by themselves.
    func memberGroupIDs(in groups: [BetaGroup]) -> Set<String> {
        var ids: Set<String> = []
        for known in self.groups {
            if let id = known.id {
                ids.insert(id)
            } else if let match = groups.first(where: { $0.name == known.name && $0.isInternal == known.isInternal }) {
                ids.insert(match.id)
            }
        }
        return ids.intersection(groups.map(\.id))
    }

    /// In testing with an external group, which is what the banner of availability says.
    func isAvailableToExternalTesters(at now: Date) -> Bool {
        externalState == .testing && !isExpired(at: now)
    }

    /// The testers the build is for, from its groups and from the states: Apple does not always list the group of
    /// internal testers who get every build.
    func testers(at now: Date) -> TestFlightTesters {
        let live = !isExpired(at: now)
        let hasExternalGroup = groups.contains { !$0.isInternal }
        let hasInternalGroup = groups.contains { $0.isInternal }
        let externalInvolved = [.testing, .waitingForReview, .inReview, .rejected, .approved].contains(externalState) || review != nil
        return TestFlightTesters(
            hasInternal: hasInternalGroup || (live && internalState == .testing),
            hasExternal: hasExternalGroup || externalInvolved
        )
    }

    /// The days left before the build stops working: nil once expired or when Apple gave no date.
    func daysLeft(at now: Date) -> Int? {
        guard !isExpired(at: now), let expirationDate else { return nil }
        return max(1, Int((expirationDate.timeIntervalSince(now) / 86400).rounded(.up)))
    }
}

nonisolated struct TestFlightTesters: Sendable, Equatable {
    var hasInternal: Bool
    var hasExternal: Bool

    var isEmpty: Bool { !hasInternal && !hasExternal }
}

// MARK: - Reading

/// The times at which Cumulus itself saw a build move on. Apple dates none of these, so they are not Apple's times:
/// they are the time of the read that first showed the new state, and only when the read before showed the old one.
nonisolated struct TestFlightObservation: Codable, Sendable, Equatable {
    var processedSeenAt: Date?
    var internalAvailableSeenAt: Date?
    var externalAvailableSeenAt: Date?
    /// Apple does not say when a build was expired by hand, and may leave its expiry date as it was.
    var expiredSeenAt: Date?
}

/// What the last read of an app said, kept on disk with the times Cumulus saw things change.
nonisolated struct TestFlightReading: Codable, Sendable, Equatable {
    var appID: String
    /// Newest first.
    var builds: [TestFlightBuild]
    var readAt: Date
    var observations: [String: TestFlightObservation] = [:]
    /// What each build's usage said at the last read, by build identifier; nil when never read (a file kept by an earlier version).
    var usages: [String: TestFlightBuildUsage]? = nil
    /// The latest tester feedback of the app, newest first, with the time it was read.
    var feedback: [TestFlightFeedback]? = nil
    var feedbackReadAt: Date? = nil

    /// The reading that follows `previous`: what changed between the two reads is dated by this one.
    static func following(_ previous: TestFlightReading?, appID: String, builds: [TestFlightBuild], at now: Date) -> TestFlightReading {
        var observations: [String: TestFlightObservation] = [:]
        for build in builds {
            var seen = previous?.observations[build.id] ?? TestFlightObservation()
            if let before = previous?.builds.first(where: { $0.id == build.id }) {
                if seen.processedSeenAt == nil, before.processing == .processing, build.processing == .valid {
                    seen.processedSeenAt = now
                }
                if seen.internalAvailableSeenAt == nil, before.internalState != .testing, build.internalState == .testing {
                    seen.internalAvailableSeenAt = now
                }
                if seen.externalAvailableSeenAt == nil, before.externalState != .testing, build.externalState == .testing {
                    seen.externalAvailableSeenAt = now
                }
            }
            if let before = previous?.builds.first(where: { $0.id == build.id }), seen.expiredSeenAt == nil, !before.isMarkedExpired, build.isMarkedExpired {
                seen.expiredSeenAt = now
            }
            if seen != TestFlightObservation() { observations[build.id] = seen }
        }
        var next = TestFlightReading(appID: appID, builds: builds, readAt: now, observations: observations)
        let ids = Set(builds.map(\.id))
        next.usages = previous?.usages?.filter { ids.contains($0.key) }
        next.feedback = previous?.feedback
        next.feedbackReadAt = previous?.feedbackReadAt
        return next
    }

    func build(id: String) -> TestFlightBuild? {
        builds.first { $0.id == id }
    }
}

// MARK: - Usage and feedback

/// What the testers did with a build, as `betaBuildUsages` counts it over the window Apple answers for (a year). A count Apple left
/// out is nil: it is not said, and it is not zero.
nonisolated struct TestFlightBuildUsage: Codable, Sendable, Equatable {
    var installs: Int?
    var sessions: Int?
    var crashes: Int?
    var feedbacks: Int?
    var invites: Int?
    var readAt: Date

    var isEmpty: Bool { installs == nil && sessions == nil && crashes == nil && feedbacks == nil && invites == nil }
}

/// A piece of feedback a tester sent from TestFlight. The tester's address, which Apple sends along, is never read, so it is never kept.
nonisolated struct TestFlightFeedback: Codable, Sendable, Equatable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case screenshot, crash
    }

    var id: String
    var kind: Kind
    var comment: String?
    var createdDate: Date
    /// Apple's identifier of the device, such as `iPhone18_1`.
    var deviceModel: String?
    var osVersion: String?
    var buildID: String?
    /// The build number of the build the feedback is about.
    var buildNumber: String?
}

// MARK: - Decoding

/// The answer of `betaBuildUsages`: a document of metrics, not JSON:API resources.
nonisolated struct TestFlightUsageDocument: Decodable, Sendable {
    let data: [Entry]?

    struct Entry: Decodable, Sendable {
        let dataPoints: [Point]?
    }

    struct Point: Decodable, Sendable {
        let values: Values?
    }

    struct Values: Decodable, Sendable {
        let installCount: Tolerant<Int>?
        let sessionCount: Tolerant<Int>?
        let crashCount: Tolerant<Int>?
        let feedbackCount: Tolerant<Int>?
        let inviteCount: Tolerant<Int>?
    }

    /// The counts of the first window; nil when Apple gave none.
    func usage(at date: Date) -> TestFlightBuildUsage? {
        guard let values = data?.first?.dataPoints?.first?.values else { return nil }
        let usage = TestFlightBuildUsage(
            installs: values.installCount?.value, sessions: values.sessionCount?.value, crashes: values.crashCount?.value,
            feedbacks: values.feedbackCount?.value, invites: values.inviteCount?.value, readAt: date
        )
        return usage.isEmpty ? nil : usage
    }
}

/// The fields asked for in a feedback: `email` is not one of them.
nonisolated struct TestFlightFeedbackAttributes: Decodable, Sendable {
    let comment: String?
    let createdDate: Date?
    let deviceModel: String?
    let osVersion: String?
}

nonisolated extension JSONAPIDocument where Attributes == TestFlightFeedbackAttributes {
    static let commentLimit = 500

    /// The feedback with its build number, newest first. A feedback without a date is left out.
    func feedback(kind: TestFlightFeedback.Kind) -> [TestFlightFeedback] {
        data.compactMap { resource -> TestFlightFeedback? in
            guard let attributes = resource.attributes, let created = attributes.createdDate else { return nil }
            let buildIdentifier = resource.relationship("build")
            return TestFlightFeedback(
                id: resource.id, kind: kind, comment: attributes.comment?.nilIfBlank.map { String($0.prefix(Self.commentLimit)) }, createdDate: created,
                deviceModel: attributes.deviceModel?.nilIfBlank, osVersion: attributes.osVersion?.nilIfBlank, buildID: buildIdentifier?.id,
                buildNumber: includedResource(for: buildIdentifier)?.attributes?.version
            )
        }
        .sorted { $0.createdDate > $1.createdDate }
    }
}

nonisolated struct TestFlightBuildAttributes: Decodable, Sendable {
    let version: String?
    let uploadedDate: Date?
    let expirationDate: Date?
    let expired: Bool?
    let processingState: String?
}

nonisolated extension JSONAPIDocument where Attributes == TestFlightBuildAttributes {
    /// The builds with their states, review, version and groups, newest upload first. Whatever Apple left out reads as unknown.
    var testFlightBuilds: [TestFlightBuild] {
        let builds = data.map { resource -> TestFlightBuild in
            let detailIdentifier = resource.relationship("buildBetaDetail")
            let detail = includedResource(for: detailIdentifier)?.attributes
            let review = includedResource(for: resource.relationship("betaAppReviewSubmission"))?.attributes
            let version = includedResource(for: resource.relationship("preReleaseVersion"))?.attributes
            let groups = resource.relationships("betaGroups").compactMap { identifier -> TestFlightGroup? in
                guard let attributes = includedResource(for: identifier)?.attributes, let name = attributes.name else { return nil }
                return TestFlightGroup(name: name, isInternal: attributes.isInternalGroup ?? false, id: identifier.id)
            }
            return TestFlightBuild(
                id: resource.id, buildNumber: resource.attributes?.version, marketingVersion: version?.version, platform: version?.platform,
                uploadedDate: resource.attributes?.uploadedDate, expirationDate: resource.attributes?.expirationDate,
                isMarkedExpired: resource.attributes?.expired ?? false, processing: TestFlightProcessing(apple: resource.attributes?.processingState),
                internalState: TestFlightBetaState(apple: detail?.internalBuildState), externalState: TestFlightBetaState(apple: detail?.externalBuildState),
                review: review.map { TestFlightReviewState(apple: $0.betaReviewState) }, reviewSubmittedDate: review?.submittedDate, groups: groups,
                autoNotifyEnabled: detail?.autoNotifyEnabled, betaDetailID: detailIdentifier?.id
            )
        }
        return builds.sorted { ($0.uploadedDate ?? .distantPast) > ($1.uploadedDate ?? .distantPast) }
    }
}
