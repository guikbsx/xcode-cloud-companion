import Foundation
import Testing
@testable import XcodeCloudCompanion

/// 19 November 2026, 10:20 UTC.
private let now = Date(timeIntervalSince1970: 1_795_083_600)
private let locale = Locale(identifier: "en_US")
private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func model(_ mode: AppBallDemo.Mode, forbidden: Bool = false) -> ReviewHistoryModel? {
    ReviewHistoryModel.make(reading: AppBallDemo.reading(mode, now: now), isForbidden: forbidden, now: now, locale: locale, calendar: calendar)
}

struct ReviewHistoryModelTests {
    @Test func noReadingOrNoAccessOrNoSubmissionMeansNoBlock() {
        #expect(ReviewHistoryModel.make(reading: nil, isForbidden: false, now: now) == nil)
        #expect(model(.history, forbidden: true) == nil)
        let empty = AppStoreAppReading(appID: "1", versions: [], submissions: [], readAt: now)
        #expect(ReviewHistoryModel.make(reading: empty, isForbidden: false, now: now) == nil)
    }

    @Test func sixTripsAreOrderedOldestFirstWithTheRefusalAndTheOpenOne() throws {
        let model = try #require(model(.history))

        #expect(model.columns.map(\.version) == ["1.2.0", "1.2.1", "1.3.0", "1.3.1", "1.3.2", "1.4"])
        #expect(model.columns.map(\.outcome) == [.approved, .approved, .approved, .rejected, .approved, .inProgress])
        let open = try #require(model.columns.last)
        #expect(open.wait?.isOngoing == false && open.review?.isOngoing == true, "the wait is over, the review runs until now")
        #expect(open.reviewText == "in progress")
    }

    @Test func theSentenceSaysTheUsualTimesAndTheLastRefusalSeen() throws {
        let model = try #require(model(.history))

        #expect(model.sentenceText == "Your reviews last ~1 hr, 30 min and wait ~6 hr. Last rejection: 1.3.1, on Nov 12.")
        #expect(model.sentence.filter(\.isEmphasized).map(\.text) == ["~1 hr, 30 min"])
    }

    @Test func withoutARefusalSeenTheSentenceSaysSoWithoutClaimingMore() throws {
        var reading = AppBallDemo.reading(.history, now: now)
        reading.cycles = reading.cycles.map { cycle in
            var copy = cycle
            if copy.outcome == .rejected { copy.outcome = .approved }
            return copy
        }
        let model = try #require(ReviewHistoryModel.make(reading: reading, isForbidden: false, now: now, locale: locale, calendar: calendar))

        #expect(model.sentenceText.hasSuffix("No rejection seen by Cumulus."))
        #expect(!model.sentenceText.contains("last 6"))
    }

    @Test func underThreeMeasuresTheSentenceSaysSinceWhenAndHowMany() throws {
        let model = try #require(model(.historyYoung))

        #expect(model.columns.count == 2)
        #expect(model.sentenceText == "Cumulus has measured your reviews since Nov 9. Seen so far: 2.")
        #expect(model.sentence.allSatisfy { !$0.isEmphasized })
    }

    @Test func eachTrackHasItsOwnScaleSoAShortReviewStaysReadable() throws {
        let layout = try #require(model(.history)).layout(limit: 6)
        let waits = layout.columns.compactMap(\.waitFraction)
        let reviews = layout.columns.compactMap(\.reviewFraction)

        #expect(waits.max() == 1 && reviews.max() == 1, "the longest wait and the longest review each fill their track")
        let shortest = try #require(layout.columns.first?.reviewFraction)
        #expect(shortest > 0.2 && shortest < 0.5, "the 40-minute review is a third of the 120-minute one, not lost against the waits")
        #expect(layout.waitMedian != nil && layout.reviewMedian != nil)
    }

    @Test func aNarrowBlockKeepsTheFourMostRecentAndScalesThem() throws {
        let model = try #require(model(.history))
        let narrow = model.layout(limit: ReviewHistoryModel.narrowColumnLimit)

        #expect(narrow.columns.map(\.column.version) == ["1.3.0", "1.3.1", "1.3.2", "1.4"])
        #expect(narrow.columns.compactMap(\.reviewFraction).max() == 1)
    }

    @Test func aPartNotSeenIsAHoleNeverAZero() throws {
        let model = try #require(model(.historyPartial))

        #expect(model.columns.map(\.version) == ["1.2.0", "1.2.1", "1.3.0", "1.3.1", "1.3.2"])
        let layout = model.layout(limit: 6)
        let byVersion = Dictionary(uniqueKeysWithValues: layout.columns.map { ($0.column.version, $0) })
        #expect(byVersion["1.2.0"]?.waitFraction == nil && byVersion["1.2.0"]?.reviewFraction == nil, "a submission seen only once finished")
        #expect(byVersion["1.2.1"]?.waitFraction == nil && byVersion["1.2.1"]?.reviewFraction == nil, "no review start seen: nothing measured")
        #expect(byVersion["1.3.0"]?.waitFraction == nil && byVersion["1.3.0"]?.reviewFraction != nil, "review seen, the send date not")
        #expect(byVersion["1.3.1"]?.waitFraction != nil && byVersion["1.3.1"]?.reviewFraction != nil)
        #expect(byVersion["1.2.1"]?.column.waitText == "not seen")
    }

    @Test func aCanceledSubmissionIsCanceledNeverApproved() throws {
        let model = try #require(model(.historyPartial))
        let canceled = try #require(model.columns.first { $0.version == "1.3.2" })

        #expect(canceled.outcome == .canceled)
        #expect(canceled.outcomeText == "canceled")
        #expect(model.columns.first { $0.version == "1.2.0" }?.outcome == .approved)
    }

    @Test func aFinishedSubmissionWithoutTripOnlyShowsWhatIsKnown() throws {
        let versions = [AppStoreVersion(
            id: "v", versionString: "2.0", platform: "IOS", state: .readyForDistribution, releaseType: .manual, earliestReleaseDate: nil, createdDate: nil,
            buildNumber: nil, phasedRelease: nil
        )]
        let submission = ReviewSubmission(
            id: "s", state: .complete, submittedDate: now.addingTimeInterval(-86_400), platform: "IOS", versionID: "v",
            items: [ReviewSubmissionItem(id: "i", state: .unknown)]
        )
        let reading = AppStoreAppReading(appID: "1", versions: versions, submissions: [submission], readAt: now)
        let model = try #require(ReviewHistoryModel.make(reading: reading, isForbidden: false, now: now, locale: locale, calendar: calendar))

        #expect(model.columns.first?.outcome == .unknown)
        #expect(model.sentenceText == "Cumulus has not seen a review yet.")
    }

    @Test func eachColumnIsReadAsOneSentence() throws {
        let model = try #require(model(.history))
        let refused = try #require(model.columns.first { $0.outcome == .rejected })

        #expect(refused.spoken == "Version 1.3.1, sent on November 12, about 6 hr of waiting, about 1 hr, 30 min of review, refused")
    }

    @Test func theLinkIsTheAppsDistributionPage() {
        #expect(AppStoreConnectLinks.distribution(appID: "1234567890", teamID: "ABC-123").absoluteString == "https://appstoreconnect.apple.com/teams/abc-123/apps/1234567890/distribution")
        #expect(AppStoreConnectLinks.distribution(appID: nil, teamID: nil) == AppStoreConnectLinks.home)
    }
}
