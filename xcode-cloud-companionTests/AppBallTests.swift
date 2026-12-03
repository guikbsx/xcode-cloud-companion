import Foundation
import Testing
@testable import XcodeCloudCompanion

/// 19 November 2026, 10:20 UTC.
private let now = Date(timeIntervalSince1970: 1_795_083_600)
private let hour: TimeInterval = 3600

private let locale = Locale(identifier: "en_US")
private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

/// The clock's AM and PM come after a narrow no-break space.
private func n(_ text: String?) -> String? {
    text?.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
}

private func make(
    _ reading: AppStoreAppReading?, isReading: Bool = false, isForbidden: Bool = false, watch: AppBallModel.Watch? = nil
) -> AppBallModel {
    AppBallModel.make(reading: reading, isReading: isReading, isForbidden: isForbidden, watch: watch, now: now, locale: locale, calendar: calendar)
}

private func demo(_ mode: AppBallDemo.Mode) -> AppBallModel {
    make(AppBallDemo.reading(mode, now: now))
}

private func version(
    _ id: String, _ name: String, _ state: AppStoreVersionState, platform: String = "IOS", build: String? = nil, release: AppStoreReleaseType = .manual,
    phased: AppStorePhasedRelease? = nil
) -> AppStoreVersion {
    AppStoreVersion(
        id: id, versionString: name, platform: platform, state: state, releaseType: release, earliestReleaseDate: nil, createdDate: now.addingTimeInterval(-9 * 24 * hour),
        buildNumber: build, phasedRelease: phased
    )
}

private func reading(
    _ versions: [AppStoreVersion], submissions: [ReviewSubmission] = [], observations: [String: AppStoreObservation] = [:], cycles: [AppStoreReviewCycle] = []
) -> AppStoreAppReading {
    AppStoreAppReading(appID: "1", versions: versions, submissions: submissions, readAt: now, observations: observations, cycles: cycles)
}

private func waitingSubmission(_ id: String, version: String? = nil, items: [ReviewSubmissionItem]) -> ReviewSubmission {
    ReviewSubmission(id: id, state: .waitingForReview, submittedDate: now.addingTimeInterval(-5 * hour), platform: "IOS", versionID: version, items: items)
}

struct AppBallContentTests {
    @Test func noAppIDOrNothingReadMeansNoBlock() {
        #expect(make(nil).content == .hidden)
        #expect(make(reading([])).content == .hidden, "an app that was never published")
    }

    @Test func theFirstReadingWithoutACacheIsASkeleton() {
        let model = make(nil, isReading: true)

        #expect(model.content == .loading && !model.forYou.isEmpty && !model.atApple.isEmpty, "a board of typical length stands in")
        #expect(make(reading([version("v", "1.0", .readyForDistribution)]), isReading: true).content == .board, "a cached reading is shown while it is renewed")
    }

    @Test func aKeyThatCannotReadTheAppStoreSaysSoWithoutColumns() {
        let model = make(AppBallDemo.reading(.calm, now: now), isForbidden: true)

        #expect(model.content == .forbidden && model.isForbidden && !model.hasColumns)
    }

    @Test func aReadingWithNothingMovingIsTheTitleAlone() {
        let model = make(reading([version("v", "1.0", .readyForDistribution, release: .afterApproval)]))

        #expect(model.title.text == "Nothing is waiting for you or at Apple.")
        #expect(model.title.parts.allSatisfy { !$0.isEmphasized })
        #expect(!model.hasColumns && model.reassurance == nil)
    }
}

struct AppBallCalmDayTests {
    @Test func appleHoldsThreeThingsAndNothingWaitsForTheDeveloper() throws {
        let model = demo(.calm)

        #expect(model.title.text == "Nothing is waiting for you. Apple has 3 things in hand.")
        #expect(model.title.parts.first { $0.isEmphasized }?.text == "3 things")
        #expect(model.title.tone == .neutral)
        #expect(model.forYou.isEmpty)
        #expect(model.atApple.map(\.glyph) == [.phased, .event, .inReview], "what has lasted longest first")
    }

