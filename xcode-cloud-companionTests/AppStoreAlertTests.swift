import Foundation
import Testing
@testable import XcodeCloudCompanion

private let app = AppStoreApp(productID: "p1", appID: "app-1", name: "Elan")
private let locale = Locale(identifier: "en_US")
private let day = Date(timeIntervalSince1970: 1_795_125_600)

private func version(
    _ state: AppStoreVersionState, id: String = "v14", release: AppStoreReleaseType = .manual, on date: Date? = nil,
    phased: AppStorePhasedReleaseState? = nil
) -> AppStoreVersion {
    AppStoreVersion(
        id: id, versionString: "1.4", platform: "IOS", state: state, releaseType: release, earliestReleaseDate: date, createdDate: nil,
        buildNumber: nil, phasedRelease: phased.map { AppStorePhasedRelease(id: nil, state: $0) }
    )
}

private func reading(_ versions: [AppStoreVersion], submissions: [ReviewSubmission] = []) -> AppStoreAppReading {
    AppStoreAppReading(appID: "app-1", versions: versions, submissions: submissions, readAt: day)
}

private func evaluate(
    _ before: AppStoreAppReading?, _ after: AppStoreAppReading, state: AppStoreAlertState = AppStoreAlertState(), baseline: Bool = false
) -> AppStoreAlerts {
    AppStoreAlertPlanner.evaluate(app: app, previous: before, reading: after, state: state, isBaseline: baseline, locale: locale)
}

struct AppStoreAlertPlannerTests {
    @Test func aVersionEnteringTheReviewIsSaidOnce() {
        let waiting = reading([version(.waitingForReview)])
        let inReview = reading([version(.inReview)])

        let first = evaluate(waiting, inReview)
        #expect(first.inReview.map(\.title) == ["Elan 1.4 is in review."])
        #expect(first.inReview.first?.url == CumulusURL.app(productID: "p1", section: .review) && first.inReview.first?.thread == "p1")

        let again = evaluate(inReview, inReview, state: first.state)
        #expect(again.inReview.isEmpty && again.state == first.state)
    }

    @Test func approvalSaysHowTheVersionGoesOut() {
        let inReview = reading([version(.inReview)])
        let manual = evaluate(inReview, reading([version(.pendingDeveloperRelease, release: .manual)]))
        #expect(manual.approved.map(\.title) == ["Elan 1.4 is approved."])
        #expect(manual.approved.first?.body == "Manual release: it waits for you to release it.")

        let automatic = evaluate(inReview, reading([version(.pendingAppleRelease, release: .afterApproval)]))
        #expect(automatic.approved.first?.body == "It goes out on the App Store.")

        let date = Date(timeIntervalSince1970: 1_795_900_000)
        let scheduled = evaluate(inReview, reading([version(.pendingDeveloperRelease, release: .scheduled, on: date)]))
        #expect(scheduled.approved.first?.body == "Release scheduled for \(UsageFormat.day(date, locale: locale)).")
    }

    @Test func aRejectionComesFromTheVersionOrFromItsSubmission() {
        let inReview = reading([version(.inReview)], submissions: [ReviewSubmission(id: "s", state: .inReview, submittedDate: nil, platform: nil, versionID: "v14", items: [])])

        let byVersion = evaluate(inReview, reading([version(.rejected)]))
        #expect(byVersion.rejected.map(\.title) == ["Elan 1.4 was rejected."])
        #expect(byVersion.rejected.first?.body == "The reason is in App Store Connect’s Resolution Center.")
        #expect(byVersion.rejected.first?.url == CumulusURL.app(productID: "p1", section: .review), "the app's page at its review block, not App Store Connect")

        let unresolved = reading([version(.inReview)], submissions: [ReviewSubmission(id: "s", state: .unresolvedIssues, submittedDate: nil, platform: nil, versionID: "v14", items: [])])
        #expect(evaluate(inReview, unresolved).rejected.count == 1)
    }

