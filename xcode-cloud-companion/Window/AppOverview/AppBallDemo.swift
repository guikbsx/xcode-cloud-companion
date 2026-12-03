#if DEBUG
import Foundation

/// Readings of the App Store made by hand, for `XCC_APP_STORE=calm|busy|slow|young` in a Debug build: the page of every app shows
/// one of them instead of what the store read, and the store reads nothing. Built from `now`, so each looks the same any day.
nonisolated enum AppBallDemo {
    enum Mode: String, CaseIterable, Sendable {
        /// Nothing for the developer; a review in its norm, an event waiting, a phased release at day 5.
        case calm
        /// A refusal and a version ready to publish for the developer; a paused phased release at Apple.
        case busy
        /// A review that has lasted longer than any of the last six.
        case slow
        /// A review in progress with fewer than three past measures.
        case young
        /// Six trips through the review, one refused and one in progress (the history of reviews).
        case history
        /// Two trips only, none in progress.
        case historyYoung
        /// Trips seen in part: a submission seen only when finished, a review without its wait, a canceled one.
        case historyPartial
    }

    static var mode: Mode? {
        ProcessInfo.processInfo.environment["XCC_APP_STORE"].flatMap(Mode.init(rawValue:))
    }

    /// The reading to show instead of the real one, nil without the environment variable.
    static func reading(now: Date) -> AppStoreAppReading? {
        mode.map { reading($0, now: now) }
    }

    static func reading(_ mode: Mode, appID: String = "demo", now: Date) -> AppStoreAppReading {
        let hour: TimeInterval = 3600
        func version(
            _ id: String, _ name: String, build: String?, _ state: AppStoreVersionState, platform: String = "IOS", release: AppStoreReleaseType = .manual,
            phased: AppStorePhasedRelease? = nil
        ) -> AppStoreVersion {
            AppStoreVersion(
                id: id, versionString: name, platform: platform, state: state, releaseType: release, earliestReleaseDate: nil,
                createdDate: now.addingTimeInterval(-9 * 24 * hour), buildNumber: build, phasedRelease: phased
            )
        }
        func item(_ id: String, _ kind: ReviewSubmissionItemKind, name: String? = nil) -> ReviewSubmissionItem {
            ReviewSubmissionItem(id: id, state: .readyForReview, kind: kind, eventName: name)
        }
        switch mode {
        case .history, .historyYoung, .historyPartial: return historyReading(mode, appID: appID, now: now)
        default: break
        }
        var cycles = pastCycles(count: mode == .young ? 2 : 6, now: now)
        var versions: [AppStoreVersion] = []
        var submissions: [ReviewSubmission] = []
        var observations: [String: AppStoreObservation] = [:]

        switch mode {
        case .calm, .slow, .young:
            let reviewStart = now.addingTimeInterval(mode == .slow ? -3.67 * hour : -1.25 * hour)
            let submitted = now.addingTimeInterval(-16.5 * hour)
            versions = [version("v14", "1.4", build: "412", .inReview)]
            submissions = [ReviewSubmission(
                id: "s1", state: .inReview, submittedDate: submitted, platform: "IOS", versionID: "v14", items: [item("i1", .version)]
            )]
            observations["v14"] = AppStoreObservation(waitingSeenAt: submitted.addingTimeInterval(300), inReviewSeenAt: reviewStart)
            cycles.append(AppStoreReviewCycle(
                id: "open", versionID: "v14", submissionID: "s1", submittedDate: submitted, waitingSeenAt: submitted.addingTimeInterval(300), inReviewSeenAt: reviewStart
            ))
            if mode == .calm {
                versions += [
                    version("v132", "1.3.2", build: "398", .readyForDistribution, release: .afterApproval, phased: AppStorePhasedRelease(
                        id: "p1", state: .active, startDate: now.addingTimeInterval(-4 * 24 * hour), currentDayNumber: 5, totalPauseDuration: 0
                    )),
                    version("v131", "1.3.1", build: "391", .readyForDistribution, release: .afterApproval),
                ]
                submissions.append(ReviewSubmission(
                    id: "s2", state: .waitingForReview, submittedDate: submitted, platform: "IOS", versionID: nil,
                    items: [item("i2", .event, name: "Défi de décembre")]
                ))
            }
        case .history, .historyYoung, .historyPartial:
            break
        case .busy:
            versions = [
                version("v14", "1.4", build: "412", .pendingDeveloperRelease),
                version("v132", "1.3.2", build: "398", .readyForDistribution, release: .afterApproval, phased: AppStorePhasedRelease(
                    id: "p1", state: .paused, startDate: now.addingTimeInterval(-4 * 24 * hour), currentDayNumber: 5, totalPauseDuration: 3600
                )),
                version("m131", "1.3.1", build: "399", .rejected, platform: "MAC_OS"),
            ]
            observations["v14"] = AppStoreObservation(approvedSeenAt: now.addingTimeInterval(-26 * hour))
            observations["m131"] = AppStoreObservation(rejectedSeenAt: now.addingTimeInterval(-50 * hour))
        }
        return AppStoreAppReading(
            appID: appID, versions: versions, submissions: submissions, readAt: now, observations: observations, cycles: cycles
        )
    }

    private static func historyReading(_ mode: Mode, appID: String, now: Date) -> AppStoreAppReading {
        let hour: TimeInterval = 3600
        let names = ["1.2.0", "1.2.1", "1.3.0", "1.3.1", "1.3.2"]
        func version(_ index: Int, _ state: AppStoreVersionState) -> AppStoreVersion {
            AppStoreVersion(
                id: "old-\(index)", versionString: names[index], platform: "IOS", state: state, releaseType: .manual, earliestReleaseDate: nil,
                createdDate: now.addingTimeInterval(-Double(12 - index) * 86_400), buildNumber: nil, phasedRelease: nil
            )
        }
        var past = pastCycles(count: 5, now: now)
        var versions = (0..<5).map { version($0, .readyForDistribution) }.reversed().map { $0 }
        var submissions: [ReviewSubmission] = []
        var cycles: [AppStoreReviewCycle] = []

        switch mode {
        case .history:
            past[3].outcome = .rejected
            versions = versions.map { $0.id == "old-3" ? version(3, .rejected) : $0 }
            cycles = past
            let submitted = now.addingTimeInterval(-6.75 * hour)
            let started = now.addingTimeInterval(-0.75 * hour)
            versions.insert(AppStoreVersion(
                id: "v14", versionString: "1.4", platform: "IOS", state: .inReview, releaseType: .manual, earliestReleaseDate: nil,
                createdDate: now.addingTimeInterval(-2 * 86_400), buildNumber: "412", phasedRelease: nil
            ), at: 0)
            submissions = [ReviewSubmission(id: "s1", state: .inReview, submittedDate: submitted, platform: "IOS", versionID: "v14", items: [])]
            cycles.append(AppStoreReviewCycle(
                id: "open", versionID: "v14", submissionID: "s1", submittedDate: submitted, waitingSeenAt: submitted, inReviewSeenAt: started
            ))
        case .historyYoung:
            cycles = Array(past.prefix(2))
            versions = versions.filter { ["old-0", "old-1"].contains($0.id) }
        default:
            let approved = ReviewSubmissionItem(id: "i1", state: .approved, kind: .version)
            let removed = ReviewSubmissionItem(id: "i2", state: .removed, kind: .version)
            submissions = [
                ReviewSubmission(id: "sp1", state: .complete, submittedDate: now.addingTimeInterval(-20 * 86_400), platform: "IOS", versionID: "old-0", items: [approved]),
                ReviewSubmission(id: "sp2", state: .complete, submittedDate: now.addingTimeInterval(-5 * 86_400), platform: "IOS", versionID: "old-4", items: [removed]),
            ]
            var noWait = past[1]
            noWait.inReviewSeenAt = nil
            var noSubmission = past[2]
            noSubmission.submittedDate = nil
            let canceled = AppStoreReviewCycle(
                id: "canceled", versionID: "old-4", submissionID: "sp2", submittedDate: now.addingTimeInterval(-5 * 86_400),
                waitingSeenAt: now.addingTimeInterval(-5 * 86_400)
            )
            cycles = [noWait, noSubmission, past[3], canceled]
        }
        return AppStoreAppReading(appID: appID, versions: versions, submissions: submissions, readAt: now, observations: [:], cycles: cycles)
    }

    /// Past trips through the review, newest last: waits of 4 to 8 hours (median 6) and reviews of 40 minutes to 3 hours (median 1 h 30).
    private static func pastCycles(count: Int, now: Date) -> [AppStoreReviewCycle] {
        let waits: [TimeInterval] = [4, 5, 6, 6, 7, 8].map { $0 * 3600 }
        let reviews: [TimeInterval] = [40, 70, 90, 90, 120, 180].map { $0 * 60 }
        return (0..<count).map { index in
            let end = now.addingTimeInterval(-Double(10 - index) * 86_400)
            let start = end.addingTimeInterval(-reviews[index])
            let submitted = start.addingTimeInterval(-waits[index])
            return AppStoreReviewCycle(
                id: "past-\(index)", versionID: "old-\(index)", submissionID: nil, submittedDate: submitted, waitingSeenAt: submitted,
                inReviewSeenAt: start, endSeenAt: end, outcome: .approved
            )
        }
    }
}
#endif