    @Test func theEmptyColumnSaysSoAndNamesTheNextThingToDo() throws {
        let reassurance = try #require(demo(.calm).reassurance)

        #expect(reassurance.text == "Nothing to do.")
        #expect(reassurance.next == "The next thing for you: publish 1.4, it is set to manual release.")
    }

    @Test func aVersionReleasedAfterApprovalHasNoNextThing() {
        let model = make(reading([version("v", "1.4", .waitingForReview, release: .afterApproval)]))

        #expect(model.reassurance?.next == nil && model.reassurance?.text == "Nothing to do.")
    }

    @Test func theReviewInProgressGivesItsProofItsProbableEndAndItsBar() throws {
        let row = try #require(demo(.calm).atApple.first { $0.glyph == .inReview })

        #expect(row.conclusion == "1.4 (412) is in review.")
        #expect(n(row.proof) == "Sent yesterday 5:50 PM, in review since 9:05 AM (seen by Cumulus).")
        #expect(n(row.trailing)?.hasPrefix("end ~10:35") == true, "9:05 plus the median of 1 h 30")
        let meter = try #require(row.meter)
        #expect(meter.shortest == "40 min" && meter.longest == "3 hr" && !meter.isBeyond)
        #expect(n(meter.caption)?.hasPrefix("your last 6 reviews") == true && n(meter.caption)?.contains("1 hr, 15 min") == true)
        #expect(meter.marker > meter.barStart && meter.marker < meter.barEnd)
        #expect(row.comparison == "Usually ~1 hr, 30 min of review; this one is within the norm.")
        #expect(row.spoken.contains("Estimated end around 10:35"))
    }

    @Test func aPhasedReleaseSaysWhereItIsAndWhenItReachesEveryone() throws {
        let row = try #require(demo(.calm).atApple.first { $0.glyph == .phased })

        #expect(row.conclusion == "1.3.2 is reaching 20% of users.")
        #expect(n(row.proof) == "Phased release, day 5 of 7 · started Nov 15")
        #expect(n(row.trailing) == "100% by Nov 22")
        #expect(row.steps == AppBallModel.Steps(day: 5, isPaused: false))
    }

    @Test func anEventWaitingInASubmissionIsNamed() throws {
        let row = try #require(demo(.calm).atApple.first { $0.glyph == .event })

        #expect(row.conclusion == "In-app event “Défi de décembre” is waiting for review.")
        #expect(n(row.proof) == "Submitted yesterday 5:50 PM.")
    }
}

struct AppBallBusyDayTests {
    @Test func aRefusalAndAVersionToPublishWaitForTheDeveloper() throws {
        let model = demo(.busy)

        #expect(model.title.text == "2 things need you.")
        #expect(model.title.tone == .alert, "a refusal makes the title red")
        #expect(model.forYou.map(\.glyph) == [.rejected, .ready], "the refusal is two days old, the approval one")
        let refused = model.forYou[0]
        #expect(refused.conclusion == "1.3.1 was rejected.")
        #expect(refused.action == .openAppStoreConnect)
        #expect(n(refused.proof) == "Rejected Nov 17 8:20 AM (seen by Cumulus).")
        let ready = model.forYou[1]
        #expect(ready.conclusion == "1.4 is ready to publish." && ready.action == nil)
        #expect(n(ready.proof) == "Approved yesterday 8:20 AM (seen by Cumulus).")
        #expect(model.reassurance == nil)
    }

    @Test func aPausedPhasedReleaseHasNoArrivalDate() throws {
        let row = try #require(demo(.busy).atApple.first)

        #expect(row.glyph == .phased && row.tone == .warning)
        #expect(row.conclusion == "The 1.3.2 phased release is paused.")
        #expect(n(row.proof) == "Paused at day 5 of 7 (20%) · started Nov 15")
        #expect(n(row.trailing) == nil)
        #expect(row.steps == AppBallModel.Steps(day: 5, isPaused: true))
    }

    @Test func aRefusalNeverGivesAReason() {
        let words = demo(.busy).forYou.flatMap { [$0.conclusion, $0.proof ?? ""] }.joined(separator: " ").lowercased()

        #expect(!words.contains("guideline") && !words.contains("because"))
    }

