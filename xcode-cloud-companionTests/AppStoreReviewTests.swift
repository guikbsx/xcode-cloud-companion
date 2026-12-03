import Foundation
import Synchronization
import Testing
@testable import XcodeCloudCompanion

/// 19 November 2026, 22:00 UTC.
private let now = Date(timeIntervalSince1970: 1_795_125_600)

private func iso(_ string: String) -> Date {
    (try? Date.ISO8601FormatStyle().parse(string)) ?? .distantPast
}

private func versions(_ fixture: String) throws -> [AppStoreVersion] {
    try JSONDecoder.appStoreConnect.decode(JSONAPIDocument<AppStoreVersionAttributes>.self, from: Fixture.data(fixture)).appStoreVersions
}

private func submissions(_ fixture: String) throws -> [ReviewSubmission] {
    try JSONDecoder.appStoreConnect.decode(JSONAPIDocument<ReviewSubmissionAttributes>.self, from: Fixture.data(fixture)).reviewSubmissions
}

private func version(_ id: String, _ state: AppStoreVersionState, phased: AppStorePhasedReleaseState? = nil) -> AppStoreVersion {
    AppStoreVersion(
        id: id, versionString: "1.\(id)", platform: "IOS", state: state, releaseType: .manual, earliestReleaseDate: nil, createdDate: nil,
        buildNumber: nil, phasedRelease: phased.map { AppStorePhasedRelease(id: nil, state: $0) }
    )
}

private func submission(_ id: String, _ state: ReviewSubmissionState, version: String?, submitted: Date? = nil) -> ReviewSubmission {
    ReviewSubmission(id: id, state: state, submittedDate: submitted, platform: "IOS", versionID: version, items: [])
}

private func minutes(_ value: Double) -> TimeInterval { value * 60 }

// MARK: - Decoding

struct AppStoreDecodingTests {
    @Test func aReleasedVersionComesWithItsBuildAndNoPhasedRelease() throws {
        let list = try versions("appStoreVersions-released-no-phased-release")

        #expect(list.map(\.versionString) == ["1.6.0", "1.5.0", "1.0"], "newest first, as Apple lists them")
        #expect(list.allSatisfy { $0.state == .readyForDistribution && $0.platform == "IOS" && $0.phasedRelease == nil })
        #expect(list.map(\.buildNumber) == ["414", "389", "149"])
        #expect(list[0].releaseType == .afterApproval && list[0].earliestReleaseDate == nil)
        #expect(list[0].createdDate == iso("2026-10-17T11:15:39Z"), "the offset Apple writes is honoured")
    }

    @Test func aVersionInPreparationMayHaveNoBuild() throws {
        let list = try versions("appStoreVersions-prepare-without-build")

        let only = try #require(list.first)
        #expect(list.count == 1 && only.state == .prepareForSubmission && only.buildNumber == nil && only.phasedRelease == nil)
    }

    @Test func aPagedAnswerKeepsWhatItNamesAndNothingMore() throws {
        let list = try versions("appStoreVersions-paginated")

        #expect(list.map(\.versionString) == ["1.6.0", "1.5.0"])
        #expect(list.allSatisfy { $0.state == .unknown && $0.releaseType == .unknown }, "an attribute Apple left out reads as unknown")
    }

    @Test func aPhasedReleaseIsReadAsTheDocumentationDescribesIt() throws {
        let list = try versions("appStoreVersions-phased-release-assumed")

        let phased = try #require(list[0].phasedRelease)
        #expect(phased.state == .active && phased.currentDayNumber == 3 && phased.totalPauseDuration == 86400)
        #expect(phased.startDate == iso("2026-11-10T08:00:00Z") && list[0].buildNumber == "501")
        #expect(list[1].state == .pendingDeveloperRelease && list[1].releaseType == .scheduled && list[1].earliestReleaseDate == iso("2026-12-01T08:00:00Z"))
    }

    @Test func aValueAppleAddsLaterNeverFailsTheDocument() throws {
        let list = try versions("appStoreVersions-phased-release-assumed")

        let strange = list[2]
        #expect(strange.state == .unknown && strange.releaseType == .unknown && strange.platform == "MAC_OS")
        #expect(strange.earliestReleaseDate == nil, "a date that does not read is nil, not an error")
        #expect(strange.phasedRelease?.state == .unknown)
        #expect(strange.phasedRelease?.startDate == nil && strange.phasedRelease?.currentDayNumber == nil && strange.phasedRelease?.totalPauseDuration == nil)
    }

    @Test func everyDocumentedStateOfAVersionIsKnown() {
        let names = [
            "ACCEPTED", "DEVELOPER_REJECTED", "IN_REVIEW", "INVALID_BINARY", "METADATA_REJECTED", "PENDING_APPLE_RELEASE", "PENDING_DEVELOPER_RELEASE",
            "PREPARE_FOR_SUBMISSION", "PROCESSING_FOR_DISTRIBUTION", "READY_FOR_DISTRIBUTION", "READY_FOR_REVIEW", "REJECTED", "REPLACED_WITH_NEW_VERSION",
            "WAITING_FOR_EXPORT_COMPLIANCE", "WAITING_FOR_REVIEW",
        ]
        #expect(Set(names.map { AppStoreVersionState(apple: $0) }).count == 15 && !names.contains { AppStoreVersionState(apple: $0) == .unknown })
        #expect(AppStoreVersionState(apple: "SOMETHING_NEW") == .unknown && AppStoreVersionState(apple: nil) == .unknown)
    }