    @Test func aVersionGoingLiveAndItsPhasedReleaseEndingAreTwoBanners() {
        let approved = reading([version(.pendingAppleRelease)])
        let live = evaluate(approved, reading([version(.readyForDistribution, phased: .active)]))
        #expect(live.live.map(\.title) == ["Elan 1.4 is live."])

        let done = evaluate(reading([version(.readyForDistribution, phased: .active)]), reading([version(.readyForDistribution, phased: .complete)]), state: live.state)
        #expect(done.live.map(\.title) == ["The phased release of 1.4 is over: every user has it."])
        #expect(evaluate(reading([version(.readyForDistribution, phased: .complete)]), reading([version(.readyForDistribution, phased: .complete)]), state: done.state).live.isEmpty)
    }

    @Test func theFirstReadOfAnAppSaysNothingAndNotesWhereThingsStand() {
        let before = reading([version(.waitingForReview)])
        let after = reading([version(.inReview)])

        let baseline = evaluate(before, after, baseline: true)
        #expect(baseline.inReview.isEmpty && baseline.approved.isEmpty && baseline.rejected.isEmpty && baseline.live.isEmpty)
        #expect(baseline.state.reported["v14"] == ["inReview"])

        let next = evaluate(after, reading([version(.pendingDeveloperRelease)]), state: baseline.state)
        #expect(next.approved.count == 1 && next.inReview.isEmpty)
        #expect(evaluate(nil, after).inReview.isEmpty, "no earlier read, no change to speak of")
    }

    @Test func aRestartDoesNotSendWhatWasSaid() {
        let inReview = reading([version(.inReview)])
        let said = evaluate(reading([version(.waitingForReview)]), inReview).state
        let stored = try? JSONDecoder().decode(AppStoreAlertState.self, from: JSONEncoder().encode(said))

        let afterRestart = evaluate(reading([version(.waitingForReview)]), inReview, state: stored ?? AppStoreAlertState())
        #expect(afterRestart.inReview.isEmpty, "a read that shows the same passage again, the version having been seen waiting meanwhile")
    }

    @Test func aVersionSentAgainAndRefusedAgainSpeaksAgain() {
        let waiting = reading([version(.waitingForReview)])
        var state = AppStoreAlertState()
        var before = reading([version(.inReview)])
        for expected in [1, 1] {
            let result = evaluate(before, reading([version(.rejected)]), state: state)
            #expect(result.rejected.count == expected)
            state = evaluate(reading([version(.rejected)]), waiting, state: result.state).state
            before = reading([version(.inReview)])
        }
    }

    @Test func aVersionThatWentAwayIsForgotten() {
        let state = AppStoreAlertState(reported: ["v14": ["inReview"], "gone": ["live"]])
        let result = evaluate(reading([version(.inReview)]), reading([version(.inReview)]), state: state)
        #expect(result.state.reported.keys.sorted() == ["v14"])
    }
}

@MainActor
struct AppStoreCoordinatorTests {
    private let defaults: UserDefaults

    init() {
        let suiteName = "AppStoreCoordinatorTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeCoordinator(_ center: MockNotificationCenter, preferences: NotificationPreferences? = nil, defaults: UserDefaults? = nil) -> NotificationCoordinator {
        let store = defaults ?? self.defaults
        return NotificationCoordinator(center: center, preferences: preferences ?? NotificationPreferences(defaults: store), defaults: store, now: { day })
    }

    private let waiting = reading([version(.waitingForReview)])
    private let inReview = reading([version(.inReview)])
    private let approved = reading([version(.pendingDeveloperRelease)])
    private let rejected = reading([version(.rejected)])
    private let live = reading([version(.readyForDistribution, phased: .active)])

    @Test func approvedRejectedAndLiveSpeakByDefaultButInReviewDoesNot() async {
        let center = MockNotificationCenter(status: .allowed)
        let coordinator = makeCoordinator(center)

        await coordinator.appStoreDidRead(app: app, previous: waiting, reading: inReview, isFirstReadInSession: false)
        #expect(await center.posted.isEmpty, "in review is off by default")
        await coordinator.appStoreDidRead(app: app, previous: inReview, reading: approved, isFirstReadInSession: false)
        await coordinator.appStoreDidRead(app: app, previous: approved, reading: live, isFirstReadInSession: false)
        #expect(await center.posted.map(\.title) == ["Elan 1.4 is approved.", "Elan 1.4 is live."])
    }