    @Test func aRefusalThatAnewerVersionReplacedIsOldNews() {
        let model = make(reading([version("new", "1.4", .waitingForReview), version("old", "1.3.1", .rejected)]))

        #expect(model.forYou.isEmpty)
    }

    @Test func aRefusalOnAnotherPlatformIsStillShown() {
        let model = make(reading([version("ios", "1.4", .waitingForReview), version("mac", "1.3.1", .metadataRejected, platform: "MAC_OS")]))

        #expect(model.forYou.map(\.conclusion) == ["1.3.1 was rejected."])
    }

    @Test func unresolvedIssuesRefuseAVersionWhateverItsState() {
        let submission = ReviewSubmission(id: "s", state: .unresolvedIssues, submittedDate: nil, platform: "IOS", versionID: "v", items: [])
        let model = make(reading([version("v", "1.4", .inReview)], submissions: [submission]))

        #expect(model.forYou.map(\.glyph) == [.rejected] && model.atApple.isEmpty)
    }

    @Test func aRefusalCumulusDidNotSeeStillShowsWithoutATime() throws {
        let row = try #require(make(reading([version("v", "1.4", .rejected)])).forYou.first)

        #expect(n(row.proof) == nil && row.since == nil)
    }

    @Test func aVersionInPreparationIsNotSentOnlyWhenItHasABuild() throws {
        let with = make(reading([version("v", "1.5", .prepareForSubmission, build: "413")]))
        let without = make(reading([version("v", "1.5", .prepareForSubmission), version("o", "1.4", .readyForDistribution)]))

        let row = try #require(with.forYou.first)
        #expect(row.conclusion == "1.5 has not been sent for review yet." && row.proof == "Build 413 is attached.")
        #expect(without.forYou.isEmpty)
    }
}

struct AppBallWaitingTests {
    @Test func aLongerThanUsualReviewLosesItsEndAndSaysSo() throws {
        let row = try #require(demo(.slow).atApple.first)

        #expect(n(row.trailing) == "for 3 hr, 40 min", "no probable end once the median has gone by")
        let meter = try #require(row.meter)
        #expect(meter.isBeyond && meter.marker > meter.barEnd)
        #expect(n(row.proof)?.hasSuffix("Longer than usual (~1 hr, 30 min).") == true)
        #expect(row.comparison?.contains("already run 2.4× longer") == true)
    }

    @Test func underThreeMeasuresThereIsNoEndAndNoBar() throws {
        let row = try #require(demo(.young).atApple.first)

        #expect(row.meter == nil && row.comparison == nil)
        #expect(n(row.trailing) == "for 1 hr, 15 min")
        #expect(n(row.proof)?.contains("Longer") == false)
    }

    @Test func aVersionWaitingForReviewUsesTheUsualWait() throws {
        var cycles: [AppStoreReviewCycle] = []
        for index in 0..<4 {
            let started = now.addingTimeInterval(-Double(20 - index) * 86_400)
            cycles.append(AppStoreReviewCycle(
                id: "c\(index)", versionID: "o\(index)", submittedDate: started.addingTimeInterval(-6 * hour), inReviewSeenAt: started,
                endSeenAt: started.addingTimeInterval(hour), outcome: .approved
            ))
        }
        let submission = ReviewSubmission(id: "s", state: .waitingForReview, submittedDate: now.addingTimeInterval(-2 * hour), platform: "IOS", versionID: "v", items: [])
        let model = make(reading([version("v", "1.4", .waitingForReview, build: "412")], submissions: [submission], cycles: cycles))

        let row = try #require(model.atApple.first)
        #expect(row.conclusion == "1.4 (412) is waiting for review.")
        #expect(n(row.proof) == "Sent 8:20 AM.")
        #expect(n(row.trailing)?.hasPrefix("end ~2:20") == true, "sent 8:20 plus a usual wait of 6 hours")
        #expect(row.meter?.caption.hasPrefix("your last 4 waits") == true)
        #expect(row.comparison == nil)
    }