    @Test func submissionsKeepTheirItemsStatesAndTheCancellationShowsInThem() throws {
        let list = try submissions("reviewSubmissions-complete-and-removed")

        #expect(list.count == 3 && list.allSatisfy { $0.state == .complete && $0.platform == "IOS" })
        #expect(abs((list[0].submittedDate ?? .distantPast).timeIntervalSince(iso("2026-10-27T12:41:49Z")) - 0.912) < 0.001 && list[0].versionID == "00000000-0000-4000-a000-0000000000a1")
        #expect(list.map(\.items.count) == [1, 3, 1])
        #expect(list[0].items.map(\.state) == [.approved] && list[2].items.map(\.state) == [.removed])
        #expect(list.flatMap(\.items).allSatisfy { $0.kind == .unnamed }, "the list of submissions does not say what an item is")
        #expect(!list[0].wasCanceledOrReplaced && !list[1].wasCanceledOrReplaced && list[2].wasCanceledOrReplaced)
        #expect(list.allSatisfy { !$0.needsItemNames }, "a finished submission is never asked about again")
    }

    @Test func aSubmissionNotSentYetHasNoDateNoPlatformAndNoVersion() throws {
        let only = try #require(try submissions("reviewSubmissions-ready-without-version").first)

        #expect(only.state == .readyForReview && only.submittedDate == nil && only.platform == nil && only.versionID == nil)
        #expect(only.items.map(\.state) == [.readyForReview] && only.needsItemNames)
    }

    @Test func theItemsOfASubmissionAreNamedByTheirRelation() throws {
        let items = try JSONDecoder.appStoreConnect.decode(
            JSONAPIDocument<ReviewSubmissionItemAttributes>.self, from: Fixture.data("reviewSubmissionItems-version-event-and-purchase")
        ).reviewSubmissionItems

        #expect(items.map(\.kind) == [.version, .event, .other], "an in-app purchase has no relation: it is another item")
        #expect(items[1].eventName == "Défi de décembre" && items[0].eventName == nil)
        #expect(items.allSatisfy { $0.state == .approved })
    }

