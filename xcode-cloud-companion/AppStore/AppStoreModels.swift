import Foundation

/// `appVersionState` of a version of an app. Only `READY_FOR_DISTRIBUTION` and `PREPARE_FOR_SUBMISSION` were seen on a real account
/// (18/11/2026); the others are Apple's documented values. Any other value reads as `unknown`.
nonisolated enum AppStoreVersionState: String, Codable, Sendable {
    case accepted, developerRejected, inReview, invalidBinary, metadataRejected, pendingAppleRelease, pendingDeveloperRelease
    case prepareForSubmission, processingForDistribution, readyForDistribution, readyForReview, rejected, replacedWithNewVersion
    case waitingForExportCompliance, waitingForReview, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "ACCEPTED": self = .accepted
        case "DEVELOPER_REJECTED": self = .developerRejected
        case "IN_REVIEW": self = .inReview
        case "INVALID_BINARY": self = .invalidBinary
        case "METADATA_REJECTED": self = .metadataRejected
        case "PENDING_APPLE_RELEASE": self = .pendingAppleRelease
        case "PENDING_DEVELOPER_RELEASE": self = .pendingDeveloperRelease
        case "PREPARE_FOR_SUBMISSION": self = .prepareForSubmission
        case "PROCESSING_FOR_DISTRIBUTION": self = .processingForDistribution
        case "READY_FOR_DISTRIBUTION": self = .readyForDistribution
        case "READY_FOR_REVIEW": self = .readyForReview
        case "REJECTED": self = .rejected
        case "REPLACED_WITH_NEW_VERSION": self = .replacedWithNewVersion
        case "WAITING_FOR_EXPORT_COMPLIANCE": self = .waitingForExportCompliance
        case "WAITING_FOR_REVIEW": self = .waitingForReview
        default: self = .unknown
        }
    }
}

/// `releaseType` of a version: `AFTER_APPROVAL` and `MANUAL` were seen on a real account, `SCHEDULED` is documented.
nonisolated enum AppStoreReleaseType: String, Codable, Sendable {
    case manual, afterApproval, scheduled, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "MANUAL": self = .manual
        case "AFTER_APPROVAL": self = .afterApproval
        case "SCHEDULED": self = .scheduled
        default: self = .unknown
        }
    }
}

/// `phasedReleaseState`. No phased release was ever seen on the real account: the values are Apple's documented ones.
nonisolated enum AppStorePhasedReleaseState: String, Codable, Sendable {
    case inactive, active, paused, complete, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "INACTIVE": self = .inactive
        case "ACTIVE": self = .active
        case "PAUSED": self = .paused
        case "COMPLETE": self = .complete
        default: self = .unknown
        }
    }
}

/// The phased release of a version, as the documentation describes it (never seen on the real account): the unit of
/// `totalPauseDuration` is supposed to be seconds.
nonisolated struct AppStorePhasedRelease: Codable, Sendable, Equatable {
    var id: String?
    var state: AppStorePhasedReleaseState
    var startDate: Date?
    /// 1 to 7 while the release runs.
    var currentDayNumber: Int?
    /// In seconds, supposed.
    var totalPauseDuration: TimeInterval?
}

/// A version of an app on the App Store. Apple dates none of the review's steps: `createdDate` is the creation of the version.
nonisolated struct AppStoreVersion: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var versionString: String
    var platform: String?
    var state: AppStoreVersionState
    var releaseType: AppStoreReleaseType
    var earliestReleaseDate: Date?
    var createdDate: Date?
    /// The number of the build included in the version; nil while the version has none.
    var buildNumber: String?
    var phasedRelease: AppStorePhasedRelease?
}

/// `state` of a review submission. `COMPLETE` and `READY_FOR_REVIEW` were seen on a real account; `UNRESOLVED_ISSUES` never was.
nonisolated enum ReviewSubmissionState: String, Codable, Sendable {
    case readyForReview, waitingForReview, inReview, unresolvedIssues, canceling, completing, complete, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "READY_FOR_REVIEW": self = .readyForReview
        case "WAITING_FOR_REVIEW": self = .waitingForReview
        case "IN_REVIEW": self = .inReview
        case "UNRESOLVED_ISSUES": self = .unresolvedIssues
        case "CANCELING": self = .canceling
        case "COMPLETING": self = .completing
        case "COMPLETE": self = .complete
        default: self = .unknown
        }
    }
}

/// `state` of an item of a submission. `APPROVED`, `REMOVED` and `READY_FOR_REVIEW` were seen on a real account.
nonisolated enum ReviewSubmissionItemState: String, Codable, Sendable {
    case readyForReview, accepted, approved, rejected, removed, unknown

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    init(apple value: String?) {
        switch value {
        case "READY_FOR_REVIEW": self = .readyForReview
        case "ACCEPTED": self = .accepted
        case "APPROVED": self = .approved
        case "REJECTED": self = .rejected
        case "REMOVED": self = .removed
        default: self = .unknown
        }
    }
}

/// What an item of a submission is. The list of submissions gives an item's state only: its kind comes from the items of one
/// submission (`unnamed` until then). An in-app purchase or a subscription has no relation at all, so it is `other`.
nonisolated enum ReviewSubmissionItemKind: String, Codable, Sendable {
    case version, event, productPage, experiment, other, unnamed

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unnamed
    }
}

