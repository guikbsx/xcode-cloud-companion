import Foundation
import Synchronization
import Testing
@testable import XcodeCloudCompanion

/// 19 November 2026, 22:00 UTC.
private let now = Date(timeIntervalSince1970: 1_795_125_600)

private func usage(installs: Int? = 10, sessions: Int? = 100, crashes: Int? = 2, feedbacks: Int? = 0, invites: Int? = nil) -> TestFlightBuildUsage {
    TestFlightBuildUsage(installs: installs, sessions: sessions, crashes: crashes, feedbacks: feedbacks, invites: invites, readAt: now)
}

private func build(_ number: String, hoursAgo: Double, expired: Bool = false) -> TestFlightBuild {
    let uploaded = now.addingTimeInterval(-hoursAgo * 3600)
    return TestFlightBuild(
        id: "id-\(number)", buildNumber: number, marketingVersion: "1.4", platform: "IOS", uploadedDate: uploaded,
        expirationDate: uploaded.addingTimeInterval(90 * 86400), isMarkedExpired: expired, processing: .valid, internalState: .testing,
        externalState: .readyForSubmission, review: nil, reviewSubmittedDate: nil, groups: []
    )
}

// MARK: - Decoding

struct TestFlightUsageDecodingTests {
    private func usage(_ fixture: String) throws -> TestFlightBuildUsage? {
        try JSONDecoder.appStoreConnect.decode(TestFlightUsageDocument.self, from: Fixture.data(fixture)).usage(at: now)
    }

    @Test func theCountsAreReadFromTheMetricsDocument() throws {
        let read = try #require(try usage("betaBuildUsages-installed"))

        #expect(read.installs == 3 && read.sessions == 7 && read.crashes == 0 && read.feedbacks == 0 && read.invites == 3)
        #expect(read.readAt == now)
    }

    @Test func aBuildNobodyInstalledKeepsItsInvitations() throws {
        let read = try #require(try usage("betaBuildUsages-invited-not-installed"))

        #expect(read.installs == 0 && read.sessions == 0 && read.invites == 2)
    }