    @Test func aVersionSeenInReviewWithoutItsStartHasNoTime() throws {
        let submission = ReviewSubmission(id: "s", state: .inReview, submittedDate: now.addingTimeInterval(-9 * hour), platform: "IOS", versionID: "v", items: [])
        let row = try #require(make(reading([version("v", "1.4", .inReview)], submissions: [submission])).atApple.first)

        #expect(n(row.proof) == "Sent 1:20 AM." && row.trailing == nil && row.meter == nil)
    }

    @Test func anApprovedVersionOnItsWayToTheStoreIsAtApple() throws {
        let seen = AppStoreObservation(approvedSeenAt: now.addingTimeInterval(-hour))
        let model = make(reading([version("v", "1.4", .processingForDistribution, build: "412")], observations: ["v": seen]))

        let row = try #require(model.atApple.first)
        #expect(row.conclusion == "1.4 (412) is being processed for the App Store." && n(row.proof) == "Approved 9:20 AM (seen by Cumulus).")
        #expect(model.forYou.isEmpty)
    }
}

struct AppBallItemsTests {
    private func item(_ id: String, _ kind: ReviewSubmissionItemKind, name: String? = nil, state: ReviewSubmissionItemState = .readyForReview) -> ReviewSubmissionItem {
        ReviewSubmissionItem(id: id, state: state, kind: kind, eventName: name)
    }

    @Test func anInAppPurchaseHasNoNameSoItsLineCountsOthers() throws {
        let submission = waitingSubmission("s", items: [item("a", .other), item("b", .other), item("c", .other)])
        let rows = make(reading([version("v", "1.0", .readyForDistribution)], submissions: [submission])).atApple

        #expect(rows.map(\.conclusion) == ["3 other items are waiting for review."])
        let one = make(reading([version("v", "1.0", .readyForDistribution)], submissions: [waitingSubmission("s", items: [item("a", .other)])])).atApple
        #expect(one.map(\.conclusion) == ["1 other item is waiting for review."])
    }

    @Test func productPagesAndTestsAreNamedByTheirType() {
        let submission = waitingSubmission("s", items: [item("a", .productPage), item("b", .experiment)])
        let model = make(reading([version("v", "1.0", .readyForDistribution)], submissions: [submission]))

        #expect(model.atApple.map(\.conclusion) == ["A custom product page is waiting for review.", "A product page test is waiting for review."])
    }

    @Test func theVersionOfASubmissionIsNotListedTwice() {
        let submission = waitingSubmission("s", version: "v", items: [item("a", .version), item("b", .unnamed)])
        let model = make(reading([version("v", "1.4", .waitingForReview)], submissions: [submission]))

        #expect(model.atApple.map(\.glyph) == [.waiting], "the unnamed item is not guessed at")
    }

    @Test func removedAndApprovedItemsAreNotWaiting() {
        let submission = waitingSubmission("s", items: [item("a", .productPage, state: .removed), item("b", .event, name: "X", state: .approved)])

        #expect(make(reading([version("v", "1.0", .readyForDistribution)], submissions: [submission])).atApple.isEmpty)
    }

    @Test func anItemSentWithAVersionSaysSo() throws {
        let submission = waitingSubmission("s", version: "v", items: [item("a", .event, name: "Défi")])
        let model = make(reading([version("v", "1.4", .prepareForSubmission)], submissions: [submission]))

        #expect(model.atApple.first?.proof == "Sent with 1.4.")
    }

    @Test func anEventWithoutItsNameCountsAsOther() {
        let submission = waitingSubmission("s", items: [item("a", .event)])

        #expect(make(reading([version("v", "1.0", .readyForDistribution)], submissions: [submission])).atApple.map(\.conclusion) == ["1 other item is waiting for review."])
    }
}

struct AppBallColumnsTests {
    @Test func aColumnKeepsFiveLinesThenCountsTheOthers() {
        let events = (0..<7).map { ReviewSubmissionItem(id: "e\($0)", state: .readyForReview, kind: .event, eventName: "Event \($0)") }
        let model = make(reading([version("v", "1.0", .readyForDistribution)], submissions: [waitingSubmission("s", items: events)]))

        #expect(model.atApple.count == 5 && model.atAppleMore == 2)
        #expect(model.title.text == "Nothing is waiting for you. Apple has 7 things in hand.", "the title counts them all")
    }