    @Test func theFirstReadOfAnAppPostsNothing() async {
        let center = MockNotificationCenter(status: .notDetermined)
        let coordinator = makeCoordinator(center)

        await coordinator.appStoreDidRead(app: app, previous: inReview, reading: approved, isFirstReadInSession: true)

        #expect(await center.posted.isEmpty)
        #expect(await center.requestCount == 0, "no permission is asked for a banner that is not sent")
    }

    @Test func aSwitchedOffSettingSilencesTheBannerNotTheMemory() async {
        let center = MockNotificationCenter(status: .allowed)
        var rules = BuildNotificationRules()
        rules.appStoreRejected = false
        let preferences = NotificationPreferences(defaults: defaults)
        preferences.builds = rules
        let coordinator = makeCoordinator(center, preferences: preferences)

        await coordinator.appStoreDidRead(app: app, previous: inReview, reading: rejected, isFirstReadInSession: false)
        #expect(await center.posted.isEmpty)

        preferences.builds.appStoreRejected = true
        await coordinator.appStoreDidRead(app: app, previous: inReview, reading: rejected, isFirstReadInSession: false)
        #expect(await center.posted.isEmpty, "turned back on, the rejection already noted does not come as news")
    }

    @Test func aMutedAppSaysNothing() async {
        let center = MockNotificationCenter(status: .allowed)
        let preferences = NotificationPreferences(defaults: defaults)
        preferences.setMuted(true, productID: "p1")
        let coordinator = makeCoordinator(center, preferences: preferences)

        await coordinator.appStoreDidRead(app: app, previous: inReview, reading: approved, isFirstReadInSession: false)

        #expect(await center.posted.isEmpty)
    }

    @Test func aRestartDoesNotSendTheSameBannerAgain() async {
        let center = MockNotificationCenter(status: .allowed)
        await makeCoordinator(center).appStoreDidRead(app: app, previous: inReview, reading: approved, isFirstReadInSession: false)
        let restarted = makeCoordinator(center)

        await restarted.appStoreDidRead(app: app, previous: inReview, reading: approved, isFirstReadInSession: false)

        #expect(await center.posted.count == 1)
    }

    @Test func twoAccountsKeepTheirOwnMemoryAndNameTheAccountInTheSubtitle() async {
        let center = MockNotificationCenter(status: .allowed)
        let coordinator = makeCoordinator(center)
        let work = NotificationAccount(id: "work", name: "Work")
        let home = NotificationAccount(id: "home", name: "Home")

        await coordinator.appStoreDidRead(account: work, app: app, previous: inReview, reading: approved, isFirstReadInSession: false)
        await coordinator.appStoreDidRead(account: work, app: app, previous: inReview, reading: approved, isFirstReadInSession: false)
        await coordinator.appStoreDidRead(account: home, app: app, previous: inReview, reading: approved, isFirstReadInSession: false)

        let posted = await center.posted
        #expect(posted.map(\.subtitle) == ["Work", "Home"])
        #expect(defaults.data(forKey: AccountDefaults.key(AccountDefaults.appStoreAlertState, accountID: "work")) != nil)
        #expect(AccountDefaults.names.contains(AccountDefaults.appStoreAlertState))
    }

    @Test func theSettingsAreKeptAndInReviewIsOffByDefault() {
        let rules = BuildNotificationRules()
        #expect(!rules.appStoreInReview && rules.appStoreApproved && rules.appStoreRejected && rules.appStoreLive)

        let preferences = NotificationPreferences(defaults: defaults)
        preferences.builds.appStoreInReview = true
        preferences.builds.appStoreLive = false
        let reloaded = NotificationPreferences(defaults: defaults)
        #expect(reloaded.builds.appStoreInReview && !reloaded.builds.appStoreLive && reloaded.builds.appStoreApproved)
    }
}