nonisolated struct ReviewSubmissionItem: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var state: ReviewSubmissionItemState
    var kind: ReviewSubmissionItemKind = .unnamed
    /// The `referenceName` of an in-app event.
    var eventName: String? = nil
}

/// A submission to the App Review. A refused submission that is sent again stays the same submission, with its `submittedDate`
/// written over; a canceled one stays `COMPLETE` with all its items `REMOVED`.
nonisolated struct ReviewSubmission: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var state: ReviewSubmissionState
    /// Nil until the submission is sent.
    var submittedDate: Date?
    var platform: String?
    /// The version being reviewed, when the submission has one.
    var versionID: String?
    var items: [ReviewSubmissionItem]

    /// `COMPLETE` with every item removed: the submission was canceled or replaced, never refused.
    var wasCanceledOrReplaced: Bool {
        state == .complete && !items.isEmpty && items.allSatisfy { $0.state == .removed }
    }

    var needsItemNames: Bool {
        state != .complete && items.contains { $0.kind == .unnamed }
    }

    /// The kinds a former read of this submission named, for the items the new list does not name.
    func carryingNames(from previous: ReviewSubmission?) -> ReviewSubmission {
        guard let previous else { return self }
        var copy = self
        copy.items = items.map { item in
            guard item.kind == .unnamed, let known = previous.items.first(where: { $0.id == item.id }), known.kind != .unnamed else { return item }
            var named = item
            named.kind = known.kind
            named.eventName = known.eventName
            return named
        }
        return copy
    }

    /// The items an `items` read named, with the states of that read.
    func naming(_ named: [ReviewSubmissionItem]) -> ReviewSubmission {
        var copy = self
        copy.items = named
        return copy
    }
}

// MARK: - Decoding

nonisolated struct AppStoreVersionAttributes: Decodable, Sendable {
    let platform: String?
    let versionString: String?
    let appVersionState: String?
    let releaseType: String?
    let earliestReleaseDate: Tolerant<Date>?
    let createdDate: Tolerant<Date>?
}

nonisolated struct ReviewSubmissionAttributes: Decodable, Sendable {
    let platform: String?
    let state: String?
    let submittedDate: Tolerant<Date>?
}

nonisolated struct ReviewSubmissionItemAttributes: Decodable, Sendable {
    let state: String?
}

nonisolated extension JSONAPIDocument where Attributes == AppStoreVersionAttributes {
    /// The versions as Apple lists them, newest first, with the build number and the phased release when they were included.
    var appStoreVersions: [AppStoreVersion] {
        data.map { resource in
            let attributes = resource.attributes
            let build = includedResource(for: resource.relationship("build"))?.attributes
            let phasedIdentifier = resource.relationship("appStoreVersionPhasedRelease")
            let phased = includedResource(for: phasedIdentifier)?.attributes
            return AppStoreVersion(
                id: resource.id, versionString: attributes?.versionString ?? "", platform: attributes?.platform,
                state: AppStoreVersionState(apple: attributes?.appVersionState), releaseType: AppStoreReleaseType(apple: attributes?.releaseType),
                earliestReleaseDate: attributes?.earliestReleaseDate?.value, createdDate: attributes?.createdDate?.value,
                buildNumber: build?.version,
                phasedRelease: phasedIdentifier.map { identifier in
                    AppStorePhasedRelease(
                        id: identifier.id, state: AppStorePhasedReleaseState(apple: phased?.phasedReleaseState), startDate: phased?.startDate?.value,
                        currentDayNumber: phased?.currentDayNumber?.value, totalPauseDuration: phased?.totalPauseDuration?.value
                    )
                }
            )
        }
    }
}

nonisolated extension JSONAPIDocument where Attributes == ReviewSubmissionAttributes {
    /// The submissions with the state of each item; the kind of an item is not in this answer.
    var reviewSubmissions: [ReviewSubmission] {
        data.map { resource in
            ReviewSubmission(
                id: resource.id, state: ReviewSubmissionState(apple: resource.attributes?.state),
                submittedDate: resource.attributes?.submittedDate?.value, platform: resource.attributes?.platform,
                versionID: resource.relationship("appStoreVersionForReview")?.id,
                items: resource.relationships("items").map { identifier in
                    ReviewSubmissionItem(
                        id: identifier.id, state: ReviewSubmissionItemState(apple: includedResource(for: identifier)?.attributes?.state)
                    )
                }
            )
        }
    }
}

nonisolated extension JSONAPIDocument where Attributes == ReviewSubmissionItemAttributes {
    /// The items of one submission, each named by the relation it has.
    var reviewSubmissionItems: [ReviewSubmissionItem] {
        data.map { resource in
            var item = ReviewSubmissionItem(id: resource.id, state: ReviewSubmissionItemState(apple: resource.attributes?.state), kind: .other)
            if resource.relationship("appStoreVersion") != nil {
                item.kind = .version
            } else if let event = resource.relationship("appEvent") {
                item.kind = .event
                item.eventName = includedResource(for: event)?.attributes?.referenceName
            } else if resource.relationship("appCustomProductPageVersion") != nil {
                item.kind = .productPage
            } else if resource.relationship("appStoreVersionExperiment") != nil {
                item.kind = .experiment
            }
            return item
        }
    }
}