    @Test func anUnknownSubmissionStateAndItemStateReadAsUnknown() throws {
        let body = Data(#"{"data":[{"type":"reviewSubmissions","id":"s","attributes":{"state":"SOMETHING","submittedDate":"oops"},"relationships":{"items":{"data":[{"type":"reviewSubmissionItems","id":"i"}]}}}],"included":[{"type":"reviewSubmissionItems","id":"i","attributes":{"state":"NEW"}}]}"#.utf8)
        let list = try JSONDecoder.appStoreConnect.decode(JSONAPIDocument<ReviewSubmissionAttributes>.self, from: body).reviewSubmissions

        #expect(list.first?.state == .unknown && list.first?.submittedDate == nil && list.first?.items.first?.state == .unknown)
    }

    @Test func theReadingsAskForWhatTheyUseAndNothingElse() {
        let versionsURL = AppStoreConnectEndpoint.appStoreVersions(appID: "42")
        #expect(versionsURL.path() == "/v1/apps/42/appStoreVersions")
        let versionsQuery = URLComponents(url: versionsURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(versionsQuery.first { $0.name == "include" }?.value == "appStoreVersionPhasedRelease,build")
        #expect(versionsQuery.first { $0.name == "limit" }?.value == "10" && versionsQuery.contains { $0.name == "fields[appStoreVersions]" })
        #expect(versionsQuery.first { $0.name == "fields[builds]" }?.value == "version,uploadedDate")

        let submissionsQuery = URLComponents(url: AppStoreConnectEndpoint.reviewSubmissions(appID: "42"), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(submissionsQuery.first { $0.name == "filter[app]" }?.value == "42" && submissionsQuery.first { $0.name == "include" }?.value == "items")
        #expect(submissionsQuery.first { $0.name == "fields[reviewSubmissionItems]" }?.value == "state")

        let itemsURL = AppStoreConnectEndpoint.reviewSubmissionItems(submissionID: "s1")
        #expect(itemsURL.path() == "/v1/reviewSubmissions/s1/items")
        let itemsQuery = URLComponents(url: itemsURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(itemsQuery.first { $0.name == "include" }?.value == "appStoreVersion,appEvent,appCustomProductPageVersion,appStoreVersionExperiment")
        #expect(!itemsQuery.contains { $0.name == "fields[reviewSubmissionItems]" }, "Apple refuses the custom product page there")
    }

    @Test func aSubmissionReadAgainKeepsTheNamesAnEarlierReadGave() {
        let named = ReviewSubmission(
            id: "s", state: .inReview, submittedDate: now, platform: "IOS", versionID: "v",
            items: [ReviewSubmissionItem(id: "i1", state: .readyForReview, kind: .event, eventName: "Event"), ReviewSubmissionItem(id: "i2", state: .readyForReview, kind: .other)]
        )
        var fresh = named
        fresh.items = [ReviewSubmissionItem(id: "i1", state: .accepted), ReviewSubmissionItem(id: "i3", state: .readyForReview)]

        let merged = fresh.carryingNames(from: named)

        #expect(merged.items.map(\.kind) == [.event, .unnamed] && merged.items[0].eventName == "Event" && merged.items[0].state == .accepted)
        #expect(merged.needsItemNames, "a new item is still to be named")
    }
}

// MARK: - Observations

struct AppStoreObservationTests {
    private let appID = "app-1"

    private func read(
        after previous: AppStoreAppReading?, versions: [AppStoreVersion], submissions: [ReviewSubmission] = [], at date: Date
    ) -> AppStoreAppReading {
        AppStoreAppReading.following(previous, appID: appID, versions: versions, submissions: submissions, at: date)
    }

    @Test func theFirstReadOfAVersionNotesNothingWhateverItsState() {
        let first = read(after: nil, versions: [version("a", .inReview), version("b", .readyForDistribution, phased: .complete)], at: now)

        #expect(first.observations.isEmpty && first.cycles.isEmpty)
    }

    @Test func aVersionIsDatedByTheReadThatSawItMoveOnAndOnlyThen() throws {
        let first = read(after: nil, versions: [version("a", .prepareForSubmission)], at: now)
        let sent = submission("s", .waitingForReview, version: "a", submitted: now.addingTimeInterval(-60))
        let waiting = read(after: first, versions: [version("a", .waitingForReview)], submissions: [sent], at: now.addingTimeInterval(minutes(5)))
        let same = read(after: waiting, versions: [version("a", .waitingForReview)], submissions: [sent], at: now.addingTimeInterval(minutes(20)))
        let inReview = read(after: same, versions: [version("a", .inReview)], submissions: [sent], at: now.addingTimeInterval(minutes(40)))
        let approved = read(after: inReview, versions: [version("a", .pendingDeveloperRelease)], at: now.addingTimeInterval(minutes(100)))
        let live = read(after: approved, versions: [version("a", .readyForDistribution)], at: now.addingTimeInterval(minutes(160)))

        #expect(waiting.observations["a"]?.waitingSeenAt == now.addingTimeInterval(minutes(5)))
        #expect(same.observations["a"]?.waitingSeenAt == now.addingTimeInterval(minutes(5)), "a later read of the same state moves nothing")
        let final = try #require(live.observations["a"])
        #expect(final.inReviewSeenAt == now.addingTimeInterval(minutes(40)) && final.approvedSeenAt == now.addingTimeInterval(minutes(100)))
        #expect(final.liveSeenAt == now.addingTimeInterval(minutes(160)) && final.rejectedSeenAt == nil)
    }

    @Test func aTripThroughTheReviewKeepsApplesDateAndMeasuresBothWaits() throws {
        let submitted = now
        let sent = submission("s", .waitingForReview, version: "a", submitted: submitted)
        var reading = read(after: nil, versions: [version("a", .prepareForSubmission)], at: now.addingTimeInterval(-3600))
        reading = read(after: reading, versions: [version("a", .waitingForReview)], submissions: [sent], at: now.addingTimeInterval(minutes(2)))
        reading = read(after: reading, versions: [version("a", .inReview)], submissions: [sent], at: now.addingTimeInterval(minutes(32)))
        reading = read(after: reading, versions: [version("a", .pendingDeveloperRelease)], at: now.addingTimeInterval(minutes(92)))

        let cycle = try #require(reading.cycles.first)
        #expect(reading.cycles.count == 1 && cycle.submissionID == "s" && cycle.submittedDate == submitted && !cycle.isOpen && cycle.outcome == .approved)
        let measure = try #require(AppStoreReviewTimes.measures(of: reading.cycles).first)
        #expect(measure.waiting == minutes(32) && measure.review == minutes(60), "the wait is counted from the date Apple gave")
    }

    @Test func aRefusalSentAgainStartsATripOfItsOwnAndKeepsTheFirst() throws {
        let first = submission("s", .waitingForReview, version: "a", submitted: now)
        var reading = read(after: nil, versions: [version("a", .prepareForSubmission)], at: now.addingTimeInterval(-600))
        reading = read(after: reading, versions: [version("a", .waitingForReview)], submissions: [first], at: now.addingTimeInterval(minutes(1)))
        reading = read(after: reading, versions: [version("a", .inReview)], submissions: [first], at: now.addingTimeInterval(minutes(30)))
        reading = read(after: reading, versions: [version("a", .rejected)], at: now.addingTimeInterval(minutes(90)))
        #expect(reading.observations["a"]?.rejectedSeenAt == now.addingTimeInterval(minutes(90)))

        let again = submission("s", .waitingForReview, version: "a", submitted: now.addingTimeInterval(minutes(300)))
        reading = read(after: reading, versions: [version("a", .waitingForReview)], submissions: [again], at: now.addingTimeInterval(minutes(305)))

        #expect(reading.cycles.count == 2 && reading.cycles[0].outcome == .rejected && reading.cycles[1].isOpen)
        #expect(reading.cycles[0].submittedDate == now && reading.cycles[1].submittedDate == now.addingTimeInterval(minutes(300)), "the date written over is kept per trip")
        let seen = try #require(reading.observations["a"])
        #expect(seen.rejectedSeenAt == nil && seen.inReviewSeenAt == nil && seen.waitingSeenAt == now.addingTimeInterval(minutes(305)), "the new trip starts clean")
    }

    @Test func aSubmissionWithUnresolvedIssuesIsARefusalWhateverTheVersionSays() throws {
        var reading = read(after: nil, versions: [version("a", .inReview)], submissions: [submission("s", .inReview, version: "a", submitted: now)], at: now)
        reading = read(
            after: reading, versions: [version("a", .inReview)], submissions: [submission("s", .unresolvedIssues, version: "a", submitted: now)],
            at: now.addingTimeInterval(minutes(20))
        )
        #expect(reading.observations["a"]?.rejectedSeenAt == now.addingTimeInterval(minutes(20)))

        reading = read(after: reading, versions: [version("a", .rejected)], submissions: [submission("s", .unresolvedIssues, version: "a", submitted: now)], at: now.addingTimeInterval(minutes(40)))
        #expect(reading.observations["a"]?.rejectedSeenAt == now.addingTimeInterval(minutes(20)), "the version catching up is the same refusal")
    }

    @Test func aCompleteSubmissionWithItsItemsRemovedIsNotARefusal() {
        let canceled = ReviewSubmission(
            id: "s", state: .complete, submittedDate: now, platform: "IOS", versionID: "a", items: [ReviewSubmissionItem(id: "i", state: .removed)]
        )
        let reading = read(after: read(after: nil, versions: [version("a", .waitingForReview)], at: now), versions: [version("a", .prepareForSubmission)], submissions: [canceled], at: now.addingTimeInterval(60))

        #expect(canceled.wasCanceledOrReplaced && reading.observations["a"]?.rejectedSeenAt == nil)
    }

    @Test func aVersionJumpingStraightToApprovedLeavesNoMeasureOfTheReview() throws {
        let sent = submission("s", .waitingForReview, version: "a", submitted: now)
        var reading = read(after: read(after: nil, versions: [version("a", .prepareForSubmission)], at: now), versions: [version("a", .waitingForReview)], submissions: [sent], at: now.addingTimeInterval(60))
        reading = read(after: reading, versions: [version("a", .pendingDeveloperRelease)], at: now.addingTimeInterval(minutes(500)))

        #expect(reading.cycles.first?.outcome == .approved && AppStoreReviewTimes.measures(of: reading.cycles).isEmpty, "the review start was never seen")
    }

    @Test func aVersionNewToALaterReadIsNotDatedEither() {
        let first = read(after: nil, versions: [version("a", .readyForDistribution)], at: now)
        let second = read(after: first, versions: [version("b", .waitingForReview), version("a", .readyForDistribution)], at: now.addingTimeInterval(60))

        #expect(second.observations["b"] == nil && second.observations["a"] == nil)
    }

    @Test func theEndOfAPhasedReleaseIsDatedWhenItIsSeen() {
        let first = read(after: nil, versions: [version("a", .readyForDistribution, phased: .active)], at: now)
        let during = read(after: first, versions: [version("a", .readyForDistribution, phased: .active)], at: now.addingTimeInterval(3600))
        let complete = read(after: during, versions: [version("a", .readyForDistribution, phased: .complete)], at: now.addingTimeInterval(7200))

        #expect(during.observations["a"] == nil && first.observations["a"] == nil)
        #expect(complete.observations["a"]?.phasedCompleteSeenAt == now.addingTimeInterval(7200) && complete.observations["a"]?.liveSeenAt == nil)
    }

    @Test func aRestartReadsTheCacheAndNotesNothingAgain() throws {
        let sent = submission("s", .waitingForReview, version: "a", submitted: now)
        var reading = read(after: read(after: nil, versions: [version("a", .prepareForSubmission)], at: now), versions: [version("a", .waitingForReview)], submissions: [sent], at: now.addingTimeInterval(60))
        let cached = try JSONDecoder().decode(AppStoreAppReading.self, from: JSONEncoder().encode(reading))
        #expect(cached == reading)

        reading = read(after: cached, versions: [version("a", .waitingForReview)], submissions: [sent], at: now.addingTimeInterval(86400))

        #expect(reading.observations["a"]?.waitingSeenAt == now.addingTimeInterval(60) && reading.cycles.count == 1)
    }

    @Test func theTripsOfVersionsThatAreGoneAreForgottenAndTheListStaysShort() {
        var reading = read(after: nil, versions: [version("a", .prepareForSubmission)], at: now)
        for index in 0..<80 {
            let moment = now.addingTimeInterval(Double(index) * 3600)
            reading = read(after: reading, versions: [version("a", index.isMultiple(of: 2) ? .waitingForReview : .rejected)], at: moment)
        }
        #expect(reading.cycles.count == AppStoreAppReading.cycleLimit)

        reading = read(after: reading, versions: [version("z", .prepareForSubmission)], at: now.addingTimeInterval(1_000_000))
        #expect(reading.cycles.isEmpty && reading.observations.isEmpty)
    }
}

// MARK: - Times

struct AppStoreReviewTimesTests {
    private func cycle(_ index: Int, wait: Double?, review: Double?) -> AppStoreReviewCycle {
        let submitted = now.addingTimeInterval(Double(index) * 86400)
        let started = wait.map { submitted.addingTimeInterval(minutes($0)) } ?? submitted.addingTimeInterval(minutes(5))
        return AppStoreReviewCycle(
            id: "c\(index)", versionID: "v\(index)", submissionID: nil, submittedDate: wait == nil ? nil : submitted, waitingSeenAt: submitted,
            inReviewSeenAt: started, endSeenAt: review.map { started.addingTimeInterval(minutes($0)) }, outcome: review == nil ? nil : .approved
        )
    }

    @Test func aTripSeenInPartGivesOnlyWhatIsKnown() {
        let measures = AppStoreReviewTimes.measures(of: [
            cycle(1, wait: 30, review: 60), cycle(2, wait: 45, review: nil), cycle(3, wait: nil, review: 20),
            AppStoreReviewCycle(id: "x", versionID: "x", submittedDate: now, waitingSeenAt: now),
        ])

        #expect(measures.map(\.waiting) == [minutes(30), minutes(45), nil])
        #expect(measures.map(\.review) == [minutes(60), nil, minutes(20)])
    }

    @Test func nothingIsSaidUnderThreeMeasuresAndTheMedianComesFromTheLatestSix() throws {
        let two = (1...2).map { cycle($0, wait: Double($0 * 10), review: Double($0 * 20)) }
        #expect(AppStoreReviewTimes.usual(from: two).waiting == nil && AppStoreReviewTimes.usual(from: two).review == nil)

        let eight = (1...8).map { cycle($0, wait: Double($0 * 10), review: Double($0 * 20)) }
        let usual = AppStoreReviewTimes.usual(from: eight)
        let waiting = try #require(usual.waiting)
        #expect(waiting.count == 6 && waiting.median == minutes(55), "the trips 3 to 8: 30 40 50 60 70 80, the median is 55")
        #expect(waiting.shortest == minutes(30) && waiting.longest == minutes(80))
        #expect(usual.review?.median == minutes(110))
    }

    @Test func eachMeasureHasItsOwnCountAndAnOddCountTakesTheMiddleOne() throws {
        let cycles = [cycle(1, wait: 10, review: 30), cycle(2, wait: 50, review: nil), cycle(3, wait: 20, review: 90), cycle(4, wait: nil, review: 60)]

        let usual = AppStoreReviewTimes.usual(from: cycles)
        #expect(usual.waiting?.median == minutes(20) && usual.waiting?.count == 3)
        #expect(usual.review?.median == minutes(60) && usual.review?.count == 3)
    }

    @Test func theProbableEndIsTheStartPlusTheMedianAndNeverInThePast() throws {
        let usual = try #require(AppStoreReviewTimes.usual(from: (1...3).map { cycle($0, wait: 60, review: 30) }).waiting)

        #expect(usual.probableEnd(start: now, now: now.addingTimeInterval(minutes(20))) == now.addingTimeInterval(minutes(60)))
        #expect(!usual.isLonger(sinceStart: now, now: now.addingTimeInterval(minutes(20))))
        #expect(usual.probableEnd(start: now, now: now.addingTimeInterval(minutes(61))) == nil && usual.isLonger(sinceStart: now, now: now.addingTimeInterval(minutes(61))))
        #expect(usual.probableEnd(start: now, now: now.addingTimeInterval(minutes(60))) == nil)
    }
}

// MARK: - Cadence

struct AppStoreReviewCadenceTests {
    private func reading(_ versions: [AppStoreVersion], submissions: [ReviewSubmission] = [], readAt: Date = now) -> AppStoreAppReading {
        AppStoreAppReading(appID: "app-1", versions: versions, submissions: submissions, readAt: readAt)
    }

    @Test func aVersionInTheReviewOrBeingReleasedIsFollowedEveryQuarterHour() {
        for state in [AppStoreVersionState.waitingForReview, .inReview, .processingForDistribution, .pendingAppleRelease] {
            let moving = reading([version("a", state)])
            #expect(AppStoreReviewCadence.interval(for: moving) == 15 * 60, "\(state)")
            #expect(!AppStoreReviewCadence.isDue(reading: moving, now: now.addingTimeInterval(14 * 60)))
            #expect(AppStoreReviewCadence.isDue(reading: moving, now: now.addingTimeInterval(15 * 60)))
        }
        #expect(AppStoreReviewCadence.interval(for: reading([version("a", .readyForDistribution, phased: .active)])) == 15 * 60)
        #expect(AppStoreReviewCadence.interval(for: reading([version("a", .readyForDistribution)], submissions: [submission("s", .inReview, version: "a")])) == 15 * 60)
    }

    @Test func aVersionWaitingForTheDeveloperIsAskedEveryHour() {
        let waiting = reading([version("a", .pendingDeveloperRelease), version("b", .readyForDistribution)])

        #expect(AppStoreReviewCadence.interval(for: waiting) == 3600)
        #expect(!AppStoreReviewCadence.isDue(reading: waiting, now: now.addingTimeInterval(3599)) && AppStoreReviewCadence.isDue(reading: waiting, now: now.addingTimeInterval(3600)))
    }

    @Test func aQuietAppWaitsForItsDay() {
        let quiet = reading(
            [version("a", .readyForDistribution, phased: .complete), version("b", .prepareForSubmission), version("c", .readyForDistribution, phased: .paused)],
            submissions: [submission("s", .complete, version: "a"), submission("t", .readyForReview, version: nil)]
        )

        #expect(AppStoreReviewCadence.interval(for: quiet) == 86400)
        #expect(!AppStoreReviewCadence.isDue(reading: quiet, now: now.addingTimeInterval(23 * 3600)) && AppStoreReviewCadence.isDue(reading: quiet, now: now.addingTimeInterval(24 * 3600)))
        #expect(AppStoreReviewCadence.isDue(reading: nil, now: now), "an app never read is asked at once")
    }

    @Test func nothingIsAskedWhenTheHourIsNearlySpentAndAFailureWaitsAQuarterHour() {
        #expect(!AppStoreReviewCadence.isDue(reading: nil, now: now, remainingRequests: SyncSchedule.criticalRemaining))
        #expect(AppStoreReviewCadence.isDue(reading: nil, now: now, remainingRequests: SyncSchedule.criticalRemaining + 1))
        #expect(!AppStoreReviewCadence.isDue(reading: nil, lastFailure: now.addingTimeInterval(-14 * 60), now: now))
        #expect(AppStoreReviewCadence.isDue(reading: nil, lastFailure: now.addingTimeInterval(-15 * 60), now: now))
    }
}

// MARK: - The store

/// What stands in for Apple: one body per kind of request, changed by a test between two reads.
private final class Script: Sendable {
    private let state = Mutex<(versions: String, submissions: String, items: String, status: Int)>(("", "", "", 200))

    init(versions: String, submissions: String = Script.noSubmissions, items: String = "{\"data\": []}") {
        state.withLock { $0 = (versions, submissions, items, 200) }
    }

    static let noSubmissions = "{\"data\": []}"

    func set(versions: String? = nil, submissions: String? = nil, items: String? = nil, status: Int? = nil) {
        state.withLock {
            $0.versions = versions ?? $0.versions
            $0.submissions = submissions ?? $0.submissions
            $0.items = items ?? $0.items
            $0.status = status ?? $0.status
        }
    }

    func reply(to request: URLRequest) -> MockTransport.Reply {
        let current = state.withLock { $0 }
        if current.status != 200 { return MockTransport.Reply(status: current.status, body: (try? Fixture.data("errorResponse")) ?? Data()) }
        let path = request.url?.path() ?? ""
        let body = path.hasSuffix("/items") ? current.items : path.hasSuffix("/appStoreVersions") ? current.versions : current.submissions
        return MockTransport.Reply(body: Data(body.utf8))
    }

    static func versions(_ states: [(id: String, state: String)]) -> String {
        let rows = states.map { """
        {"type": "appStoreVersions", "id": "\($0.id)", "attributes": {"platform": "IOS", "versionString": "1.\($0.id)", "appVersionState": "\($0.state)", "releaseType": "MANUAL"}}
        """ }
        return "{\"data\": [\(rows.joined(separator: ","))]}"
    }

    static func submissions(_ rows: [(id: String, state: String, version: String, items: [String])]) -> String {
        let data = rows.map { row in
            let items = row.items.map { "{\"type\": \"reviewSubmissionItems\", \"id\": \"\($0)\"}" }.joined(separator: ",")
            return """
            {"type": "reviewSubmissions", "id": "\(row.id)", "attributes": {"platform": "IOS", "state": "\(row.state)", "submittedDate": "2026-11-19T21:00:00Z"},
             "relationships": {"appStoreVersionForReview": {"data": {"type": "appStoreVersions", "id": "\(row.version)"}}, "items": {"data": [\(items)]}}}
            """
        }
        let included = rows.flatMap(\.items).map { "{\"type\": \"reviewSubmissionItems\", \"id\": \"\($0)\", \"attributes\": {\"state\": \"READY_FOR_REVIEW\"}}" }
        return "{\"data\": [\(data.joined(separator: ","))], \"included\": [\(included.joined(separator: ","))]}"
    }

    static func items(_ rows: [(id: String, relation: String?)]) -> String {
        let data = rows.map { row in
            let relation = row.relation.map { "\"\($0)\": {\"data\": {\"type\": \"x\", \"id\": \"r-\(row.id)\"}}" } ?? ""
            return "{\"type\": \"reviewSubmissionItems\", \"id\": \"\(row.id)\", \"attributes\": {\"state\": \"READY_FOR_REVIEW\"}, \"relationships\": {\(relation)}}"
        }
        return "{\"data\": [\(data.joined(separator: ","))]}"
    }
}

@MainActor
struct AppStoreReviewStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "appstore-\(UUID().uuidString)")
    private let clock = TestClock(now)

    private var snapshot: BuildSnapshot {
        BuildSnapshot(
            products: [
                CIProduct(id: "p1", name: "Brioche", productType: "APP", appID: "app-1", appName: nil, bundleID: nil),
                CIProduct(id: "p2", name: "No app", productType: "APP", appID: nil, appName: nil, bundleID: nil),
            ],
            workflows: [], lastSuccessfulSync: now
        )
    }

    private func store(transport: MockTransport, budget: RateLimit? = nil, directory: URL? = nil) -> AppStoreReviewStore {
        let client = AppStoreConnectClient(credentials: .sample(), transport: transport)
        return AppStoreReviewStore(
            cache: AppStoreCache(fileURL: (directory ?? self.directory).appending(path: "AppStore.json")), client: { client }, budget: { budget },
            now: { [clock] in clock.now }
        )
    }

    private func transport(_ script: Script) -> MockTransport {
        MockTransport { request in script.reply(to: request) }
    }

    @Test func aQuietAppIsAskedTwiceThenOnceADayAndOnlyAppsWithAnAppID() async throws {
        let script = Script(versions: Script.versions([(id: "a", state: "READY_FOR_DISTRIBUTION")]))
        let transport = transport(script)
        let store = store(transport: transport)

        await store.sync(snapshot: snapshot)
        let paths = await transport.requests.map { $0.url?.path() ?? "" }
        #expect(paths == ["/v1/apps/app-1/appStoreVersions", "/v1/reviewSubmissions"], "one request for the versions, one for the submissions, nothing else")
        #expect(await transport.requests.last?.queryValue("filter[app]") == "app-1")
        let reading = try #require(store.reading(for: "p1"))
        #expect(reading.versions.map(\.id) == ["a"] && reading.readAt == now && store.reading(for: "p2") == nil)

        clock.advance(by: 23 * 3600)
        await store.sync(snapshot: snapshot)
        #expect(await transport.requests.count == 2, "a quiet app waits for its day")
        clock.advance(by: 2 * 3600)
        await store.sync(snapshot: snapshot)
        #expect(await transport.requests.count == 4)
    }

    @Test func theItemsAreAskedOnlyForASubmissionInProgressAndOnlyOnce() async throws {
        let script = Script(
            versions: Script.versions([(id: "a", state: "WAITING_FOR_REVIEW")]),
            submissions: Script.submissions([(id: "s1", state: "WAITING_FOR_REVIEW", version: "a", items: ["i1", "i2"]), (id: "s0", state: "COMPLETE", version: "z", items: ["i0"])]),
            items: Script.items([(id: "i1", relation: "appStoreVersion"), (id: "i2", relation: nil)])
        )
        let transport = transport(script)
        let store = store(transport: transport)

        await store.sync(snapshot: snapshot)
        let paths = await transport.requests.map { $0.url?.path() ?? "" }
        #expect(paths == ["/v1/apps/app-1/appStoreVersions", "/v1/reviewSubmissions", "/v1/reviewSubmissions/s1/items"], "none for the finished submission")
        let reading = try #require(store.reading(for: "p1"))
        #expect(reading.submissions.first { $0.id == "s1" }?.items.map(\.kind) == [.version, .other])
        #expect(reading.submissions.first { $0.id == "s0" }?.items.map(\.kind) == [.unnamed])

        clock.advance(by: 16 * 60)
        await store.sync(snapshot: snapshot)
        let again = await transport.requests.map { $0.url?.path() ?? "" }
        #expect(again.count == 5 && !again.dropFirst(3).contains { $0.hasSuffix("/items") }, "the names of an earlier read are kept")
        #expect(store.reading(for: "p1")?.submissions.first { $0.id == "s1" }?.items.map(\.kind) == [.version, .other])
    }

    @Test func aVersionIsFollowedEveryQuarterHourAndDatedBySightings() async throws {
        let script = Script(versions: Script.versions([(id: "a", state: "WAITING_FOR_REVIEW")]), submissions: Script.submissions([(id: "s1", state: "WAITING_FOR_REVIEW", version: "a", items: [])]))
        let transport = transport(script)
        let store = store(transport: transport)

        await store.sync(snapshot: snapshot)
        #expect(store.reading(for: "p1")?.observations.isEmpty == true, "the first read notes nothing")
        script.set(versions: Script.versions([(id: "a", state: "IN_REVIEW")]), submissions: Script.submissions([(id: "s1", state: "IN_REVIEW", version: "a", items: [])]))
        clock.advance(by: 10 * 60)
        await store.sync(snapshot: snapshot)
        #expect(await transport.requests.count == 2, "ten minutes is too soon")

        clock.advance(by: 6 * 60)
        await store.sync(snapshot: snapshot)
        let reading = try #require(store.reading(for: "p1"))
        #expect(await transport.requests.count == 4 && reading.observations["a"]?.inReviewSeenAt == clock.now)
        #expect(reading.cycles.first?.inReviewSeenAt == clock.now, "the first read was not a sighting of the start, so the trip has no waiting seen")
    }

    @Test func aReadIsHandedOnWithItsPredecessorAndWhetherItIsTheFirstOfTheSession() async {
        let script = Script(versions: Script.versions([(id: "a", state: "IN_REVIEW")]))
        let transport = transport(script)
        let first = store(transport: transport)
        var heard: [String] = []
        first.onRead = { app, previous, reading, isFirst in heard.append("\(app.name):\(app.appID):\(previous == nil):\(reading.versions.count):\(isFirst)") }

        await first.sync(snapshot: snapshot)
        clock.advance(by: 16 * 60)
        await first.sync(snapshot: snapshot)
        #expect(heard == ["Brioche:app-1:true:1:true", "Brioche:app-1:false:1:false"])

        let restarted = store(transport: transport)
        var restartedHeard: [String] = []
        restarted.onRead = { _, previous, _, isFirst in restartedHeard.append("\(previous != nil):\(isFirst)") }
        clock.advance(by: 16 * 60)
        await restarted.sync(snapshot: snapshot)
        #expect(restartedHeard == ["true:true"], "after a restart the previous reading is the one on disk, and the read is still the first of the session")
    }

    @Test func whatWasReadStaysOnDiskAndNothingIsNotedAgainAfterARestart() async throws {
        let script = Script(versions: Script.versions([(id: "a", state: "WAITING_FOR_REVIEW")]), submissions: Script.submissions([(id: "s1", state: "WAITING_FOR_REVIEW", version: "a", items: [])]))
        let transport = transport(script)
        let first = store(transport: transport)
        await first.sync(snapshot: snapshot)
        script.set(versions: Script.versions([(id: "a", state: "IN_REVIEW")]), submissions: Script.submissions([(id: "s1", state: "IN_REVIEW", version: "a", items: [])]))
        clock.advance(by: 16 * 60)
        await first.sync(snapshot: snapshot)
        let seenAt = try #require(first.reading(for: "p1")?.observations["a"]?.inReviewSeenAt)

        let restarted = store(transport: transport)
        await restarted.loadCache()
        #expect(restarted.reading(for: "p1") == first.reading(for: "p1"))
        let before = await transport.requests.count
        await restarted.sync(snapshot: snapshot)
        #expect(await transport.requests.count == before, "not due yet: nothing is asked again")

        clock.advance(by: 16 * 60)
        await restarted.sync(snapshot: snapshot)
        #expect(restarted.reading(for: "p1")?.observations["a"]?.inReviewSeenAt == seenAt, "the sighting of the earlier session is kept")
    }

    @Test func nothingIsAskedWhenTheHourIsNearlySpent() async {
        let transport = transport(Script(versions: Script.versions([])))
        let store = store(transport: transport, budget: RateLimit(limit: 3600, remaining: SyncSchedule.criticalRemaining))

        await store.sync(snapshot: snapshot)

        #expect(await transport.requests.isEmpty && !store.isReading("p1"))
    }

    @Test func aForbiddenKeyIsRememberedAndNotAskedAgain() async {
        let script = Script(versions: Script.versions([]))
        script.set(status: 403)
        let transport = transport(script)
        let store = store(transport: transport)

        await store.sync(snapshot: snapshot)
        #expect(store.isForbidden)
        clock.advance(by: 3 * 86400)
        await store.sync(snapshot: snapshot)

        #expect(await transport.requests.count == 1 && store.reading(for: "p1") == nil, "no second request for it, whatever the time")
    }

    @Test func aFailureIsTriedAgainAfterAQuarterHourAndKeepsWhatWasKnown() async {
        let script = Script(versions: Script.versions([(id: "a", state: "READY_FOR_DISTRIBUTION")]))
        let transport = transport(script)
        let store = store(transport: transport)
        await store.sync(snapshot: snapshot)
        script.set(status: 500)
        clock.advance(by: 25 * 3600)
        await store.sync(snapshot: snapshot)
        let afterFailure = await transport.requests.count
        #expect(store.reading(for: "p1")?.readAt == now && !store.isForbidden, "the earlier reading stays")

        clock.advance(by: 10 * 60)
        await store.sync(snapshot: snapshot)
        #expect(await transport.requests.count == afterFailure, "a failed read is not tried at once")

        script.set(status: 200)
        clock.advance(by: 6 * 60)
        await store.sync(snapshot: snapshot)
        #expect(store.reading(for: "p1")?.readAt == clock.now)
    }

    @Test func aFailureOfTheItemsLeavesThemUnnamedAndTheReadStands() async throws {
        let script = Script(
            versions: Script.versions([(id: "a", state: "IN_REVIEW")]),
            submissions: Script.submissions([(id: "s1", state: "IN_REVIEW", version: "a", items: ["i1"])]), items: "not json"
        )
        let store = store(transport: transport(script))

        await store.sync(snapshot: snapshot)

        let reading = try #require(store.reading(for: "p1"))
        #expect(reading.submissions.first?.items.map(\.kind) == [.unnamed] && !store.isForbidden)
    }

    @Test func resettingForgetsEverythingAndDeletesTheFile() async {
        let transport = transport(Script(versions: Script.versions([(id: "a", state: "READY_FOR_DISTRIBUTION")])))
        let store = store(transport: transport)
        await store.sync(snapshot: snapshot)
        let file = directory.appending(path: "AppStore.json")
        #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))

        await store.reset()

        #expect(store.reading(for: "p1") == nil && !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func theFileGoesWithTheAccountsFolder() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "appstore-paths-\(UUID().uuidString)")
        let paths = AccountPaths(accountID: "work", supportRoot: root, cachesRoot: root.appending(path: "Caches"))
        #expect(paths.appStore.path().hasPrefix(paths.support.path()) && paths.appStore.lastPathComponent == "AppStore.json")
        await AppStoreCache(fileURL: paths.appStore).save(AppStoreFile(readings: ["p1": AppStoreAppReading(appID: "a", versions: [], submissions: [], readAt: now)]))
        #expect(FileManager.default.fileExists(atPath: paths.appStore.path(percentEncoded: false)))

        await paths.deleteAll()

        #expect(!FileManager.default.fileExists(atPath: paths.appStore.path(percentEncoded: false)))
        #expect(paths.appStore != AccountPaths(accountID: "personal", supportRoot: root, cachesRoot: root).appStore)
    }

    @Test func anAccountWithoutAKeyReadsNothing() async throws {
        let accounts = TestAccounts()
        let session = try await accounts.add("Personal")

        await session.appStore.sync(snapshot: snapshot)

        #expect(session.appStore.readings.isEmpty, "the offline transport of the tests answers nothing")
    }
}