    @Test func theLongestLastingComesFirstAndWhatHasNoStartComesLast() {
        let old = ReviewSubmission(id: "a", state: .waitingForReview, submittedDate: now.addingTimeInterval(-30 * hour), platform: "IOS", versionID: nil, items: [ReviewSubmissionItem(id: "i1", state: .readyForReview, kind: .productPage)])
        let new = ReviewSubmission(id: "b", state: .waitingForReview, submittedDate: now.addingTimeInterval(-2 * hour), platform: "IOS", versionID: nil, items: [ReviewSubmissionItem(id: "i2", state: .readyForReview, kind: .experiment)])
        let undated = ReviewSubmission(id: "c", state: .waitingForReview, submittedDate: nil, platform: "IOS", versionID: nil, items: [ReviewSubmissionItem(id: "i3", state: .readyForReview, kind: .event, eventName: "E")])
        let model = make(reading([version("v", "1.0", .readyForDistribution)], submissions: [undated, new, old]))

        #expect(model.atApple.map(\.id) == ["item-i1", "item-i2", "item-i3"])
    }

    @Test func oneThingSaysThingNotThings() {
        let model = make(reading([version("v", "1.4", .pendingDeveloperRelease)]))

        #expect(model.title.text == "1 thing needs you.")
    }

    @Test func theTitleOfAWaitingDayStaysRedOnlyForARefusal() {
        #expect(demo(.busy).title.tone == .alert)
        #expect(make(reading([version("v", "1.4", .pendingDeveloperRelease)])).title.tone == .active)
    }
}

struct AppBallWatchTests {
    private func watch(rating: Double, isNew: Bool = true) -> AppBallModel.Watch {
        AppBallModel.Watch(id: "topic-sync", topic: "iCloud sync", reviewCount: 7, averageRating: rating, isNewSinceLastVersion: isNew)
    }

    @Test func aNewLowRatedTopicGetsALine() throws {
        let line = try #require(make(AppBallDemo.reading(.calm, now: now), watch: watch(rating: 2.4)).watchLine)

        #expect(line.id == "topic-sync")
        #expect(line.text == "Worth watching: a new topic in the reviews, “iCloud sync” (7 reviews, 2.4 out of 5 on average).")
    }

    @Test func aGoodRatedOrOldTopicGetsNone() {
        let reading = AppBallDemo.reading(.calm, now: now)

        #expect(make(reading, watch: watch(rating: 3.5)).watchLine == nil)
        #expect(make(reading, watch: watch(rating: 2, isNew: false)).watchLine == nil)
        #expect(make(reading, watch: watch(rating: 3)).watchLine != nil, "three or less")
        #expect(make(reading).watchLine == nil, "without the topics there is no line")
    }
}

struct AppBallLinksAndRulesTests {
    @Test func theDistributionPageIsUnderTheTeamAndRejectsOddIdentifiers() {
        #expect(AppStoreConnectLinks.distribution(appID: "123", teamID: "ABC-1").absoluteString == "https://appstoreconnect.apple.com/teams/abc-1/apps/123/distribution")
        #expect(AppStoreConnectLinks.distribution(appID: "123", teamID: nil).absoluteString == "https://appstoreconnect.apple.com/apps/123/distribution")
        #expect(AppStoreConnectLinks.distribution(appID: "1/../2", teamID: "T") == AppStoreConnectLinks.home)
        #expect(AppStoreConnectLinks.distribution(appID: nil, teamID: "T") == AppStoreConnectLinks.home)
    }

    @Test func theSkeletonLastsOnlyForAFirstReading() {
        #expect(SkeletonRules.appBall(hasReading: false, isReading: true))
        #expect(!SkeletonRules.appBall(hasReading: true, isReading: true), "a cache is shown while it is renewed")
        #expect(!SkeletonRules.appBall(hasReading: false, isReading: false), "a reading that ended with nothing leaves no skeleton")
    }
}