    @Test func aCountApplesLeavesOutIsUnknownNotZero() throws {
        let body = Data(#"{"data":[{"type":"betaBuildUsages","dataPoints":[{"values":{"installCount":4,"sessionCount":"many"}}]}]}"#.utf8)
        let read = try #require(JSONDecoder.appStoreConnect.decode(TestFlightUsageDocument.self, from: body).usage(at: now))

        #expect(read.installs == 4 && read.sessions == nil && read.crashes == nil && read.feedbacks == nil)
    }

    @Test func anAnswerWithoutCountsGivesNothing() throws {
        for body in [#"{"data":[]}"#, #"{"data":[{"dataPoints":[]}]}"#, #"{"data":[{"dataPoints":[{"values":{}}]}]}"#, #"{}"#] {
            #expect(try JSONDecoder.appStoreConnect.decode(TestFlightUsageDocument.self, from: Data(body.utf8)).usage(at: now) == nil)
        }
    }

    private func feedback(_ fixture: String, _ kind: TestFlightFeedback.Kind) throws -> [TestFlightFeedback] {
        try JSONDecoder.appStoreConnect.decode(JSONAPIDocument<TestFlightFeedbackAttributes>.self, from: Fixture.data(fixture)).feedback(kind: kind)
    }

    @Test func screenshotFeedbackComesWithItsBuildNumber() throws {
        let read = try feedback("betaFeedback-screenshots", .screenshot)

        #expect(read.map(\.id) == ["FEEDBACK-1", "FEEDBACK-2"], "newest first")
        #expect(read[0].comment == "Le rappel du soir s'affiche deux fois." && read[0].buildNumber == "412" && read[0].buildID == "00000000-0000-4000-b000-000000000414")
        #expect(read[0].deviceModel == "iPhone15_2" && read[0].osVersion == "27.0.1" && read[0].kind == .screenshot)
    }

    @Test func crashFeedbackMayHaveNoComment() throws {
        let read = try feedback("betaFeedback-crashes", .crash)

        #expect(read.map(\.buildNumber) == ["412", "404"])
        #expect(read[1].comment == nil && read[1].deviceModel == "Mac16_8")
    }

    @Test func noFeedbackIsAnEmptyList() throws {
        #expect(try feedback("betaFeedback-empty", .crash).isEmpty)
    }

    @Test func theTestersAddressIsNeverReadNorKept() throws {
        let body = Data(#"""
        {"data": [{"type": "betaFeedbackCrashSubmissions", "id": "C1", "attributes": {"comment": "Boom", "createdDate": "2026-10-30T18:46:26.348Z", "deviceModel": "iPhone15_2", "osVersion": "27.0", "email": "tester@example.com"}}]}
        """#.utf8)
        let read = try JSONDecoder.appStoreConnect.decode(JSONAPIDocument<TestFlightFeedbackAttributes>.self, from: body).feedback(kind: .crash)
        var reading = TestFlightReading(appID: "app", builds: [], readAt: now)
        reading.feedback = read
        let kept = try String(decoding: JSONEncoder().encode(TestFlightFile(readings: ["p": reading])), as: UTF8.self)

        #expect(read.count == 1 && read[0].comment == "Boom")
        #expect(!kept.contains("@") && !kept.lowercased().contains("email") && !kept.contains("tester"))
    }

    @Test func theRequestsNameTheBuildAndNeverAskForTheAddress() {
        let usages = AppStoreConnectEndpoint.betaBuildUsages(buildID: "b-1")
        #expect(usages.absoluteString == "https://api.appstoreconnect.apple.com/v1/builds/b-1/metrics/betaBuildUsages")

        for kind in [TestFlightFeedback.Kind.screenshot, .crash] {
            let url = AppStoreConnectEndpoint.betaFeedback(appID: "app-1", kind: kind)
            let fields = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).filter { $0.name.hasPrefix("fields[") }
            #expect(url.path.hasPrefix("/v1/apps/app-1/betaFeedback") && url.absoluteString.contains("limit=5") && url.absoluteString.contains("include=build"))
            #expect(fields.count == 2 && fields.allSatisfy { !($0.value ?? "").contains("email") })
            #expect(fields.contains { ($0.value ?? "").split(separator: ",").contains("build") }, "the build comes only when the fields name it")
        }
    }

    @Test func aFileKeptBeforeUsageAndFeedbackStillReads() throws {
        let old = Data(#"{"schemaVersion":1,"readings":{"p1":{"appID":"a","builds":[],"readAt":0,"observations":{}}}}"#.utf8)
        let file = try JSONDecoder().decode(TestFlightFile.self, from: old)

        #expect(file.readings["p1"]?.usages == nil && file.readings["p1"]?.feedback == nil)
    }
}

// MARK: - Device names

struct TestFlightDeviceNameTests {
    @Test func commonRecentDevicesAreNamed() {
        #expect(TestFlightDeviceName.name(for: "iPhone18_1") == "iPhone 17 Pro")
        #expect(TestFlightDeviceName.name(for: "iPhone17_1") == "iPhone 16 Pro")
        #expect(TestFlightDeviceName.name(for: "iPhone15_2") == "iPhone 14 Pro")
        #expect(TestFlightDeviceName.name(for: "iPhone14_7") == "iPhone 14")
        #expect(TestFlightDeviceName.name(for: "iPhone18,4") == "iPhone Air", "the comma spelling reads too")
        #expect(TestFlightDeviceName.name(for: "iPad16_3") == "iPad")
        #expect(TestFlightDeviceName.name(for: "Mac16_8") == "Mac")
    }

    @Test func anIdentifierItDoesNotKnowComesBackAsItIs() {
        #expect(TestFlightDeviceName.name(for: "iPhone99_9") == "iPhone99_9")
        #expect(TestFlightDeviceName.name(for: "Watch7_1") == "Watch7_1")
        #expect(TestFlightDeviceName.name(for: "") == "")
    }

    @Test func theSystemFollowsTheDevice() {
        #expect(TestFlightDeviceName.systemName(for: "iPhone18_1") == "iOS")
        #expect(TestFlightDeviceName.systemName(for: "Mac16_8") == "macOS")
        #expect(TestFlightDeviceName.systemName(for: "Watch7_1") == nil)
    }
}

// MARK: - The words and the headline

struct TestFlightUsageWordsTests {
    @Test func anUnknownCountIsOmittedAndAKnownZeroIsSaid() {
        let line = TestFlightText.usageLine(usage(installs: 41, sessions: 186, crashes: nil, feedbacks: 0), locale: Locale(identifier: "en_US"))

        #expect(line == "41 installs · 186 sessions · 0 feedback")
        #expect(TestFlightText.usageLine(usage(installs: nil, sessions: nil, crashes: nil, feedbacks: nil)) == nil)
    }

    @Test func theLineHasEveryCountInOrder() {
        let line = TestFlightText.usageLine(usage(installs: 41, sessions: 186, crashes: 2, feedbacks: 3), locale: Locale(identifier: "en_US"))
        #expect(line == "41 installs · 186 sessions · 2 crashes · 3 feedback")
    }

    @Test func aBuildNobodyInstalledSaysWhoWasInvited() {
        let line = TestFlightText.usageLine(usage(installs: 0, sessions: 0, crashes: 0, feedbacks: 0, invites: 2), locale: Locale(identifier: "en_US"))
        #expect(line == "2 invited, none installed yet")
    }

    @Test func theSpokenLineIsASentenceList() {
        let spoken = TestFlightText.usageSpoken(usage(installs: 41, sessions: 186, crashes: 2, feedbacks: 3), locale: Locale(identifier: "en_US"))
        #expect(spoken == "41 installs, 186 sessions, 2 crashes, and 3 feedback")
    }

    @Test func aFeedbackSaysDeviceSystemBuildAndAge() {
        let feedback = TestFlightFeedback(
            id: "f", kind: .screenshot, comment: "x", createdDate: now.addingTimeInterval(-86_400), deviceModel: "iPhone18_1", osVersion: "27.2",
            buildID: "b", buildNumber: "412"
        )
        #expect(TestFlightText.feedbackMeta(feedback, now: now, locale: Locale(identifier: "en_US")) == "iPhone 17 Pro · iOS 27.2 · build 412 · 1d")
    }
}

struct TestFlightUsageHeadlineTests {
    private let builds = [build("412", hoursAgo: 24), build("409", hoursAgo: 96), build("398", hoursAgo: 400, expired: true)]

    private func headline(_ usages: [String: TestFlightBuildUsage], builds: [TestFlightBuild]? = nil) -> TestFlightUsageHeadline? {
        TestFlightUsageHeadline.make(builds: builds ?? self.builds, usages: usages, now: now)
    }

    @Test func aBuildThatCrashesLessSaysSo() throws {
        let said = try #require(headline(["id-412": usage(sessions: 186, crashes: 2), "id-409": usage(sessions: 120, crashes: 4)]))

        #expect(said.text == "Build 412 crashes less than 409: 1 crash per 100 sessions, versus 3.")
        #expect(said.tone == .better)
    }

    @Test func aBuildThatCrashesMoreSaysSoInOrange() throws {
        let said = try #require(headline(["id-412": usage(sessions: 100, crashes: 5), "id-409": usage(sessions: 100, crashes: 1)]))

        #expect(said.text == "Build 412 crashes more than 409: 5 crashes per 100 sessions, versus 1.")
        #expect(said.tone == .worse)
    }

    @Test func equalRatesCompareNothingAndTheInstallsAreSaid() throws {
        let said = try #require(headline(["id-412": usage(installs: 23, sessions: 100, crashes: 3), "id-409": usage(sessions: 200, crashes: 6)]))

        #expect(said.text == "23 testers installed build 412." && said.tone == .neutral)
    }

    @Test func ratesThatRoundToTheSameNumberAreEqual() throws {
        let said = try #require(headline(["id-412": usage(installs: 8, sessions: 100, crashes: 1), "id-409": usage(sessions: 100, crashes: 1)]))
        #expect(said.text.hasPrefix("8 testers"))
    }

    @Test func underTwentySessionsOnEitherSideNothingIsCompared() throws {
        for (latest, previous) in [(19, 500), (500, 19)] {
            let said = try #require(headline(["id-412": usage(installs: 5, sessions: latest, crashes: 0), "id-409": usage(sessions: previous, crashes: 40)]))
            #expect(said.text == "5 testers installed build 412.")
        }
        let exactly = try #require(headline(["id-412": usage(sessions: 20, crashes: 0), "id-409": usage(sessions: 20, crashes: 4)]))
        #expect(exactly.text.hasPrefix("Build 412 crashes less"), "twenty is enough")
    }

    @Test func aBuildWithoutACrashCountIsNotCompared() throws {
        let said = try #require(headline(["id-412": usage(installs: 7, sessions: 100, crashes: nil), "id-409": usage(sessions: 100, crashes: 4)]))
        #expect(said.text == "7 testers installed build 412.")
    }

    @Test func theNewestBuildInTestIsTheOneSaidAndAnExpiredOneStillStandsAsThePrevious() throws {
        let newestExpired = [build("500", hoursAgo: 1, expired: true)] + builds
        let said = try #require(headline(["id-500": usage(sessions: 100, crashes: 90), "id-412": usage(sessions: 100, crashes: 1), "id-409": usage(sessions: 100, crashes: 0), "id-398": usage(sessions: 100, crashes: 9)], builds: newestExpired))
        #expect(said.text.hasPrefix("Build 412 crashes more than 409"), "500 is expired: it is neither")

        let onlyExpiredBefore = try #require(headline(["id-412": usage(sessions: 100, crashes: 1), "id-398": usage(sessions: 100, crashes: 9)]))
        #expect(onlyExpiredBefore.text.hasPrefix("Build 412 crashes less than 398"))
    }

    @Test func nothingIsSaidWithoutUsageOrInstalls() {
        #expect(headline([:]) == nil)
        #expect(headline(["id-412": usage(installs: 0, sessions: 0, crashes: 0, invites: 2)]) == nil)
        #expect(headline(["id-398": usage()]) == nil, "only an expired build has figures")
    }
}

// MARK: - The card

struct TestFlightCardUsageTests {
    @Test func eachRowCarriesItsUsageAndAnUnreadBuildHasNone() {
        let builds = [build("412", hoursAgo: 24), build("409", hoursAgo: 96)]
        let model = TestFlightCardModel.make(builds: builds, usages: ["id-412": usage(installs: 41, sessions: 186, crashes: 2, feedbacks: 3)], now: now, locale: Locale(identifier: "en_US"))

        #expect(model.rows[0].usage == "41 installs · 186 sessions · 2 crashes · 3 feedback")
        #expect(model.rows[1].usage == nil)
        #expect(model.rows[0].spoken.contains("41 installs, 186 sessions, 2 crashes, and 3 feedback"))
        #expect(model.hasUsage)
    }

    @Test func twoFeedbackShowNewestFirstWithAFallbackForNoComment() {
        let feedback = [
            TestFlightFeedback(id: "old", kind: .screenshot, comment: "old", createdDate: now.addingTimeInterval(-9 * 86400), deviceModel: nil, osVersion: nil, buildID: nil, buildNumber: nil),
            TestFlightFeedback(id: "crash", kind: .crash, comment: nil, createdDate: now.addingTimeInterval(-3600), deviceModel: "Mac16_8", osVersion: "27.2", buildID: nil, buildNumber: "412"),
            TestFlightFeedback(id: "new", kind: .screenshot, comment: "Boom", createdDate: now.addingTimeInterval(-7200), deviceModel: "iPhone18_1", osVersion: "27.2", buildID: nil, buildNumber: "412"),
        ]
        let model = TestFlightCardModel.make(builds: [build("412", hoursAgo: 24)], feedback: feedback, now: now, locale: Locale(identifier: "en_US"))

        #expect(model.feedback.map(\.id) == ["crash", "new"])
        #expect(model.feedback[0].isCrash && model.feedback[0].text == "Crash report sent with no comment")
        #expect(model.feedback[0].meta == "Mac · macOS 27.2 · build 412 · 1h")
        #expect(model.feedback[1].spoken.hasPrefix("Screenshot feedback · Boom"))
    }
}

// MARK: - The store

@MainActor
struct TestFlightUsageStoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "testflight-usage-\(UUID().uuidString)")
    private let clock = TestClock(now)

    private var snapshot: BuildSnapshot {
        var shipping = CIWorkflow(id: "w1", name: "Archive", testDestinationCounts: [])
        shipping.productID = "p1"
        shipping.actions = [CIWorkflowAction(name: "Archive", actionType: .archive, buildDistributionAudience: "APP_STORE_ELIGIBLE")]
        return BuildSnapshot(
            products: [CIProduct(id: "p1", name: "Brioche", productType: "APP", appID: "app-1", appName: nil, bundleID: nil)],
            workflows: [shipping], lastSuccessfulSync: now
        )
    }

    private func transport(usageStatus: Int = 200, feedbackStatus: Int = 200) -> MockTransport {
        MockTransport { request in
            let path = request.url?.path ?? ""
            func reply(_ fixture: String, status: Int = 200) -> MockTransport.Reply {
                MockTransport.Reply(status: status, body: (try? Fixture.data(status == 403 ? "errorResponse" : fixture)) ?? Data())
            }
            if path.hasSuffix("/metrics/betaBuildUsages") { return reply("betaBuildUsages-installed", status: usageStatus) }
            if path.hasSuffix("betaFeedbackScreenshotSubmissions") { return reply("betaFeedback-screenshots", status: feedbackStatus) }
            if path.hasSuffix("betaFeedbackCrashSubmissions") { return reply("betaFeedback-crashes", status: feedbackStatus) }
            return reply("testFlightBuilds-expired-and-review")
        }
    }

    private func store(_ transport: MockTransport) -> TestFlightStore {
        let client = AppStoreConnectClient(credentials: .sample(), transport: transport)
        return TestFlightStore(
            cache: TestFlightCache(fileURL: directory.appending(path: "TestFlight.json")), client: { client }, budget: { nil }, now: { [clock] in clock.now }
        )
    }

    private func paths(_ transport: MockTransport) async -> [String] {
        await transport.requests.compactMap { $0.url?.path }
    }

    @Test func theUsageOfEachBuildStillInTestAndTheFeedbackAreReadWithTheApp() async throws {
        let transport = transport()
        let store = store(transport)

        await store.sync(snapshot: snapshot)

        let reading = try #require(store.reading(for: "p1"))
        let live = reading.builds.filter { !$0.isExpired(at: now) }
        let expired = reading.builds.filter { $0.isExpired(at: now) }
        #expect(live.count == 5 && expired.count == 1)
        let all = await paths(transport)
        #expect(all.filter { $0.hasSuffix("/metrics/betaBuildUsages") }.count == 5, "one per build in test")
        #expect(all.filter { $0.contains("betaFeedback") }.count == 2 && all.count == 8)
        #expect(Set((reading.usages ?? [:]).keys) == Set(live.map(\.id)), "an expired build has no read")
        #expect(reading.usages?[live[0].id]?.installs == 3)
        #expect(reading.feedback?.count == 4 && reading.feedbackReadAt == now)
        #expect(reading.feedback?.first?.id == "CRASH-1", "newest first across both kinds")
    }

    @Test func anExpiredBuildKeepsItsLastFiguresAndIsNeverReadAgain() async throws {
        let transport = transport()
        let store = store(transport)
        await store.sync(snapshot: snapshot)
        let reading = try #require(store.reading(for: "p1"))
        let soonExpired = try #require(reading.builds.first { !$0.isExpired(at: now) })

        clock.advance(by: 100 * 86400)
        await store.sync(snapshot: snapshot)

        let later = try #require(store.reading(for: "p1"))
        #expect(later.builds.allSatisfy { $0.isExpired(at: clock.now) }, "all of them are past their date now")
        #expect(later.usages?[soonExpired.id]?.readAt == now)
        let usageReads = await paths(transport).filter { $0.hasSuffix("/metrics/betaBuildUsages") }.count
        #expect(usageReads == 5, "no usage request on the second read")
    }

    @Test func aForbiddenUsageHoldsBackOnlyThatReadForTheSession() async throws {
        let transport = transport(usageStatus: 403)
        let store = store(transport)

        await store.sync(snapshot: snapshot)
        clock.advance(by: 2 * 86400)
        await store.sync(snapshot: snapshot)

        #expect(store.isUsageForbidden && !store.isForbidden && !store.isFeedbackForbidden)
        let all = await paths(transport)
        #expect(all.filter { $0.hasSuffix("/metrics/betaBuildUsages") }.count == 1, "asked once, then held back")
        let reading = try #require(store.reading(for: "p1"))
        #expect(reading.builds.count == 6 && reading.usages?.isEmpty == true)
        #expect(reading.feedback?.isEmpty == false, "the feedback is read all the same")
    }

    @Test func aForbiddenFeedbackKeepsTheUsageAndTheBuilds() async throws {
        let transport = transport(feedbackStatus: 403)
        let store = store(transport)

        await store.sync(snapshot: snapshot)
        clock.advance(by: 2 * 86400)
        await store.sync(snapshot: snapshot)

        #expect(store.isFeedbackForbidden && !store.isUsageForbidden && !store.isForbidden)
        let reading = try #require(store.reading(for: "p1"))
        #expect(reading.usages?.count == 5 && reading.feedback == nil)
        #expect(await paths(transport).filter { $0.contains("betaFeedback") }.count == 1, "the first of the two answered 403 and nothing else was asked")
    }

    @Test func theFiguresSurviveAnotherReadOfTheBuildsAndTheCacheOnDisk() async throws {
        let transport = transport()
        let first = store(transport)
        await first.sync(snapshot: snapshot)

        let reloaded = store(transport)
        await reloaded.loadCache()

        let reading = try #require(reloaded.reading(for: "p1"))
        #expect(reading.usages?.count == 5 && reading.feedback?.count == 4)
        let followed = TestFlightReading.following(reading, appID: "app-1", builds: reading.builds, at: now)
        #expect(followed.usages == reading.usages && followed.feedback == reading.feedback && followed.feedbackReadAt == reading.feedbackReadAt)
    }

    @Test func aFailureOfTheUsageLeavesWhatWasKnown() async throws {
        let calls = UsageCounter()
        let client = AppStoreConnectClient(credentials: .sample(), transport: MockTransport { request in
            let isUsage = request.url?.path.hasSuffix("/metrics/betaBuildUsages") == true
            if isUsage, calls.next() > 5 { return MockTransport.Reply(error: URLError(.timedOut)) }
            return MockTransport.Reply(body: (try? Fixture.data(isUsage ? "betaBuildUsages-installed" : "testFlightBuilds-expired-and-review")) ?? Data())
        })
        let store = TestFlightStore(
            cache: TestFlightCache(fileURL: directory.appending(path: "TestFlight.json")), client: { client }, budget: { nil }, now: { [clock] in clock.now }
        )
        await store.sync(snapshot: snapshot)
        clock.advance(by: 2 * 86400)
        await store.sync(snapshot: snapshot)

        #expect(store.reading(for: "p1")?.usages?.count == 5)
        #expect(store.reading(for: "p1")?.usages?.values.allSatisfy { $0.readAt == now } == true)
    }
}

private final class UsageCounter: Sendable {
    private let value = Mutex(0)

    func next() -> Int {
        value.withLock {
            $0 += 1
            return $0
        }
    }
}
