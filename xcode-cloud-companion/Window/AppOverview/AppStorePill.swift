import Foundation

/// The pill beside an app's name that says where its newest version stands at Apple: “App Store: 1.4 in review”. It names the most
/// recent version that is moving through the review (waiting, in review, approved, rejected); a version already live, or one with no
/// step of its own, says nothing.
nonisolated enum AppStorePill {
    static func text(reading: AppStoreAppReading?) -> String? {
        guard let reading else { return nil }
        for version in reading.versions {
            guard let phase = AppStoreReviewPhase.of(version, submissions: reading.submissions), phase != .live else { continue }
            return text(phase, version: version.versionString)
        }
        return nil
    }

    static func text(_ phase: AppStoreReviewPhase, version: String) -> String? {
        switch phase {
        case .waiting:
            String(localized: "App Store: \(version) waiting for review", comment: "Pill beside an app's name: its newest version waits for Apple's review; the placeholder is a version such as “1.4”")
        case .inReview:
            String(localized: "App Store: \(version) in review", comment: "Pill beside an app's name: its newest version is being reviewed by Apple; the placeholder is a version such as “1.4”")
        case .approved:
            String(localized: "App Store: \(version) approved", comment: "Pill beside an app's name: Apple approved its newest version; the placeholder is a version such as “1.4”")
        case .rejected:
            String(localized: "App Store: \(version) rejected", comment: "Pill beside an app's name: Apple rejected its newest version; the placeholder is a version such as “1.4”")
        case .live:
            nil
        }
    }
}
